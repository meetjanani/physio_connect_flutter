import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:physio_connect/route/route_module.dart';
import 'package:physio_connect/utils/view_extension.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../model/user_model_supabase.dart';
import '../ui/logIn/otp_bottomsheet.dart';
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

  void fbLogin(String phoneNumber) async {
    await secureStorageRepository.write(SecureStorage.userMobileNumberSessionStorage, phoneNumber);
    checkUserIsRegisteredOrNot(phoneNumber).then((isRegister) {
      if (isRegister) {
        signOutUser().then((value) => firebaseAuthCheck(phoneNumber));
      } else {
        Get.offNamed(AppPage.signUpScreen);
      }
    });
  }

  Future<bool> checkUserIsRegisteredOrNot(String phoneNumber) async {
    try {
      showProgress();
      return await Supabase.instance.client
          .from(DatabaseSchema.usersTable)
          .select('*')
          .eq(DatabaseSchema.userMobileNumber, phoneNumber.trim())
          .range(0, 1)
          .then((value) {
        hideProgressBar();
        return (value.length > 0);
      });
    } catch (e) {
      return await false;
    }
  }

  Future<void> signOutUser({navigateUser = false}) async {
    // Stop this device getting the signed-out user's notifications. Bounded
    // so a slow network never blocks logout.
    try {
      await PushNotificationService.instance.unregister().timeout(
        const Duration(seconds: 4),
      );
    } catch (_) {}
    FirebaseAuth.instance.signOut();
    if (navigateUser) Get.offNamed(AppPage.loginScreen);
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
      showProgress();
      //  FirebaseAuth.instance.setSettings(appVerificationDisabledForTesting: true,
      //  forceRecaptchaFlow: true);
      if (kIsWeb) {
        // Shows an invisible reCAPTCHA, then sends the SMS.
        _webConfirmation =
            await FirebaseAuth.instance.signInWithPhoneNumber(phoneNumber);
        hideProgressBar();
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
          hideProgressBar();
          Get.showErrorSnackbar(e.message);
        },
        codeSent: (String verificationId, int? resendToken) {
          hideProgressBar();
          // navigate to next screen
          navigateToOTPScreen(
              verificationId: verificationId, phoneNumber: phoneNumber);
        },
        codeAutoRetrievalTimeout: (String ConverificationId) {},
      );
    } on FirebaseAuthException catch (e) {
      hideProgressBar();
      Get.showErrorSnackbar(e.message);
    } catch (e) {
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
      showProgress();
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
      Get.back(); // dismiss progress bar
      if (e is FirebaseAuthException && e.code == 'invalid-verification-code') {
        print("codeSent exception");
        Get.showErrorSnackbar('${e.code} - ${e.message}');
      } else {
        Get.showErrorSnackbar('Firebase error occured.');
      }
    }
  }

  Future<void> getUserFromPhoneNumber(String phoneNumber) async {
    fetchUserProfile(phoneNumber)
        .then((data) {
      data.saveToSecureStorage();
      hideProgressBar();
      Get.offNamed(AppPage.dashboardScreen);
      Get.showSuccessSnackbar('Login successfully.');
    });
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
    showProgress();
    var mobileNumber = userRegisterData[DatabaseSchema.userMobileNumber];
    checkUserIsRegisteredOrNot(mobileNumber).then((isRegister) async {
      if (isRegister) {
        Get.showErrorSnackbar('User is already exists');
        fbLogin(mobileNumber);
      } else {
        // insert into Supabase
        await Supabase.instance.client
            .from(DatabaseSchema.usersTable)
            .insert([userRegisterData]).select();
        Get.showSuccessSnackbar('New user successfully created.');
        hideProgressBar();
        fbLogin(mobileNumber);
        // insert into Firebase
        /*CollectionReference users =
            FirebaseFirestore.instance.collection(DatabaseSchema.usersTable);
        users.add(userRegisterData).then((value) {

        }).catchError(
            (error){
              Get.showSuccessSnackbar('Failed to add user: $error');
            });*/
      }
    });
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