import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/app_models.dart';

class StorageService {
  static const _profilesKey = 'cd_repo_profiles_v1';
  static const _commandsKey = 'cd_commands_v1';
  static const _foldersKey = 'cd_folders_v1';
  static const _outputsPrefix = 'cd_outputs_v2_';

  Future<List<RepoProfile>> loadProfiles() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_profilesKey);
    if (raw == null || raw.isEmpty) return [];
    final list = jsonDecode(raw) as List<dynamic>;
    return list.map((e) => RepoProfile.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<void> saveProfiles(List<RepoProfile> profiles) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_profilesKey, jsonEncode(profiles.map((e) => e.toJson()).toList()));
  }

  Future<List<CommandFolder>> loadFolders() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_foldersKey);
    if (raw == null || raw.isEmpty) return [];
    final list = jsonDecode(raw) as List<dynamic>;
    return list.map((e) => CommandFolder.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<void> saveFolders(List<CommandFolder> folders) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_foldersKey, jsonEncode(folders.map((e) => e.toJson()).toList()));
  }

  Future<List<CommandItem>> loadCommands() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_commandsKey);
    if (raw == null || raw.isEmpty) return [];
    final list = jsonDecode(raw) as List<dynamic>;
    return list.map((e) => CommandItem.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<void> saveCommands(List<CommandItem> commands) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_commandsKey, jsonEncode(commands.map((e) => e.toJson()).toList()));
  }

  Future<List<CommandOutputEntry>> loadOutputs(String commandId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$_outputsPrefix$commandId');
    if (raw == null || raw.isEmpty) return [];
    final list = jsonDecode(raw) as List<dynamic>;
    return list.map((e) => CommandOutputEntry.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<void> saveOutputs(String commandId, List<CommandOutputEntry> outputs) async {
    final prefs = await SharedPreferences.getInstance();
    final trimmed = outputs.take(30).toList();
    await prefs.setString(
      '$_outputsPrefix$commandId',
      jsonEncode(trimmed.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> deleteOutputsForCommand(String commandId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('$_outputsPrefix$commandId');
  }
}
