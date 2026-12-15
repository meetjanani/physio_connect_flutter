import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:physio_connect/ui/doctor_application/doctor_application_model.dart';

/// A complete application, as the edge function returns it.
Map<String, dynamic> _row({
  String status = 'draft',
  Map<String, dynamic>? fieldReview,
}) => {
  'id': 7,
  'status': status,
  'round': 1,
  'mobileNumber': '+919876500000',
  'name': 'Asha Test',
  'email': 'asha@example.com',
  'qualification': 'BPT',
  'experience': '6 years',
  'regNumber': 'GPT-1234',
  'about': 'Sports injuries and back pain.',
  'sessionTypeIds': [1, 3],
  'suggestedPrice': 700,
  'cityStateId': 2,
  'cityName': 'Ahmedabad',
  'pincode': '380015',
  'areas': [
    {'areaId': 4, 'name': 'Satellite'},
    {'name': 'Bodakdev'},
  ],
  'photoPath': 'Doctor_Applications/uid/photo_1.jpg',
  'bankDocPath': 'Doctor_Applications/uid/bankDoc_1.pdf',
  'aadhaarFrontPath': 'Doctor_Applications/uid/aadhaarFront_1.jpg',
  'aadhaarBackPath': 'Doctor_Applications/uid/aadhaarBack_1.jpg',
  'agreedPlatformFee': true,
  'fieldReview': fieldReview,
  'submittedAt': '2026-12-15T04:30:00+00:00',
};

void main() {
  group('ApplicationStatus', () {
    test('parses database values', () {
      expect(
        ApplicationStatus.parse('changes_requested'),
        ApplicationStatus.changesRequested,
      );
      expect(ApplicationStatus.parse('resubmitted').waitingForAdmin, isTrue);
      expect(ApplicationStatus.parse(null), ApplicationStatus.draft);
      expect(ApplicationStatus.changesRequested.dbValue, 'changes_requested');
    });
  });

  group('DoctorApplication', () {
    test('reads a full row', () {
      final app = DoctorApplication.fromJson(_row());
      expect(app.id, 7);
      expect(app.sessionTypeIds, [1, 3]);
      expect(app.areas.length, 2);
      expect(app.areas.first.areaId, 4);
      expect(app.areas.last.isNew, isTrue);
      expect(app.missingRequired, isEmpty);
    });

    test('lists what is missing', () {
      final row = _row()
        ..['email'] = 'not-an-email'
        ..['pincode'] = '3800'
        ..['aadhaarBackPath'] = ''
        ..['agreedPlatformFee'] = false;
      final missing = DoctorApplication.fromJson(row).missingRequired;
      expect(missing, contains('Email'));
      expect(missing, contains('Pincode'));
      expect(missing, contains('Aadhaar card (front and back)'));
      expect(missing, contains('Agreement to the 20% platform fee'));
    });

    test('a draft can edit everything, a submitted one nothing', () {
      final draft = DoctorApplication.fromJson(_row());
      expect(ApplicationField.all.every(draft.canEdit), isTrue);
      final submitted = DoctorApplication.fromJson(_row(status: 'submitted'));
      expect(ApplicationField.all.any(submitted.canEdit), isFalse);
    });

    test('changes requested opens only the flagged fields', () {
      final app = DoctorApplication.fromJson(
        _row(
          status: 'changes_requested',
          fieldReview: {
            'name': {'mark': 'ok'},
            'aadhaar': {'mark': 'needs_change', 'note': 'Back side is blurry'},
            'about': {'mark': 'fixed'},
          },
        ),
      );
      expect(app.canEdit(ApplicationField.aadhaar), isTrue);
      expect(app.canEdit(ApplicationField.name), isFalse);
      expect(app.canEdit(ApplicationField.about), isFalse);
      expect(app.fieldsNeedingChange, [ApplicationField.aadhaar]);
      expect(app.fieldReview['aadhaar']!.note, 'Back side is blurry');
    });

    test('ignores unknown marks', () {
      final reviews = FieldReview.parseAll({
        'name': {'mark': 'maybe'},
        'email': {'mark': 'ok', 'note': ''},
      });
      expect(reviews.keys, ['email']);
      expect(reviews['email']!.toJson(), {'mark': 'ok'});
    });
  });

  group('area spelling', () {
    test('edit distance', () {
      expect(editDistance('kitten', 'sitting'), 3);
      expect(editDistance('', 'abc'), 3);
      expect(editDistance('same', 'same'), 0);
    });

    test('suggests a close existing area', () {
      const existing = ['Nehrunagar', 'Satellite', 'Bodakdev'];
      expect(closeExistingName('Naherunagar', existing), 'Nehrunagar');
      expect(closeExistingName('Satelite', existing), 'Satellite');
      // Same name in other case or spacing is not new: no suggestion.
      expect(closeExistingName('bodak dev', existing), isNull);
      // Nothing close.
      expect(closeExistingName('Science City', existing), isNull);
    });
  });

  group('fileTypeOf', () {
    test('recognises pictures and PDFs', () {
      expect(
        fileTypeOf(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]))?.$1,
        'jpg',
      );
      expect(
        fileTypeOf(Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D]))?.$1,
        'png',
      );
      expect(fileTypeOf(Uint8List.fromList('%PDF-1.7'.codeUnits))?.$1, 'pdf');
      expect(fileTypeOf(Uint8List.fromList('<html>'.codeUnits)), isNull);
    });
  });

  test('validators', () {
    expect(isValidEmail(' a@b.co '), isTrue);
    expect(isValidEmail('a@b'), isFalse);
    expect(isValidPincode('380015'), isTrue);
    expect(isValidPincode('38001'), isFalse);
  });
}
