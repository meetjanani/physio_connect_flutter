import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get/get_core/src/get_main.dart';
import 'package:get/get_state_manager/src/rx_flutter/rx_obx_widget.dart';
import 'package:physio_connect/route/route_module.dart';
import 'package:physio_connect/ui/logIn/login_controller.dart';
import 'package:physio_connect/utils/constants.dart';
import 'package:physio_connect/utils/field_validations.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../custom_widget/custom_button.dart';
import '../../custom_widget/custom_text_field.dart';
import '../../custom_widget/physio_connect_logo.dart';
import '../../utils/theme/app_colors.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({Key? key}) : super(key: key);

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  LoginController controller = LoginController.to;

  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _rememberMe = false;

  late final Future<PackageInfo> _packageInfo = PackageInfo.fromPlatform();

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    controller.countryCodeController.text = '+91';
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Obx(
              () => Column(
                children: [
                  const SizedBox(height: 40),
                  _buildHeader(),
                  const SizedBox(height: 40),
                  _buildLoginForm(),
                  const SizedBox(height: 40),
                  // _buildForgotPassword(),
                  // const SizedBox(height: 32),
                  // _buildSocialLogin(),
                  // const SizedBox(height: 32),
                  _buildSignUpLink(),
                  const SizedBox(height: 24),
                  _buildPlatformInfo(),
                ],
              )
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Column(
      children: [
        const PhysioConnectLogo(
          size: LogoSize.extraLarge,
          variant: LogoVariant.colored,
          showText: true,
        ),
        const SizedBox(height: 16),
        /*Text(
          'Welcome Back',
          style: Theme.of(context).textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.bold,
            color: AppColors.textPrimary,
          ),
        ),*/
        const SizedBox(height: 40),
        Text(
          'Sign in to continue your physiotherapy journey',
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(
            color: AppColors.textSecondary,
          ),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }

  Widget _buildLoginForm() {
    return Form(
      key: controller.formKey,
      child: Column(
        children: [
          CustomTextField(
            controller: controller.mobileNumber,
            labelText: 'Mobile Number',
            hintText: 'Enter your mobile number',
            keyboardType: TextInputType.phone,
            prefixIcon: Icons.phone_android_outlined,
            validator: (value) {
              return value?.validateMobile();
            },
          ),
          const SizedBox(height: 40),
        /*  CustomTextField(
            controller: _passwordController,
            labelText: 'Password',
            hintText: 'Enter your password',
            obscureText: _obscurePassword,
            prefixIcon: Icons.lock_outline,
            suffixIcon: IconButton(
              icon: Icon(
                _obscurePassword ? Icons.visibility : Icons.visibility_off,
                color: AppColors.textMuted,
              ),
              onPressed: () {
                setState(() {
                  _obscurePassword = !_obscurePassword;
                });
              },
            ),
            validator: _validatePassword,
          ),
          const SizedBox(height: 16),
          _buildRememberMeRow(),
          const SizedBox(height: 24),*/
          CustomButton(
            text: 'Sign In',
            onPressed: _handleLogin,
            isLoading: controller.isLoading.value,
          ),
        ],
      ),
    );
  }

  Widget _buildRememberMeRow() {
    return Row(
      children: [
        Checkbox(
          value: _rememberMe,
          onChanged: (value) {
            setState(() {
              _rememberMe = value ?? false;
            });
          },
        ),
        Text(
          'Remember me',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ],
    );
  }

  /*Widget _buildForgotPassword() {
    return TextButton(
      onPressed: () => context.push('/forgot-password'),
      child: Text(
        'Forgot Password?',
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: AppColors.medicalBlue,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }*/

  Widget _buildSocialLogin() {
    return Column(
      children: [
        Row(
          children: [
            const Expanded(child: Divider()),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                'Or continue with',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppColors.textMuted,
                ),
              ),
            ),
            const Expanded(child: Divider()),
          ],
        ),
      ],
    );
  }

  Widget _buildSignUpLink() {
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              'Don\'t have an account? ',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            TextButton(
              onPressed: () => Get.offNamed(AppPage.signUpScreen),
              child: Text(
                'Sign Up',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppColors.medicalBlue,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        TextButton.icon(
          onPressed: () => Get.toNamed(AppPage.doctorApply),
          icon: const Icon(Icons.medical_services_outlined, size: 18),
          label: Text(
            'Are you a physiotherapist? Apply to join',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: AppColors.medicalBlue,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPlatformInfo() {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: Column(
        children: [
          Text(
            'Available on Android and the web (iOS & desktop).',
            style: textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            children: [
              _buildPlatformLink(Icons.android, 'Android app', PLAY_STORE_URL),
              _buildPlatformLink(Icons.language, 'Website', WEBSITE_URL),
            ],
          ),
          const SizedBox(height: 4),
          FutureBuilder<PackageInfo>(
            future: _packageInfo,
            builder: (context, snapshot) {
              final info = snapshot.data;
              if (info == null) return const SizedBox.shrink();
              final build =
                  info.buildNumber.isNotEmpty ? ' (${info.buildNumber})' : '';
              return Text(
                'v${info.version}$build',
                style: textTheme.bodySmall?.copyWith(color: AppColors.textMuted),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildPlatformLink(IconData icon, String label, String url) {
    return TextButton.icon(
      onPressed: () => launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      ),
      icon: Icon(icon, size: 18, color: AppColors.medicalBlue),
      label: Text(
        label,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: AppColors.medicalBlue,
              fontWeight: FontWeight.w600,
              decoration: TextDecoration.underline,
              decorationColor: AppColors.medicalBlue,
            ),
      ),
    );
  }

  String? _validateEmail(String? value) {
    if (value == null || value.isEmpty) {
      return 'Email is required';
    }
    if (!RegExp(r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$').hasMatch(value)) {
      return 'Please enter a valid email';
    }
    return null;
  }

/*  String? _validatePassword(String? value) {
    if (value == null || value.isEmpty) {
      return 'Password is required';
    }
    if (value.length < AppConstants.minPasswordLength) {
      return 'Password must be at least ${AppConstants.minPasswordLength} characters';
    }
    return null;
  }*/

  Future<void> _handleLogin() async {
    // if (!_formKey.currentState!.validate()) return;

    try {
      controller.signIn();
    } catch (e) {
      _showErrorSnackBar(e.toString());
    }
  }

  /*void _navigateToHome() {
    if (_selectedUserType == UserType.patient) {
      context.go('/bookingCalender'); // patient/home
    } else {
      context.go('/therapistSearch'); //therapist/dashboard
    }
  }*/

  void _showErrorSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: AppColors.error,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}
