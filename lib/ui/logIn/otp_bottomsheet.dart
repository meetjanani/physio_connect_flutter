import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:otp_text_field/otp_text_field.dart';
import 'package:otp_text_field/style.dart';
import 'package:physio_connect/ui/signUp/signup_controller.dart';
import 'package:physio_connect/utils/theme/app_colors.dart';

import '../../custom_widget/custom_button.dart';
import '../../supabase/firebase_auth_controller.dart';
import '../../utils/view_extension.dart';

class OtpPage extends StatefulWidget {
  OtpPage({required this.verificationId, required this.phoneNumber, Key? key})
      : super(key: key);
  final String verificationId;
  final String phoneNumber;

  @override
  State<OtpPage> createState() => _OtpPageState();
}

class _OtpPageState extends State<OtpPage> {
  SignUpController controller = SignUpController.to;
  FirebaseAuthController firebaseController = FirebaseAuthController.to;
  /*late OTPTextEditController otpController;
  late OTPInteractor _otpInteractor;
  final scaffoldKey = GlobalKey();*/
  @override
  void initState() {
    super.initState();
    controller.pin.value = '';
    controller.startTimer();
  }

  @override
  void dispose() {
    controller.timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.max,
          children: [
            Container(
              width: Get.width,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(25), topRight: Radius.circular(25)),
                color: Colors.white,
              ),
              child: Padding(
                padding: const EdgeInsets.all(20.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 10),
                    Text(
                      'Enter Verification Code',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                   /* text('Enter Verification Code', Colors.black, 22,
                        FontWeight.w800),*/
                    const SizedBox(height: 6),
                    Text(
                      widget.phoneNumber.trim().isEmpty
                          ? 'Enter the 6-digit code we sent to your phone.'
                          : 'Enter the 6-digit code sent to ${widget.phoneNumber.trim()}',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                    /*text('Enter 6 digits OTP that you received on your phone. ',
                        hintTextColor, 14, FontWeight.w500),*/
                    const SizedBox(height: 24),
                    LayoutBuilder(
                      builder: (context, constraints) {
                      // Size the six boxes to the space we actually have so
                      // they never overflow on narrow phones.
                      final available = constraints.maxWidth;
                      final fieldWidth =
                          ((available - 5 * 8) / 6).clamp(36.0, 52.0);
                      return OTPTextField(
                        length: 6,
                        controller: controller.otpController,
                        width: available,
                        fieldWidth: fieldWidth,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                        textFieldAlignment: MainAxisAlignment.spaceBetween,
                        fieldStyle: FieldStyle.box,
                        outlineBorderRadius: 12,
                        otpFieldStyle: OtpFieldStyle(
                            backgroundColor: AppColors.backgroundLight,
                            borderColor: AppColors.border,
                            disabledBorderColor: AppColors.border,
                            enabledBorderColor: AppColors.borderDark,
                            focusBorderColor: AppColors.medicalBlue),
                        onChanged: (pin) {
                          controller.pin.value = pin;
                        },
                        onCompleted: (pin) {
                          controller.pin.value = pin.toString();
                        },
                      );
                      },
                    ),
                    const SizedBox(height: 24),
                    CustomButton(
                      text: 'Confirm',
                      onPressed: () {
                        final otp = controller.pin.value.trim();
                        if (otp.length != 6) {
                          Get.showErrorSnackbar(
                            'Please enter the 6-digit verification code.',
                          );
                          return;
                        }
                        // verify OTP function
                        firebaseController.verifyOtpForLoginUser(
                          widget.verificationId,
                          otp,
                          widget.phoneNumber,
                        );
                      },
                      isLoading: false,
                    ),
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          'Didn\'t get the code? ',
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                        Obx(
                              () => controller.seconds.value == 0 ?
                          InkWell(
                              onTap: () {
                                // controller.resend();
                                verifyOtp();
                              },
                              child: Text(
                                'Resend',
                                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                  color: AppColors.medicalBlue,
                                  fontWeight: FontWeight.w600,
                                ),
                              )) :
                          Text(
                            'Resend in ${controller.seconds}s',
                            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: AppColors.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: Get.width / 20),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void verifyOtp() {
     Get.back(); // dismiss otp screen
    controller.firebaseController
            .fbLogin(widget.phoneNumber);
  }
}