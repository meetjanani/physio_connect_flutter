/// Parsing and clean-up for the "PhysioConnect Doctor Profile Signup" Google
/// Form export (Responses > Download responses (.csv)).
///
/// Pure Dart: no Flutter, Supabase or Firebase imports, so it can be unit
/// tested on its own.
library;

/// Splits RFC 4180 CSV text into rows of cells. Handles quoted cells with
/// commas, doubled quotes and line breaks, CRLF line ends and a UTF-8 BOM.
List<List<String>> parseCsv(String text) {
  final List<List<String>> rows = [];
  var source = text;
  if (source.startsWith('﻿')) source = source.substring(1);

  List<String> row = [];
  final cell = StringBuffer();
  bool inQuotes = false;
  bool rowHasContent = false;

  void endCell() {
    row.add(cell.toString());
    cell.clear();
  }

  void endRow() {
    endCell();
    if (rowHasContent || row.any((value) => value.isNotEmpty)) rows.add(row);
    row = [];
    rowHasContent = false;
  }

  for (int i = 0; i < source.length; i++) {
    final char = source[i];
    if (inQuotes) {
      if (char == '"') {
        if (i + 1 < source.length && source[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        cell.write(char);
      }
      continue;
    }
    if (char == '"') {
      inQuotes = true;
      rowHasContent = true;
    } else if (char == ',') {
      endCell();
      rowHasContent = true;
    } else if (char == '\r') {
      // Ignore; the following \n ends the row.
    } else if (char == '\n') {
      endRow();
    } else {
      cell.write(char);
    }
  }
  if (cell.isNotEmpty || row.isNotEmpty || rowHasContent) endRow();
  return rows;
}

/// Collapses runs of whitespace and trims.
String cleanText(String? value) =>
    (value ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();

/// "ahmedabad " -> "Ahmedabad", "shivshakti nagar" -> "Shivshakti Nagar".
String titleCase(String value) {
  final text = cleanText(value);
  return text
      .split(' ')
      .map((word) {
        if (word.isEmpty) return word;
        // Keep words that are already mixed or upper case (e.g. "CG", "GIDC").
        if (word != word.toLowerCase()) return word;
        return word[0].toUpperCase() + word.substring(1);
      })
      .join(' ');
}

/// Lower case, letters and digits only. Used to match names that differ only
/// in spacing, case or punctuation ("Science City " == "science-city").
String matchKey(String? value) =>
    (value ?? '').toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

/// "Dr.Rekha Parmar" / "Dr Gopi Dholariya " / "dr. Kinjal Shah" -> name
/// without the title. The app adds "Dr." itself where it needs it.
String stripDoctorTitle(String value) {
  final text = cleanText(value);
  final stripped = text.replaceFirst(
    RegExp(r'^dr\.?\s*', caseSensitive: false),
    '',
  );
  return stripped.isEmpty ? text : cleanText(stripped);
}

/// "6 + year of experience " / "5+years" / "7+" / "2" -> "6+ years".
/// Returns the cleaned original text when no number is found.
String normalizeExperience(String value) {
  final text = cleanText(value);
  final match = RegExp(r'(\d+(?:\.\d+)?)').firstMatch(text);
  if (match == null) return text;
  final years = match.group(1)!;
  final plus = text.contains('+') ? '+' : '';
  final unit = years == '1' && plus.isEmpty ? 'year' : 'years';
  return '$years$plus $unit';
}

/// Every number in the free-text price ("650rs " -> [650],
/// "600-700Rs" -> [600, 700], "800 ,1000 rs" -> [800, 1000]).
List<int> parsePrices(String value) {
  return RegExp(r'\d+')
      .allMatches(value.replaceAll(',', ' '))
      .map((m) => int.tryParse(m.group(0)!) ?? 0)
      .where((price) => price > 0)
      .toList();
}

/// Splits one area cell into area names. People put several areas in one
/// answer ("Bodakdev, Vastrapur" or "Paldi / Vasna"). Text in brackets is a
/// landmark, not part of the name: "Chandkheda (new c g road )" ->
/// "Chandkheda".
List<String> splitAreaCell(String value) {
  final withoutBrackets = value.replaceAll(RegExp(r'\([^)]*\)'), ' ');
  return withoutBrackets
      .split(RegExp(r'[,/;&]|\band\b', caseSensitive: false))
      .map(titleCase)
      .where((area) => area.isNotEmpty)
      .toList();
}

/// Google Drive file id from a Forms upload link such as
/// `https://drive.google.com/u/2/open?usp=forms_web&id=1D29Xes...`, or from
/// `/file/d/<id>/view` links. Null when [url] is not a Drive link.
String? driveFileId(String url) {
  final text = url.trim();
  if (text.isEmpty) return null;
  final uri = Uri.tryParse(text);
  if (uri == null || !uri.host.contains('drive.google.com')) {
    if (uri == null || !uri.host.contains('docs.google.com')) return null;
  }
  final id = uri.queryParameters['id'];
  if (id != null && id.trim().isNotEmpty) return id.trim();
  final match = RegExp(r'/d/([A-Za-z0-9_-]+)').firstMatch(uri.path);
  return match?.group(1);
}

/// Column titles of the form, matched by prefix so small wording edits in the
/// form do not break the import.
class SignupColumns {
  static const String email = 'Username';
  static const String name = 'Name';
  static const String qualification = 'Education / Qualification';
  static const String experience = 'Years of Experience';
  static const String registration = 'Registration Number';
  static const String about = 'About Doctor';
  static const String specialties = 'Specialties';
  static const String price = 'Suggest Per-Session Price';
  static const String city = 'City';
  static const String pincode = 'Pincode';
  static const String areaFirst = 'Area — First';
  static const String areaSecond = 'Area — Second';
  static const String areaExtra = 'Additional Area';
  static const String profilePicture = 'Profile Picture';
  static const String platformFee = 'We Will Charge';
  static const String timestamp = 'Timestamp';
}

/// One doctor's answers from the signup form, cleaned up.
///
/// The bank passbook and Aadhaar columns are deliberately not read: they
/// are not needed for the profile and should not be copied anywhere.
class DoctorSignupRow {
  DoctorSignupRow({
    required this.email,
    required this.rawName,
    required this.qualification,
    required this.rawExperience,
    required this.registrationNumber,
    required this.about,
    required this.specialties,
    required this.rawPrice,
    required this.city,
    required this.pincode,
    required this.areas,
    required this.profilePictureUrl,
    required this.platformFeeAnswer,
    required this.submittedAt,
  });

  final String email;
  final String rawName;
  final String qualification;
  final String rawExperience;
  final String registrationNumber;
  final String about;
  final List<String> specialties;
  final String rawPrice;
  final String city;
  final String pincode;

  /// Areas from all three area columns, split and de-duplicated, in order.
  final List<String> areas;
  final String profilePictureUrl;
  final String platformFeeAnswer;
  final String submittedAt;

  String get name => stripDoctorTitle(rawName);
  String get experience => normalizeExperience(rawExperience);
  List<int> get suggestedPrices => parsePrices(rawPrice);
  bool get agreedToPlatformFee =>
      platformFeeAnswer.trim().toLowerCase().startsWith('agree');

  /// "Not get yet" and similar answers mean there is no number yet.
  bool get hasRegistrationNumber {
    final key = matchKey(registrationNumber);
    if (key.isEmpty) return false;
    return RegExp(r'\d').hasMatch(registrationNumber);
  }

  static int _column(List<String> header, String title) {
    final wanted = title.toLowerCase();
    for (int i = 0; i < header.length; i++) {
      if (cleanText(header[i]).toLowerCase().startsWith(wanted)) return i;
    }
    return -1;
  }

  /// Parses the whole export. Rows without an email are skipped. When one
  /// email appears more than once, the newest answer (last row) wins.
  static List<DoctorSignupRow> parseExport(String csvText) {
    final rows = parseCsv(csvText);
    if (rows.isEmpty) return [];
    final header = rows.first;
    final emailCol = _column(header, SignupColumns.email);
    if (emailCol < 0) {
      throw const FormatException(
        'This does not look like the doctor signup export: no "Username" '
        '(email) column.',
      );
    }
    // "City" must not match "Pincode" etc.; exact-prefix match is enough
    // because the form's city column is titled just "City".
    int col(String title) => _column(header, title);
    final nameCol = header.indexWhere(
      (h) => cleanText(h).toLowerCase() == SignupColumns.name.toLowerCase(),
    );

    String cell(List<String> row, int index) =>
        index >= 0 && index < row.length ? row[index] : '';

    final Map<String, DoctorSignupRow> byEmail = {};
    for (final row in rows.skip(1)) {
      final email = cleanText(cell(row, emailCol)).toLowerCase();
      if (email.isEmpty) continue;
      final List<String> areas = [];
      final Set<String> seen = {};
      for (final title in [
        SignupColumns.areaFirst,
        SignupColumns.areaSecond,
        SignupColumns.areaExtra,
      ]) {
        for (final area in splitAreaCell(cell(row, col(title)))) {
          if (seen.add(matchKey(area))) areas.add(area);
        }
      }
      byEmail[email] = DoctorSignupRow(
        email: email,
        rawName: cleanText(cell(row, nameCol)),
        qualification: cleanText(cell(row, col(SignupColumns.qualification))),
        rawExperience: cleanText(cell(row, col(SignupColumns.experience))),
        registrationNumber: cleanText(
          cell(row, col(SignupColumns.registration)),
        ),
        about: cleanText(cell(row, col(SignupColumns.about))),
        specialties: cell(
          row,
          col(SignupColumns.specialties),
        ).split(';').map(cleanText).where((s) => s.isNotEmpty).toList(),
        rawPrice: cleanText(cell(row, col(SignupColumns.price))),
        city: titleCase(
          cell(
            row,
            header.indexWhere(
              (h) =>
                  cleanText(h).toLowerCase() ==
                  SignupColumns.city.toLowerCase(),
            ),
          ),
        ),
        pincode: cleanText(cell(row, col(SignupColumns.pincode))),
        areas: areas,
        profilePictureUrl: cleanText(
          cell(row, col(SignupColumns.profilePicture)),
        ).split(';').first.trim(),
        platformFeeAnswer: cleanText(cell(row, col(SignupColumns.platformFee))),
        submittedAt: cleanText(cell(row, col(SignupColumns.timestamp))),
      );
    }
    return byEmail.values.toList();
  }
}
