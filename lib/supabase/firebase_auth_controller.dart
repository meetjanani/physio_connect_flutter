import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:physio_connect/route/route_module.dart';
import 'package:physio_connect/utils/view_extension.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../model/user_model_supabase.dart';
import '../route/route_guards.dart';
import '../ui/book_session/booking_controller.dart';
import '../ui/booking_history/booking_history_controller.dart';
import '../ui/dashboard/dashboard_controller.dart';
import '../ui/logIn/otp_bottomsheet.dart';
import '../ui/profile/profile_about_us_controller.dart';
import '../utils/app_shared_preference.dart';
import '../utils/database_schema.dart';
import '../services/push/push_notification_service.dart';

class FirebaseAuthController extends GetxController {
  static FirebaseAuthController get to => Get.find();

  var isLoginRequest = true;
  var userRegisterData = null;

  /// Web-only: result of [FirebaseAuth.signInWithPhoneNumber], used to confirm
  /// the OTP (browsers don't support `verifyPhoneNumber`).
  ConfirmationResult? _webConfirmation;

  void _showProgressDialog() {
    if (Get.isDialogOpen != true) {
      showProgress();
    }
  }

  void _hideProgressDialog() {
    if (Get.isDialogOpen == true) {
      hideProgressBar();
    }
  }

  void fbLogin(String phoneNumber) async {
    await secureStorageRepository.write(
      SecureStorage.userMobileNumberSessionStorage,
      phoneNumber,
    );
    final isRegister = await checkUserIsRegisteredOrNot(phoneNumber);
    if (isRegister) {
      await signOutUser();
      await firebaseAuthCheck(phoneNumber);
    } else {
      Get.offNamed(AppPage.signUpScreen);
    }
  }

  Future<bool> checkUserIsRegisteredOrNot(String phoneNumber) async {
    try {
      _showProgressDialog();
      final value = await Supabase.instance.client
          .from(DatabaseSchema.usersTable)
          .select('*')
          .eq(DatabaseSchema.userMobileNumber, phoneNumber.trim())
          .range(0, 1);
      _hideProgressDialog();
      return value.isNotEmpty;
    } catch (e) {
      _hideProgressDialog();
      return false;
    }
  }

  Future<void> signOutUser({bool navigateUser = false}) async {
    // Stop this device getting the signed-out user's notifications. Bounded
    // so a slow network never blocks logout.
    try {
      await PushNotificationService.instance.unregister().timeout(
        const Duration(seconds: 4),
      );
    } catch (_) {}
    try {
      await FirebaseAuth.instance.signOut();
    } catch (_) {}
    AdminGuard.markAdminSession(false);
    await secureStorageRepository.delete(SecureStorage.patientJson);
    await secureStorageRepository.delete(SecureStorage.doctorJson);
    if (navigateUser) {
      await secureStorageRepository.delete(
        SecureStorage.userMobileNumberSessionStorage,
      );
      _clearSessionControllers();
      Get.offAllNamed(AppPage.loginScreen);
    }
  }

  void _clearSessionControllers() {
    if (Get.isRegistered<DashboardController>()) {
      Get.delete<DashboardController>(force: true);
    }
    if (Get.isRegistered<BookingHistoryController>()) {
      Get.delete<BookingHistoryController>(force: true);
    }
    if (Get.isRegistered<ProfileAboutUsController>()) {
      Get.delete<ProfileAboutUsController>(force: true);
    }
    if (Get.isRegistered<BookingController>()) {
      Get.delete<BookingController>(force: true);
    }
  }

