// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'doctor_model.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

DoctorModel _$DoctorModelFromJson(Map<String, dynamic> json) =>
    DoctorModel(
        id: (json['id'] as num?)?.toInt(),
        name: json['name'] as String?,
        degree: json['degree'] as String?,
        experience: json['experience'] as String?,
        drRegNumber: json['drRegNumber'] as String?,
        biodata: json['biodata'] as String?,
        profilePhotoUrl: json['profilePhotoUrl'] as String?,
        razorpayAccountId: json['razorpayAccountId'] as String?,
        razorpayAccountStatus: json['razorpayAccountStatus'] as String?,
        percentageSplit: (json['percentageSplit'] as num?)?.toInt(),
        userId: (json['userId'] as num?)?.toInt(),
        isActive: json['isActive'] as bool?,
        razorpayOnboardedAt: json['razorpayOnboardedAt'] as String?,
      )
      ..sessionTypeId = _sessionTypeIdFromJson(json['sessionTypeId'])
      ..timeSlotId = _timeSlotIdFromJson(json['timeSlotId']);

Map<String, dynamic> _$DoctorModelToJson(DoctorModel instance) =>
    <String, dynamic>{
      'id': instance.id,
      'name': instance.name,
      'degree': instance.degree,
      'experience': instance.experience,
      'drRegNumber': instance.drRegNumber,
      'biodata': instance.biodata,
      'profilePhotoUrl': instance.profilePhotoUrl,
      'razorpayAccountId': instance.razorpayAccountId,
      'razorpayAccountStatus': instance.razorpayAccountStatus,
      'percentageSplit': instance.percentageSplit,
      'sessionTypeId': instance.sessionTypeId,
      'timeSlotId': instance.timeSlotId,
      'userId': instance.userId,
      'isActive': instance.isActive,
      'razorpayOnboardedAt': instance.razorpayOnboardedAt,
    };
