import 'dart:convert';
import 'dart:typed_data';
import 'crypto_zip.dart';

class ParsedAccountRow {
  final String username;
  final int server;
  final String character;
  final String displayName;

  const ParsedAccountRow({
    required this.username,
    required this.server,
    this.character = '',
    this.displayName = '',
  });
}

/// Parses bulk account lists from:
/// - Pipe/tab/semicolon/comma text (`tk|sv|ten` or `tk|mk|sv|ten` — password is NEVER stored!)
/// - CSV files (with or without header row)
/// - Excel `.xlsx` spreadsheets (pure-Dart OOXML reader)
/// And generates a valid downloadable `.xlsx` template file.
class BulkAccountImporter {
  static int? _parseServer(String token) {
    final clean = token.trim();
    if (clean.isEmpty) return null;
    final match = RegExp(r'^(?:vnm-?)?s?(\d+)$', caseSensitive: false)
        .firstMatch(clean);
    if (match == null) return null;
    final n = int.tryParse(match.group(1)!);
    return (n != null && n > 0 && n <= 99999) ? n : null;
  }

  static List<ParsedAccountRow> parseText(
    String raw, {
    int defaultServer = 552,
  }) {
    final rows = <List<String>>[];
    for (final rawLine in raw.split(RegExp(r'[\r\n]+'))) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      final parts = line.contains('|')
          ? line.split('|')
          : line.contains('\t')
              ? line.split('\t')
              : line.contains(';')
                  ? line.split(';')
                  : line.split(',');
      rows.add(parts.map((e) => e.trim().replaceAll('"', '')).toList());
    }
    return _rowsToAccounts(rows, defaultServer: defaultServer);
  }

  static List<ParsedAccountRow> parseXlsx(
    Uint8List xlsxBytes, {
    int defaultServer = 552,
  }) {
    final archive = MiniZip.readArchive(xlsxBytes);
    if (archive.isEmpty) return const [];

    // 1. Parse sharedStrings.xml if present.
    final sharedStrings = <String>[];
    final ssEntry = archive['xl/sharedStrings.xml'];
    if (ssEntry != null) {
      final xml = utf8.decode(ssEntry, allowMalformed: true);
      final siRegex = RegExp(r'<si[^>]*>(.*?)</si>', dotAll: true);
      final tRegex = RegExp(r'<t[^>]*>(.*?)</t>', dotAll: true);
      for (final si in siRegex.allMatches(xml)) {
        final buf = StringBuffer();
        for (final t in tRegex.allMatches(si.group(1)!)) {
          buf.write(_unescapeXml(t.group(1)!));
        }
        sharedStrings.add(buf.toString().trim());
      }
    }

    // 2. Find first worksheet XML.
    final sheetKey = archive.keys.firstWhere(
      (k) => k.startsWith('xl/worksheets/sheet') && k.endsWith('.xml'),
      orElse: () => '',
    );
    if (sheetKey.isEmpty) return const [];
    final sheetXml = utf8.decode(archive[sheetKey]!, allowMalformed: true);

    final rows = <List<String>>[];
    final rowRegex = RegExp(r'<row[^>]*>(.*?)</row>', dotAll: true);
    final cellRegex = RegExp(
      r'<c\b([^>]*)>(.*?)</c>',
      dotAll: true,
    );
    for (final rowMatch in rowRegex.allMatches(sheetXml)) {
      final cells = <String>[];
      for (final cellMatch in cellRegex.allMatches(rowMatch.group(1)!)) {
        final attrs = cellMatch.group(1)!;
        final body = cellMatch.group(2)!;
        final isShared = RegExp(r't="s"').hasMatch(attrs);
        final isInline = RegExp(r't="inlineStr"').hasMatch(attrs);
        var value = '';
        if (isInline) {
          final tm = RegExp(r'<t[^>]*>(.*?)</t>', dotAll: true).firstMatch(body);
          value = tm != null ? _unescapeXml(tm.group(1)!) : '';
        } else {
          final vm = RegExp(r'<v>(.*?)</v>', dotAll: true).firstMatch(body);
          if (vm != null) {
            final raw = vm.group(1)!.trim();
            if (isShared) {
              final idx = int.tryParse(raw);
              if (idx != null && idx >= 0 && idx < sharedStrings.length) {
                value = sharedStrings[idx];
              }
            } else {
              value = _unescapeXml(raw);
            }
          }
        }
        cells.add(value.trim());
      }
      if (cells.any((c) => c.isNotEmpty)) {
        rows.add(cells);
      }
    }
    return _rowsToAccounts(rows, defaultServer: defaultServer);
  }

  static List<ParsedAccountRow> _rowsToAccounts(
    List<List<String>> rows, {
    required int defaultServer,
  }) {
    final out = <ParsedAccountRow>[];
    final seen = <String>{};
    for (final rawParts in rows) {
      final parts = rawParts.map((e) => e.trim()).toList();
      if (parts.isEmpty) continue;
      final first = parts[0];
      if (first.isEmpty) continue;
      // Skip header rows like "account,server,name" or "tai_khoan|server|ten"
      final lowFirst = first.toLowerCase();
      if (lowFirst == 'account' ||
          lowFirst == 'username' ||
          lowFirst == 'tai_khoan' ||
          lowFirst == 'tài khoản') {
        continue;
      }

      var server = defaultServer;
      var displayName = '';
      var character = '';
      if (parts.length == 2) {
        final sv = _parseServer(parts[1]);
        if (sv != null) {
          server = sv;
        } else {
          displayName = parts[1];
        }
      } else if (parts.length == 3) {
        final sv1 = _parseServer(parts[1]);
        final sv2 = _parseServer(parts[2]);
        if (sv1 != null) {
          server = sv1;
          displayName = parts[2];
          character = parts[2];
        } else if (sv2 != null) {
          // Format: username|ignored_password|server (never store password!)
          server = sv2;
        } else {
          displayName = parts[2];
        }
      } else if (parts.length >= 4) {
        // Supports both: username|server|character|displayName AND username|ignored_password|server|name
        final sv1 = _parseServer(parts[1]);
        final sv2 = _parseServer(parts[2]);
        if (sv2 != null) {
          server = sv2;
          displayName = parts[3];
          character = parts[3];
        } else if (sv1 != null) {
          server = sv1;
          character = parts[2];
          displayName = parts[3].isNotEmpty ? parts[3] : parts[2];
        } else {
          displayName = parts[3];
        }
      }
      if (server <= 0) continue;
      final dedupe = '${first.toLowerCase()}#$server';
      if (!seen.add(dedupe)) continue;
      out.add(ParsedAccountRow(
        username: first,
        server: server,
        character: character,
        displayName: displayName,
      ));
    }
    return out;
  }

  /// Generates a standard `.xlsx` template with columns: `account | server | character | name`.
  /// (Intentionally omits any password column so real game passwords are never uploaded or stored.)
  static Uint8List buildTemplateXlsx() {
    final rows = const [
      ['account', 'server', 'character', 'name'],
      ['sophandoianh', '552', 'Gia Hân', 'Acc test S552'],
      ['clone_demo_01', '563', 'Clone 01', 'Acc phụ 1'],
    ];
    final sheetRows = StringBuffer();
    for (var r = 0; r < rows.length; r++) {
      sheetRows.write('<row r="${r + 1}">');
      for (var c = 0; c < rows[r].length; c++) {
        final col = String.fromCharCode(65 + c);
        final val = _escapeXml(rows[r][c]);
        sheetRows.write('<c r="$col${r + 1}" t="inlineStr"><is><t>$val</t></is></c>');
      }
      sheetRows.write('</row>');
    }

    final files = <String, List<int>>{
      '[Content_Types].xml': utf8.encode(
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
        '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
        '</Types>',
      ),
      '_rels/.rels': utf8.encode(
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
        '</Relationships>',
      ),
      'xl/workbook.xml': utf8.encode(
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<sheets><sheet name="Accounts" sheetId="1" r:id="rId1"/></sheets>'
        '</workbook>',
      ),
      'xl/_rels/workbook.xml.rels': utf8.encode(
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
        '</Relationships>',
      ),
      'xl/worksheets/sheet1.xml': utf8.encode(
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '<sheetData>$sheetRows</sheetData>'
        '</worksheet>',
      ),
    };
    return MiniZip.buildArchive(files);
  }

  static String _escapeXml(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  static String _unescapeXml(String s) => s
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&amp;', '&');
}
