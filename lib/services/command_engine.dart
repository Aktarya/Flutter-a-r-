import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/app_models.dart';
import 'github_protocol_service.dart';
import 'native_bridge_service.dart';
import 'storage_service.dart';

class CommandRuntimeState {
  bool isRunning = false;
  bool cyclicActive = false;
  double progress = 0.0;
  String statusText = '';
  int cycleCount = 0;

  void applyMap(Map<dynamic, dynamic> m) {
    isRunning = m['isRunning'] == true;
    cyclicActive = m['cyclicActive'] == true;
    progress = (m['progress'] as num?)?.toDouble() ?? 0.0;
    statusText = (m['statusText'] as String?) ?? '';
    cycleCount = (m['cycleCount'] as num?)?.toInt() ?? 0;
  }
}

class CommandEngine extends ChangeNotifier {
  final StorageService storage = StorageService();
  final GitHubProtocolService github = GitHubProtocolService();
  final NativeBridgeService nativeBridge = NativeBridgeService();

  List<RepoProfile> profiles = [];
  List<CommandFolder> folders = [];
  List<CommandItem> commands = [];
  final Map<String, CommandRuntimeState> _runtime = {};
  final Map<String, List<CommandOutputEntry>> _outputs = {};
  bool loaded = false;

  CommandEngine() {
    nativeBridge.setTaskEventHandlers(
      onStateChanged: (cmdId, stateMap) {
        final st = runtimeOf(cmdId);
        st.applyMap(stateMap);
        notifyListeners();
      },
      onOutputSaved: (cmdId) async {
        await reloadOutputsFor(cmdId);
      },
    );
  }

  Future<void> init() async {
    profiles = await storage.loadProfiles();
    folders = await storage.loadFolders();
    commands = await storage.loadCommands();
    for (final c in commands) {
      _outputs[c.id] = await storage.loadOutputs(c.id);
      if (c.mode.isScheduled && c.scheduleEnabled) {
        await nativeBridge.syncScheduleAlarm(jsonEncode(c.toJson()));
      }
    }

    final activeMap = await nativeBridge.getActiveStates();
    activeMap.forEach((cmdId, stateMap) {
      runtimeOf(cmdId).applyMap(stateMap);
    });

    loaded = true;
    notifyListeners();
  }

  Future<void> reloadOutputsFor(String commandId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    _outputs[commandId] = await storage.loadOutputs(commandId);
    notifyListeners();
  }

  CommandRuntimeState runtimeOf(String commandId) =>
      _runtime.putIfAbsent(commandId, () => CommandRuntimeState());

  List<CommandOutputEntry> outputsOf(String commandId) =>
      _outputs[commandId] ?? const [];

  RepoProfile? profileById(String id) {
    for (final p in profiles) {
      if (p.id == id) return p;
    }
    return null;
  }

  CommandFolder? folderById(String id) {
    for (final f in folders) {
      if (f.id == id) return f;
    }
    return null;
  }

  CommandItem? commandById(String id) {
    for (final c in commands) {
      if (c.id == id) return c;
    }
    return null;
  }

  Future<void> updateProfiles(List<RepoProfile> updated) async {
    profiles = updated;
    await storage.saveProfiles(updated);
    notifyListeners();
  }

  Future<void> addOrUpdateFolder(CommandFolder folder) async {
    final idx = folders.indexWhere((f) => f.id == folder.id);
    if (idx >= 0) {
      folders[idx] = folder;
    } else {
      folders.add(folder);
    }
    await storage.saveFolders(folders);
    notifyListeners();
  }

  Future<void> deleteFolder(String folderId) async {
    folders.removeWhere((f) => f.id == folderId);
    commands = commands
        .map((c) => c.folderId == folderId ? c.copyWithFolder('') : c)
        .toList();
    await storage.saveFolders(folders);
    await storage.saveCommands(commands);
    notifyListeners();
  }

  Future<void> upsertCommand(CommandItem item) async {
    final idx = commands.indexWhere((e) => e.id == item.id);
    if (idx >= 0) {
      commands[idx] = item;
    } else {
      commands.add(item);
      _outputs.putIfAbsent(item.id, () => []);
    }
    await storage.saveCommands(commands);
    if (item.mode.isScheduled && item.scheduleEnabled) {
      await nativeBridge.requestNotificationPermission();
      await nativeBridge.syncScheduleAlarm(jsonEncode(item.toJson()));
    } else {
      await nativeBridge.cancelScheduleAlarm(item.id);
    }
    notifyListeners();
  }

  Future<void> toggleSchedule(CommandItem cmd, bool enabled) async {
    final updated = cmd.copyWithScheduleEnabled(enabled);
    await upsertCommand(updated);
  }

