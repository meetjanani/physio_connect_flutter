import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../route/route_module.dart';
import '../../supabase/firebase_auth_controller.dart' show friendlyAuthError;
import '../../utils/theme/app_colors.dart';
import '../../utils/theme/app_spacing.dart';
import '../../utils/view_extension.dart';
import 'applicant_session.dart';

/// First step of applying as a physiotherapist: prove the mobile number with
/// an SMS code. No platform account is made; the admin makes it on approval.
class DoctorApplyVerifyScreen extends StatefulWidget {
  const DoctorApplyVerifyScreen({super.key});

  @override
  State<DoctorApplyVerifyScreen> createState() =>
      _DoctorApplyVerifyScreenState();
}

class _DoctorApplyVerifyScreenState extends State<DoctorApplyVerifyScreen> {
  final TextEditingController _mobile = TextEditingController();
  final TextEditingController _code = TextEditingController();

  String? _verificationId;
  ConfirmationResult? _webConfirmation;
  String _phone = '';
  bool _busy = false;
  int _secondsLeft = 0;
  Timer? _timer;

  bool get _codeSent => _verificationId != null || _webConfirmation != null;

  @override
  void dispose() {
    _timer?.cancel();
    _mobile.dispose();
    _code.dispose();
    super.dispose();
  }

  void _startTimer() {
    _timer?.cancel();
    setState(() => _secondsLeft = 60);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || _secondsLeft <= 1) {
        t.cancel();
        if (mounted) setState(() => _secondsLeft = 0);
        return;
      }
      setState(() => _secondsLeft--);
    });
  }

  Future<void> _sendCode() async {
    final digits = _mobile.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length != 10) {
      showErrorSnackbar('Please enter your 10-digit mobile number.');
      return;
    }
    _phone = '+91$digits';
    setState(() => _busy = true);
    try {
      if (kIsWeb) {
        _webConfirmation = await FirebaseAuth.instance.signInWithPhoneNumber(
          _phone,
        );
        setState(() => _busy = false);
        _startTimer();
        return;
      }
      await FirebaseAuth.instance.verifyPhoneNumber(
        phoneNumber: _phone,
        timeout: const Duration(seconds: 60),
        verificationCompleted: (credential) async {
          // Android can read the SMS by itself.
          await _signIn(() =>
              FirebaseAuth.instance.signInWithCredential(credential));
        },
        verificationFailed: (e) {
          if (mounted) setState(() => _busy = false);
          showErrorSnackbar(friendlyAuthError(e));
        },
        codeSent: (verificationId, _) {
          if (!mounted) return;
          setState(() {
            _verificationId = verificationId;
            _busy = false;
          });
          _startTimer();
        },
        codeAutoRetrievalTimeout: (_) {},
      );
    } on FirebaseAuthException catch (e) {
      if (mounted) setState(() => _busy = false);
      showErrorSnackbar(friendlyAuthError(e));
    } catch (_) {
      if (mounted) setState(() => _busy = false);
      showErrorSnackbar('We couldn\'t send the code. Please try again.');
    }
  }

  Future<void> _verify() async {
    final code = _code.text.trim();
    if (code.length != 6) {
      showErrorSnackbar('Please enter the 6-digit code.');
      return;
    }
    if (kIsWeb && _webConfirmation != null) {
      await _signIn(() => _webConfirmation!.confirm(code));
      return;
    }
    final credential = PhoneAuthProvider.credential(
      verificationId: _verificationId ?? '',
      smsCode: code,
    );
    await _signIn(
      () => FirebaseAuth.instance.signInWithCredential(credential),
    );
  }

  Future<void> _signIn(Future<UserCredential> Function() action) async {
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      await action();
      await ApplicantSession.start();
      Get.offAllNamed(AppPage.doctorApplication);
    } on FirebaseAuthException catch (e) {
      showErrorSnackbar(friendlyAuthError(e));
    } catch (_) {
      showErrorSnackbar('We couldn\'t verify the code. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Apply as a physiotherapist')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: ListView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              children: [
                Text(
                  'Join PhysioConnect',
                  style: textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'Verify your mobile number, then fill in your details. '
                  'Our team checks every application. Once approved, you '
                  'sign in with this same number.',
                  style: textTheme.bodyMedium?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                TextField(
                  controller: _mobile,
                  enabled: !_codeSent && !_busy,
                  keyboardType: TextInputType.phone,
                  maxLength: 10,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Mobile number',
                    prefixText: '+91 ',
                    border: OutlineInputBorder(),
                    counterText: '',
                  ),
                ),
                if (_codeSent) ...[
                  const SizedBox(height: AppSpacing.md),
                  TextField(
                    controller: _code,
                    enabled: !_busy,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                      labelText: '6-digit code from the SMS',
                      border: OutlineInputBorder(),
                      counterText: '',
                    ),
                    onSubmitted: (_) => _verify(),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: _busy || _secondsLeft > 0
                          ? null
                          : () {
                              setState(() {
                                _verificationId = null;
                                _webConfirmation = null;
                                _code.clear();
                              });
                            },
                      child: Text(
                        _secondsLeft > 0
                            ? 'Change number or resend in $_secondsLeft s'
                            : 'Change number or resend',
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.md),
                ElevatedButton(
                  onPressed: _busy ? null : (_codeSent ? _verify : _sendCode),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.medicalBlue,
                    foregroundColor: AppColors.textOnDark,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.textOnDark,
                          ),
                        )
                      : Text(_codeSent ? 'Verify' : 'Send code'),
                ),
                const SizedBox(height: AppSpacing.sm),
                TextButton(
                  onPressed: () => Get.offAllNamed(AppPage.loginScreen),
                  child: const Text('Back to sign in'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
