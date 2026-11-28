enum UserType { patient, doctor, admin }
enum BookingStatus { pending, confirmed, completed, cancelled, noShow, refunded }
enum PaymentStatus { paid, pending, refunded, failed }
enum LoadingStatusEnum { initial, loading, success }
enum ApiTypeEnum { get, post, delete, put }
bool isNumeric(String s) => s.isNotEmpty && double.tryParse(s) != null;