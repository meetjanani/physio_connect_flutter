

import '../../services/push/push_notification_service.dart';
import 'package:get/get.dart';
import 'package:physio_connect/supabase/supabase_controller.dart';

import '../../model/bookings_model.dart';
import '../../model/user_model_supabase.dart';
import '../../utils/constants.dart';

class DashboardController extends GetxController {
  static DashboardController get to => Get.find();
  DashboardController();

  SupabaseController supabaseController =
      SupabaseController.to;
  RxBool isLoading = false.obs;
  UserModelSupabase? userModelSupabase;
  RxList<BookingsModel> upComingBookings = RxList();

  @override
  void onInit() async {
    super.onInit();
    await fetchFirebaseToken();
    await fetchDoctorDetail();
    await getUpComingBookings();
  }

  Future<void> fetchFirebaseToken() async {
    userModelSupabase = await UserModelSupabase.getFromSecureStorage();
    // Registers this device (Android app, or this browser once the user has
    // allowed notifications) so the user's pushes reach it.
    await PushNotificationService.instance.registerForUser(
      userModelSupabase?.id ?? 0,
    );
  }

  // Loads linked doctor row for role-specific screens.
  Future<void> fetchDoctorDetail() async {
    var doctor = await supabaseController.getDoctorById(
        userModelSupabase?.doctorId ?? 0);
    doctor?.saveToSecureStorage();
  }

  Future<void> getUpComingBookings() async {
    userModelSupabase ??= await UserModelSupabase.getFromSecureStorage();
    final userId = userModelSupabase?.id ?? 0;
    if (userId > 0) {
      isLoading.value = true;
      try {
        final response = await supabaseController.getUpComingBookings(
          userId,
          isDoctorTypeUser(userModelSupabase),
        );
        upComingBookings.assignAll(response);
      } finally {
        isLoading.value = false;
      }
    }
  }

}