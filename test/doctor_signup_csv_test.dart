import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:physio_connect/ui/admin/doctor_onboarding/doctor_onboarding_service.dart';
import 'package:physio_connect/ui/admin/doctor_onboarding/doctor_signup_csv.dart';

/// Made-up answers in the same shape as the Google Form export.
const String _export =
    '﻿"Timestamp","Username","Name","Education / Qualification",'
    '"Years of Experience","Registration Number / Licence Number",'
    '"About Doctor (3-4 lines)","Specialties",'
    '"Suggest Per-Session Price Based On Your Location And Expertise","City",'
    '"Pincode","Area — First Preference","Area — Second Preference",'
    '"Additional Area (Optional)","Profile Picture",'
    '"Passbook Front Page / Cancelled Cheque","Aadhaar Card — Front & Back",'
    '"Downloaded the PhysioConnect App?","We Will Charge a 20% Platform Fee"\r\n'
    '"2026/09/28 9:58:46 PM GMT+5:30","Test.One@Example.com","Dr.Asha Test",'
    '"BPT","6 + year of experience ","GPT -1234",'
    '"Line one, with a comma\nand a ""quote""",'
    '"Physiotherapy Rehabilitation;Sports Rehabilitation","600-700Rs",'
    '"ahmedabad ","380007","Paldi , Vasna","vasna","Chandkheda (new c g road )",'
    '"https://drive.google.com/u/2/open?usp=forms_web&id=1AbC_d-9",'
    '"https://drive.google.com/x","https://drive.google.com/y","Yes","Agree"\r\n'
    '"2026/10/05 10:09:27 AM GMT+5:30","two@example.com","Dr Ravi Test ",'
    '"MPT","2+","Not get yet","Hi","General Consultation / Guidance","700",'
    '"Gandhinagar ","382010","Gandhinagar ","Kalol","","","","","",""\r\n';

void main() {
  group('parseCsv', () {
    test('handles quotes, commas, line breaks and CRLF', () {
      final rows = parseCsv('a,"b,c","d\n""e"""\r\n1,2,3\r\n');
      expect(rows, [
        ['a', 'b,c', 'd\n"e"'],
        ['1', '2', '3'],
      ]);
    });
  });

  group('DoctorSignupRow.parseExport', () {
    final rows = DoctorSignupRow.parseExport(_export);

    test('reads every signup, keyed by lower-case email', () {
      expect(rows.length, 2);
      expect(rows.first.email, 'test.one@example.com');
    });

    test('cleans up the messy fields', () {
      final row = rows.first;
      expect(row.name, 'Asha Test');
      expect(row.experience, '6+ years');
      expect(row.suggestedPrices, [600, 700]);
      expect(row.city, 'Ahmedabad');
      expect(row.areas, ['Paldi', 'Vasna', 'Chandkheda']);
      expect(row.specialties, [
        'Physiotherapy Rehabilitation',
        'Sports Rehabilitation',
      ]);
      expect(row.about, 'Line one, with a comma and a "quote"');
      expect(row.agreedToPlatformFee, isTrue);
      expect(row.hasRegistrationNumber, isTrue);
      expect(driveFileId(row.profilePictureUrl), '1AbC_d-9');
    });

    test('second row: no registration number, no fee answer', () {
      final row = rows[1];
      expect(row.name, 'Ravi Test');
      expect(row.experience, '2+ years');
      expect(row.hasRegistrationNumber, isFalse);
      expect(row.agreedToPlatformFee, isFalse);
      expect(row.areas, ['Gandhinagar', 'Kalol']);
    });

    test('rejects a file without the email column', () {
      expect(
        () => DoctorSignupRow.parseExport('"A","B"\n"1","2"\n'),
        throwsFormatException,
      );
    });
  });

  group('DoctorOnboardingService helpers', () {
    final sessionTypes = [
      {'id': 1, 'name': 'Physiotherapy Rehabilitation'},
      {'id': 2, 'name': 'Sports Rehab & Injury'},
      {'id': 3, 'name': 'Online Consultation'},
    ];

    test('matches specialties to session types', () {
      expect(
        DoctorOnboardingService.matchSessionType(
          'physiotherapy rehabilitation',
          sessionTypes,
        ),
        1,
      );
      expect(
        DoctorOnboardingService.matchSessionType(
          'Pelvic Health / Women Health Physiotherapy',
          sessionTypes,
        ),
        isNull,
      );
    });

    test('matches a city stored with its state', () {
      final cities = [
        {'id': 4, 'cityStateName': 'Gujarat — Ahmedabad'},
        {'id': 5, 'cityStateName': 'Surat'},
      ];
      expect(DoctorOnboardingService.matchCity('ahmedabad', cities), 4);
      expect(DoctorOnboardingService.matchCity('Surat ', cities), 5);
      expect(DoctorOnboardingService.matchCity('Tirupur', cities), isNull);
    });

    test('normalizes Indian mobile numbers', () {
      expect(
        DoctorOnboardingService.normalizeIndianMobile('98765 43210'),
        '+919876543210',
      );
      expect(
        DoctorOnboardingService.normalizeIndianMobile('+91-9876543210'),
        '+919876543210',
      );
      expect(DoctorOnboardingService.normalizeIndianMobile('12345'), isNull);
    });

    test('builds a Drive download link and detects pictures', () {
      expect(
        DoctorOnboardingService.photoDownloadUrl(
          'https://drive.google.com/u/2/open?usp=forms_web&id=1AbC',
        ),
        'https://drive.google.com/uc?export=download&id=1AbC',
      );
      expect(
        DoctorOnboardingService.imageTypeOf(
          Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]),
        )?.$2,
        'image/jpeg',
      );
      expect(
        DoctorOnboardingService.imageTypeOf(
          Uint8List.fromList('<!DOCTYPE html>'.codeUnits),
        ),
        isNull,
      );
    });
  });
}
