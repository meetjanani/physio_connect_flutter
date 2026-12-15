
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/animation.dart';
import 'package:get/get.dart';
import 'package:physio_connect/route/route_module.dart';
import 'package:physio_connect/ui/doctor_application/applicant_session.dart';

class SplashController extends GetxController {
  static SplashController get to => Get.find();

  late Animation<Offset> offsetAnimation;


  launchPage() async {
    await Future.delayed(const Duration(seconds: 3), () {});
    if (FirebaseAuth.instance.currentUser != null &&
        await ApplicantSession.load()) {
      // Signed in only to apply as a doctor: no platform account yet.
      Get.offNamed(AppPage.doctorApplication);
    } else if (FirebaseAuth.instance.currentUser != null) {
      Get.offNamed(AppPage.dashboardScreen);
    } else {
      Get.offNamed(AppPage.loginScreen);
    }
  }
}
