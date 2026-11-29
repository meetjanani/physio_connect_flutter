import 'dart:convert';

import 'package:json_annotation/json_annotation.dart';
import 'package:physio_connect/model/session_type_model.dart';
import 'package:physio_connect/model/time_slots_model.dart';
import 'package:physio_connect/model/user_model_supabase.dart';

import 'doctor_model.dart';
part 'bookings_model.g.dart';

@JsonSerializable()
class BookingsModel {
  int id = 0;
  int userId = 0;
  String bookingStatus = "";
  int price = 0;
  int timeSlotId = 0;
  String timeSlotJson = "";
  int doctorId = 0;
  String? cityStateJson = "";
  String? areaJson = "";
  String doctorJson = "";
  int sessionTypeId = 0;
  String sessionTypeJson = "";
  String patientJson = "";
  String paymentStatus = "";
  String? paymentFailureReason;
  String? paymentId = "";
  String? orderId = "";
  String? signature = "";
  String? doctorNotes = "";
  String? address = "";
  String? latLong = "";
  String? paymentVerifiedAt = "";
  String? razorpayTransferId = "";
  String? transferStatus = "";
  double? platformFeeAmount;
  double? doctorAmount;
  String? razorpayRefundId = "";
  bool isBulkAppointment = false;
  String? bulkAppointmentId;
  int? rating;
  String? ratingComment;
  String? meetingUrl;
  String? meetingProvider;
  String? guestEmail;
  String bookingDate = DateTime.now().toString();
  String createdAt = DateTime.now().toString();

  BookingsModel({
    required this.id,
    required this.userId,
    required this.bookingStatus,
    required this.price,
    required this.timeSlotId,
    required this.timeSlotJson,
    required this.doctorId,
    this.cityStateJson,
    this.areaJson,
    required this.doctorJson,
    required this.sessionTypeId,
    required this.sessionTypeJson,
    required this.patientJson,
    required this.paymentStatus,
    required this.paymentId,
    required this.orderId,
    required this.signature,
    required this.doctorNotes,
    required this.address,
    required this.latLong,
    required this.guestEmail,
    required this.bookingDate,
    required this.createdAt,
    this.isBulkAppointment = false,
    this.bulkAppointmentId,
  });

  static List<BookingsModel> fromJsonList(List<dynamic> dataList) {
    List<BookingsModel> record = [];
    for (var e in dataList) {
      record.add(_$BookingsModelFromJson(e));
    }
    return record;
  }

  factory BookingsModel.fromJson(Map<String, dynamic> data) =>
      _$BookingsModelFromJson(data);

  Map<String, dynamic> toJson() => _$BookingsModelToJson(this);

  DoctorModel aDoctor() => DoctorModel.fromJson(jsonDecode(this.doctorJson));
  UserModelSupabase aPatient() =>
      UserModelSupabase.fromJson(jsonDecode(this.patientJson));
  TimeSlotModel aTimeslot() =>
      TimeSlotModel.fromJson(jsonDecode(this.timeSlotJson));
  SessionTypeModel aSessionType() =>
      SessionTypeModel.fromJson(jsonDecode(this.sessionTypeJson));

  /// Crash-safe versions of the JSON snapshot readers above. Legacy or draft
  /// rows can hold an empty or malformed JSON string; these return a
  /// placeholder model instead of throwing, so one bad row never breaks a
  /// list or a report.
  DoctorModel safeDoctor() {
    try {
      final decoded = jsonDecode(doctorJson);
      if (decoded is Map<String, dynamic>) return DoctorModel.fromJson(decoded);
    } catch (_) {}
    return DoctorModel(
      id: 0,
      name: '',
      degree: '',
      experience: '',
      drRegNumber: '',
      biodata: '',
      razorpayAccountId: '',
      razorpayAccountStatus: '',
      percentageSplit: null,
      userId: doctorId,
    );
  }

  UserModelSupabase safePatient() {
    try {
      final decoded = jsonDecode(patientJson);
      if (decoded is Map<String, dynamic>) {
        return UserModelSupabase.fromJson(decoded);
      }
    } catch (_) {}
    return UserModelSupabase(
      id: userId,
      name: '',
      doctorName: '',
      doctorId: 0,
      mobileNumber: '',
    );
  }

  TimeSlotModel safeTimeslot() {
    try {
      final decoded = jsonDecode(timeSlotJson);
      if (decoded is Map<String, dynamic>) {
        return TimeSlotModel.fromJson(decoded);
      }
    } catch (_) {}
    return TimeSlotModel(id: timeSlotId, time: '', isBooked: false);
  }

  SessionTypeModel safeSessionType() {
    try {
      final decoded = jsonDecode(sessionTypeJson);
      if (decoded is Map<String, dynamic>) {
        return SessionTypeModel.fromJson(decoded);
      }
    } catch (_) {}
    return SessionTypeModel(
      id: sessionTypeId,
      name: '',
      description: '',
      duration: '',
      price: price,
      imageUrl: null,
    );
  }

  bool get isOnlineSession {
    try {
      return aSessionType().isOnline;
    } catch (_) {
      return false;
    }
  }
}
