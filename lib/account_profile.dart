import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class AccountProfile {
  final String username;
  final int server;
  final String character;
  final bool selected;
  final String group;
  final bool pinned;
  final String note;

  const AccountProfile({
    required this.username,
    required this.server,
    this.character = '',
    this.selected = true,
    this.group = '',
    this.pinned = false,
    this.note = '',
  });

  String get serverCode => 'VNM-S$server';

  AccountProfile copyWith({
    String? username,
    int? server,
    String? character,
    bool? selected,
    String? group,
    bool? pinned,
    String? note,
  }) {
    return AccountProfile(
      username: username ?? this.username,
      server: server ?? this.server,
      character: character ?? this.character,
      selected: selected ?? this.selected,
      group: group ?? this.group,
      pinned: pinned ?? this.pinned,
      note: note ?? this.note,
    );
  }

  Map<String, dynamic> toJson() => {
    'username': username,
    'server': server,
    'character': character,
    'selected': selected,
    if (group.isNotEmpty) 'group': group,
    if (pinned) 'pinned': pinned,
    if (note.isNotEmpty) 'note': note,
  };

  factory AccountProfile.fromJson(Map<String, dynamic> json) {
    return AccountProfile(
      username: json['username'] as String,
      server: json['server'] as int,
      character: json['character'] as String? ?? '',
      selected: json['selected'] as bool? ?? true,
      group: (json['group'] as String? ?? '').trim(),
      pinned: json['pinned'] as bool? ?? false,
      note: (json['note'] as String? ?? '').trim(),
    );
  }
}

class ProfileStorage {
  static const key = 'account_profiles';
  static const groupsKey = 'account_groups_v1';

  static Future<List<AccountProfile>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);

    if (raw == null) return [];

    final data = jsonDecode(raw) as List;

    return data
        .map(
          (item) => AccountProfile.fromJson(
            Map<String, dynamic>.from(item as Map),
          ),
        )
        .toList();
  }

  static Future<void> save(List<AccountProfile> profiles) async {
    final prefs = await SharedPreferences.getInstance();

    await prefs.setString(
      key,
      jsonEncode(profiles.map((p) => p.toJson()).toList()),
    );
  }

  static Future<List<String>> loadGroups() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(groupsKey);
    if (raw == null) return [];
    return raw.map((e) => e.trim()).where((e) => e.isNotEmpty).toSet().toList();
  }

  static Future<void> saveGroups(List<String> groups) async {
    final prefs = await SharedPreferences.getInstance();
    final clean =
        groups.map((e) => e.trim()).where((e) => e.isNotEmpty).toSet().toList();
    await prefs.setStringList(groupsKey, clean);
  }

  /// Parses multi-line account lists in either:
  /// - `username|server|character`
  /// - `username|password|server|character` (password is intentionally ignored)
  /// - `username` (uses [defaultServer])
  static List<AccountProfile> parseBulkProfiles(
    String raw, {
    required int defaultServer,
    String group = '',
  }) {
    final results = <AccountProfile>[];
    final seen = <String>{};
    for (final rawLine in raw.split(RegExp(r'[\r\n]+'))) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      final parts = line.split(RegExp(r'[|,\t;]')).map((s) => s.trim()).toList();
      final username = parts.isNotEmpty ? parts[0] : '';
      if (username.isEmpty) continue;

      int? parseServer(String token) {
        final match = RegExp(r'(?:vnm-?)?s?(\d+)$', caseSensitive: false)
            .firstMatch(token.trim());
        if (match == null) return null;
        final n = int.tryParse(match.group(1)!);
        return (n != null && n > 0) ? n : null;
      }

      var server = defaultServer;
      var character = '';
      if (parts.length == 2) {
        final sv = parseServer(parts[1]);
        if (sv != null) {
          server = sv;
        } else {
          character = parts[1];
        }
      } else if (parts.length == 3) {
        final sv1 = parseServer(parts[1]);
        final sv2 = parseServer(parts[2]);
        if (sv1 != null) {
          server = sv1;
          character = parts[2];
        } else if (sv2 != null) {
          // Format: username|password|server
          server = sv2;
        } else {
          character = parts[2];
        }
      } else if (parts.length >= 4) {
        // Format: username|password|server|character
        final sv2 = parseServer(parts[2]);
        final sv1 = parseServer(parts[1]);
        if (sv2 != null) {
          server = sv2;
          character = parts[3];
        } else if (sv1 != null) {
          server = sv1;
          character = parts[2];
        } else {
          character = parts[3];
        }
      }

      if (server <= 0) continue;
      final dedupeKey = '${username.toLowerCase()}#$server';
      if (!seen.add(dedupeKey)) continue;
      results.add(
        AccountProfile(
          username: username,
          server: server,
          character: character,
          selected: true,
          group: group.trim(),
        ),
      );
    }
    return results;
  }
}