  Future<void> deleteCommand(String commandId) async {
    await stopCommand(commandId);
    await nativeBridge.cancelScheduleAlarm(commandId);
    commands.removeWhere((e) => e.id == commandId);
    final list = _outputs.remove(commandId) ?? [];
    for (final entry in list) {
      _cleanupFiles(entry);
    }
    _runtime.remove(commandId);
    await storage.deleteOutputsForCommand(commandId);
    await storage.saveCommands(commands);
    notifyListeners();
  }

  Future<void> deleteSingleOutput(String commandId, String entryId) async {
    final list = List<CommandOutputEntry>.from(_outputs[commandId] ?? []);
    final idx = list.indexWhere((e) => e.id == entryId);
    if (idx >= 0) {
      _cleanupFiles(list[idx]);
      list.removeAt(idx);
      _outputs[commandId] = list;
      await storage.saveOutputs(commandId, list);
      notifyListeners();
    }
  }

  Future<void> deleteSelectedOutputs(String commandId, Set<String> entryIds) async {
    final list = List<CommandOutputEntry>.from(_outputs[commandId] ?? []);
    final kept = <CommandOutputEntry>[];
    for (final item in list) {
      if (entryIds.contains(item.id)) {
        _cleanupFiles(item);
      } else {
        kept.add(item);
      }
    }
    _outputs[commandId] = kept;
    await storage.saveOutputs(commandId, kept);
    notifyListeners();
  }

  Future<void> clearAllOutputs(String commandId) async {
    final list = _outputs[commandId] ?? [];
    for (final item in list) {
      _cleanupFiles(item);
    }
    _outputs[commandId] = [];
    await storage.saveOutputs(commandId, []);
    notifyListeners();
  }

  void _cleanupFiles(CommandOutputEntry entry) {
    for (final att in entry.attachments) {
      try {
        final f = File(att.localPath);
        if (f.existsSync()) f.deleteSync();
      } catch (_) {}
    }
  }

  Future<void> startCommand(
    CommandItem cmd, {
    String inputText = '',
    List<PickedInputFile> inputFiles = const [],
  }) async {
    final profile = profileById(cmd.profileId);
    if (profile == null) return;

    await nativeBridge.requestNotificationPermission();

    final st = runtimeOf(cmd.id);
    if (st.isRunning) return;

    st.isRunning = true;
    st.cyclicActive = cmd.mode.isCyclic;
    st.progress = 0.05;
    st.statusText = inputFiles.isNotEmpty
        ? 'Dosyalar hazirlaniyor...'
        : 'Arka plan servisi baslatiliyor...';
    notifyListeners();

    final effectiveInput =
        cmd.mode.isScheduled && inputText.isEmpty ? cmd.scheduleDefaultInput : inputText;

    await nativeBridge.startNativeTask(
      commandJson: jsonEncode(cmd.toJson()),
      profileJson: jsonEncode(profile.toJson()),
      inputText: effectiveInput,
      inputFilesJson: jsonEncode(inputFiles.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> continueInteractiveStep({
    required CommandItem cmd,
    required CommandOutputEntry entry,
    required String buttonLabel,
    required String buttonValue,
    String inputText = '',
    List<PickedInputFile> inputFiles = const [],
  }) async {
    final profile = profileById(cmd.profileId);
    final ns = entry.nextStep;
    if (profile == null || ns == null) return;

    final list = List<CommandOutputEntry>.from(_outputs[cmd.id] ?? []);
    final idx = list.indexWhere((e) => e.id == entry.id);
    if (idx >= 0) {
      list[idx] = list[idx].copyWithNextStep(ns.copyWithResolved(buttonLabel));
      _outputs[cmd.id] = list;
      await storage.saveOutputs(cmd.id, list);
    }

    final st = runtimeOf(cmd.id);
    st.isRunning = true;
    st.cyclicActive = false;
    st.progress = 0.05;
    st.statusText = 'Seciminiz gonderiliyor: $buttonLabel...';
    notifyListeners();

    await nativeBridge.startNativeTask(
      commandJson: jsonEncode(cmd.toJson()),
      profileJson: jsonEncode(profile.toJson()),
      inputText: inputText,
      inputFilesJson: jsonEncode(inputFiles.map((e) => e.toJson()).toList()),
      sessionId: ns.sessionId,
      actionValue: buttonValue,
    );
  }

  Future<void> stopCommand(String commandId) async {
    final st = runtimeOf(commandId);
    st.statusText = 'Durduruluyor...';
    notifyListeners();
    await nativeBridge.stopNativeTask(commandId);
  }
}
