import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class AccountProfile {
  final String username;
  final int server;
  final String character;
  final bool selected;

  const AccountProfile({
    required this.username,
    required this.server,
    this.character = '',
    this.selected = true,
  });

  String get serverCode => 'VNM-S$server';

  Map<String, dynamic> toJson() => {
    'username': username,
    'server': server,
    'character': character,
    'selected': selected,
  };

  factory AccountProfile.fromJson(Map<String, dynamic> json) {
    return AccountProfile(
      username: json['username'] as String,
      server: json['server'] as int,
      character: json['character'] as String? ?? '',
      selected: json['selected'] as bool? ?? true,
    );
  }
}

class ProfileStorage {
  static const key = 'account_profiles';

  static Future<List<AccountProfile>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);

    if (raw == null) return [];

    final data = jsonDecode(raw) as List;

    return data.map((item) =>
      AccountProfile.fromJson(
        Map<String, dynamic>.from(item as Map),
      ),
    ).toList();
  }

  static Future<void> save(List<AccountProfile> profiles) async {
    final prefs = await SharedPreferences.getInstance();

    await prefs.setString(
      key,
      jsonEncode(profiles.map((p) => p.toJson()).toList()),
    );
  }
}
