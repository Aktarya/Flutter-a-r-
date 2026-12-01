import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/app_models.dart';

class StorageService {
  static const _profilesKey = 'cd_repo_profiles_v1';
  static const _commandsKey = 'cd_commands_v1';

  Future<List<RepoProfile>> loadProfiles() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_profilesKey);
    if (raw == null || raw.isEmpty) return [];
    final list = jsonDecode(raw) as List<dynamic>;
    return list
        .map((e) => RepoProfile.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> saveProfiles(List<RepoProfile> profiles) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = jsonEncode(profiles.map((e) => e.toJson()).toList());
    await prefs.setString(_profilesKey, raw);
  }

  Future<List<CommandItem>> loadCommands() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_commandsKey);
    if (raw == null || raw.isEmpty) return [];
    final list = jsonDecode(raw) as List<dynamic>;
    return list
        .map((e) => CommandItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> saveCommands(List<CommandItem> commands) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = jsonEncode(commands.map((e) => e.toJson()).toList());
    await prefs.setString(_commandsKey, raw);
  }
}
