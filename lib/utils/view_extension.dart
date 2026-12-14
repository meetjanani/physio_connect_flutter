import 'package:get/get.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:physio_connect/utils/theme/app_colors.dart';

extension ViewExtensions on void {
  showProgress() {
    Get.dialog(Container(
        alignment: FractionalOffset.center,
        child: const CircularProgressIndicator(strokeWidth: 1)));
  }

  void hideProgressBar() {
    Get.back();
  }

  showErrorSnackbar(String? message) {
    final text = (message == null || message.trim().isEmpty)
        ? 'Something went wrong. Please try again.'
        : message;
    // Message only: a fixed title like "Something went wrong" made simple
    // input prompts ("Please enter the 6-digit code") read like failures.
    Get.snackbar(
      '',
      text,
      titleText: const SizedBox.shrink(),
      messageText: Text(
        text,
        style: GoogleFonts.inter(
          color: Colors.white,
          fontSize: 14,
          fontWeight: FontWeight.w500,
          height: 1.35,
        ),
      ),
      colorText: Colors.white,
      backgroundColor: AppColors.errorDark,
      icon: const Icon(Icons.error_outline, color: Colors.white),
      margin: const EdgeInsets.all(12),
      borderRadius: 12,
    );
  }

  showSuccessSnackbar(String? message) {
    Get.snackbar(
      "Success",
      message ?? '',
      colorText: Colors.white,
      backgroundColor: AppColors.wellnessGreenDark,
      icon: const Icon(Icons.check_circle_outline, color: Colors.white),
      margin: const EdgeInsets.all(12),
      borderRadius: 12,
    );
  }

  showSnackbar(String? title,String? message) {
    Get.snackbar(title!, message!,
        colorText: Colors.black, backgroundColor: Colors.white);
  }
}

extension DateFormatExtensions on String {
  String getColabDateFormat() {
    String inputDateStr = this; // "2023-09-24T16:47:03.385503+00:00"
    DateTime inputDate = DateTime.parse(inputDateStr);

    String formattedDate = DateFormat('dd-MM-yyyy').format(inputDate);
    return formattedDate; // Output: Sep 24, 2023
  }
}

extension ScreenSizeResolutionDouble on double {
  dynamicHeight() {
    double originalHeight = 800;
    double currentHeight = Get.height;
    double givenHeight = this;
    double calculatedHeight = 0;
    calculatedHeight = ((currentHeight * givenHeight) / originalHeight);
    return calculatedHeight;
  }
  dynamicWidth() {
    double originalWidth = 375;
    double currentWidth = Get.height;
    double givenWidth = this;
    double calculatedWidth = 0;
    calculatedWidth = ((currentWidth * givenWidth) / originalWidth);
    return calculatedWidth;
  }
}

extension ScreenSizeResolutionInt on int {
  dynamicHeight() {
    double originalHeight = 800;
    double currentHeight = Get.height;
    int givenHeight = this;
    double calculatedHeight = 0;
    calculatedHeight = ((currentHeight * givenHeight) / originalHeight);
    return calculatedHeight;
  }
  dynamicWidth() {
    double originalWidth = 375;
    double currentWidth = Get.width;
    int givenWidth = this;
    double calculatedWidth = 0;
    calculatedWidth = ((currentWidth * givenWidth) / originalWidth);
    return calculatedWidth;
  }
}

circleProgressIndicator() =>
    Container(
        alignment: FractionalOffset.center,
        child: const CircularProgressIndicator(strokeWidth: 1));

myText({ required String title,
  Color textColor = Colors.white,
  FontWeight fontWeight = FontWeight.normal,
  double titleSize = 18}) =>
    Text(
      title,
      style: TextStyle(
          color: textColor, fontSize: titleSize, fontWeight: fontWeight),
    );


Widget buildDatePickerButton({
  required String label,
  required DateTime date,
  required VoidCallback onTap
}) {
  return InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(8),
    child: Container(
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.textMuted.withOpacity(0.3)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: GoogleFonts.inter(
                  textStyle: TextStyle(
                    fontSize: 12,
                    color: AppColors.textMuted,
                  ),
                ),
              ),
              SizedBox(height: 4),
              Text(
                DateFormat('dd MMM yyyy').format(date),
                style: GoogleFonts.inter(
                  textStyle: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          Spacer(),
          Icon(Icons.calendar_today, size: 16, color: AppColors.medicalBlue),
        ],
      ),
    ),
  );
}

Widget buildActionButton({
  required String label,
  required IconData icon,
  required Color color,
  required VoidCallback onTap,
  required VoidCallback onLongPress,
}) {
  return InkWell(
    onTap: onTap,
    onLongPress: onLongPress,
    borderRadius: BorderRadius.circular(8),
    child: Padding(
      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 20),
          SizedBox(height: 4),
          Text(
            label,
            style: GoogleFonts.inter(
              textStyle: TextStyle(
                fontSize: 12,
                color: color,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}