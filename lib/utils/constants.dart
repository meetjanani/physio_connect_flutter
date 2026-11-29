import '../model/user_model_supabase.dart';
import 'enum.dart';

const LAT_LONG_SEPRATOR = "@-@";

/// Legacy allowlist kept only as a fallback while existing doctor rows
/// may still have blank/incorrect [userType] in Supabase.
const DOCTOR_USER_ID_LIST = [3, 8, 65];

/// Resolves doctor role from [UserModelSupabase.userType], with a legacy
/// ID allowlist fallback for older accounts.
bool isDoctorTypeUser(UserModelSupabase? user) {
  if (user == null) return false;
  final type = (user.userType ?? '').toLowerCase().trim();
  if (type == UserType.admin.name) return false;
  if (type == UserType.doctor.name || type == 'doctor') return true;
  if (type == UserType.patient.name || type == 'patient') return false;
  return DOCTOR_USER_ID_LIST.contains(user.id);
}

/// Admin phone allowlist (E.164, same format the login screen submits).
/// `+919999000001` is a Firebase Console test number with a static OTP.
const List<String> ADMIN_MOBILE_LIST = [
  '+919999000001', // Primary Admin (Firebase test OTP)
];

/// Resolves admin role from [ADMIN_MOBILE_LIST] first, then from
/// [UserModelSupabase.userType] == 'admin'.
bool isAdminTypeUser(UserModelSupabase? user) {
  if (user == null) return false;
  final mobile = (user.mobileNumber ?? '').replaceAll(' ', '').trim();
  if (mobile.isNotEmpty) {
    if (ADMIN_MOBILE_LIST.contains(mobile)) return true;
    // Older rows may store the 10-digit number without the country code.
    if (mobile.length == 10 && ADMIN_MOBILE_LIST.contains('+91$mobile')) {
      return true;
    }
  }
  final type = (user.userType ?? '').toLowerCase().trim();
  return type == UserType.admin.name;
}

/// Start of the admin "Lifetime" date filter (first day of platform data).
final DateTime PLATFORM_LIFETIME_START_DATE = DateTime(2025, 1, 1);

/// Platform share used when a paid booking has no stored split
/// (doctor gets [DEFAULT_DOCTOR_PERCENTAGE_SPLIT]%).
const int DEFAULT_DOCTOR_PERCENTAGE_SPLIT = 85;

/// Patient cancel: full refund if cancelled more than this many hours ahead.
const int FREE_CANCEL_HOURS = 24;

const String SUPPORT_WHATSAPP = '919510443624';
const String SUPPORT_EMAIL = 'physioconnect.app@gmail.com';

/// Terms of Service page (source: web/pages/terms.html).
const String TERMS_OF_SERVICE_URL =
    'https://physio-connect-app.web.app/pages/terms.html';
/// Public app listings shown on the login footer.
const String PLAY_STORE_URL =
    'https://play.google.com/store/apps/details?id=com.physio.connect.physio_connect';
const String WEBSITE_URL = 'https://physio-connect-app.web.app/';
const String APP_SHARE_MESSAGE =
    'Better movement starts with the right care. PhysioConnect connects you '
    'with trusted physiotherapists for personalized care at home. Share the '
    'journey to feeling stronger with someone you care about!\n\n'
    'Download: http://play.google.com/store/apps/details?id=com.physio.connect.physio_connect&hl=en_IN';