    Future<void> firebaseAuthCheck(String phoneNumber) async {
    var currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser != null) {
      // SecureStorageRepository.to.writeObject('fbUser', currentUser);
    } else {
      firebasePhoneSignIn(phoneNumber);
    }
  }

  void firebasePhoneSignIn(String phoneNumber) async {
    try {
      _showProgressDialog();
      //  FirebaseAuth.instance.setSettings(appVerificationDisabledForTesting: true,
      //  forceRecaptchaFlow: true);
      if (kIsWeb) {
        // Shows an invisible reCAPTCHA, then sends the SMS.
        _webConfirmation =
            await FirebaseAuth.instance.signInWithPhoneNumber(phoneNumber);
        _hideProgressDialog();
        navigateToOTPScreen(
            verificationId: _webConfirmation!.verificationId,
            phoneNumber: phoneNumber);
        return;
      }
      await FirebaseAuth.instance.verifyPhoneNumber(
        timeout: const Duration(seconds: 60),
        phoneNumber: phoneNumber,
        verificationCompleted: (PhoneAuthCredential credential) async {
          print("verificationCompleted");
        },
        verificationFailed: (FirebaseAuthException e) {
          _hideProgressDialog();
          Get.showErrorSnackbar(friendlyAuthError(e));
        },
        codeSent: (String verificationId, int? resendToken) {
          _hideProgressDialog();
          // navigate to next screen
          navigateToOTPScreen(
              verificationId: verificationId, phoneNumber: phoneNumber);
        },
        codeAutoRetrievalTimeout: (String ConverificationId) {},
      );
    } on FirebaseAuthException catch (e) {
      _hideProgressDialog();
      Get.showErrorSnackbar(friendlyAuthError(e));
    } catch (e) {
      _hideProgressDialog();
      print(e.toString());
    }
  }

  void navigateToOTPScreen(
      {required String verificationId, required String phoneNumber}) {
    showModalBottomSheet(
        isScrollControlled: true,
        useRootNavigator: true,
        isDismissible: false,
        shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(40),
            )),
        context: Get.context!,
        builder: (context) {
          return WillPopScope(
            onWillPop: () async {
              return false;
            },
            child: Padding(
              padding: EdgeInsets.only(
                  bottom: MediaQuery.of(context).viewInsets.bottom),
              child: OtpPage(
                verificationId: verificationId,
                phoneNumber: phoneNumber,
              ),
            ),
          );
        });
  }

  Future<void> verifyOtpForLoginUser(
      String verificationId, String otp, String phoneNumber) async {
    try {
      _showProgressDialog();
      String smsCode = otp;
      if (kIsWeb && _webConfirmation != null) {
        await _webConfirmation!.confirm(smsCode);
        await getUserFromPhoneNumber(phoneNumber);
        return;
      }
      PhoneAuthCredential credential = await PhoneAuthProvider.credential(
          verificationId: verificationId, smsCode: smsCode);
      await FirebaseAuth.instance
          .signInWithCredential(credential)
          .then((authResult) async {
        await getUserFromPhoneNumber(phoneNumber);
      });
    } catch (e) {
      _hideProgressDialog(); // dismiss progress bar
      if (e is FirebaseAuthException) {
        Get.showErrorSnackbar(friendlyAuthError(e));
      } else {
        Get.showErrorSnackbar('We couldn\'t verify the code. Please try again.');
      }
    }
  }

  Future<void> getUserFromPhoneNumber(String phoneNumber) async {
    try {
      final data = await fetchUserProfile(phoneNumber);
      await data.saveToSecureStorage();
      _clearSessionControllers();
      _hideProgressDialog();
      Get.offAllNamed(AppPage.dashboardScreen);
      Get.showSuccessSnackbar('Login successfully.');
    } catch (e) {
      _hideProgressDialog();
      Get.showErrorSnackbar('Could not load user profile. Please try again.');
    }
  }

  Future<UserModelSupabase> fetchUserProfile(String phoneNumber) async {
    var userProfile = await Supabase.instance.client
        .from(DatabaseSchema.usersTable)
        .select('*')
        .eq(DatabaseSchema.userMobileNumber, phoneNumber)
        .limit(1);
    return UserModelSupabase.fromJson(userProfile[0]);
  }

  void fbRegister() async {
    try {
      var mobileNumber = userRegisterData[DatabaseSchema.userMobileNumber];
      final isRegister = await checkUserIsRegisteredOrNot(mobileNumber);
      if (isRegister) {
        Get.showErrorSnackbar('User is already exists');
        fbLogin(mobileNumber);
      } else {
        _showProgressDialog();
        await Supabase.instance.client
            .from(DatabaseSchema.usersTable)
            .insert([userRegisterData]).select();
        _hideProgressDialog();
        Get.showSuccessSnackbar('New user successfully created.');
        fbLogin(mobileNumber);
      }
    } catch (e) {
      _hideProgressDialog();
      debugPrint('Failed to register user: $e');
      Get.showErrorSnackbar(
        'We couldn\'t create your account. Please try again.',
      );
    }
    isLoginRequest = false;
  }

/* Future<UserModelSupabase> getUserById(int userId) async {
    var response = await Supabase.instance.client
        .from(DatabaseSchema.usersTable)
        .select('*')
        .eq(DatabaseSchema.usersId, userId)
        .limit(1);
    setUserModel(UserModelSupabase.fromJson(response[0]));
    return UserModelSupabase.fromJson(response[0]);
  }*/
}

/// Turns Firebase phone-auth errors into short messages a patient can act on,
/// instead of showing raw codes like `invalid-verification-code - ...`.
String friendlyAuthError(FirebaseAuthException e) {
  switch (e.code) {
    case 'invalid-verification-code':
      return 'That code is incorrect. Please check the SMS and try again.';
    case 'session-expired':
    case 'code-expired':
      return 'This code has expired. Tap Resend OTP to get a new one.';
    case 'invalid-phone-number':
      return 'Please enter a valid mobile number.';
    case 'too-many-requests':
    case 'quota-exceeded':
      return 'Too many attempts. Please wait a few minutes and try again.';
    case 'network-request-failed':
      return 'No internet connection. Please check your network and try again.';
    case 'user-disabled':
      return 'This account has been disabled. Please contact support.';
    default:
      return 'We couldn\'t verify your number. Please try again.';
  }
}
