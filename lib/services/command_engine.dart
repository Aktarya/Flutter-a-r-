import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import '../models/app_models.dart';
import 'github_protocol_service.dart';
import 'native_bridge_service.dart';
import 'storage_service.dart';

class CommandRuntimeState {
  bool isRunning = false;
  bool cyclicActive = false;
  bool stopRequested = false;
  int? activeRunId;
  double progress = 0.0;
  String statusText = '';
  int cycleCount = 0;
}

class CommandEngine extends ChangeNotifier {
  final StorageService storage = StorageService();
  final GitHubProtocolService github = GitHubProtocolService();
  final NativeBridgeService nativeBridge = NativeBridgeService();

  List<RepoProfile> profiles = [];
  List<CommandItem> commands = [];
  final Map<String, CommandRuntimeState> _runtime = {};
  final Map<String, List<CommandOutputEntry>> _outputs = {};
  bool loaded = false;

  Future<void> init() async {
    profiles = await storage.loadProfiles();
    commands = await storage.loadCommands();
    for (final c in commands) {
      _outputs[c.id] = await storage.loadOutputs(c.id);
    }
    loaded = true;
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

  Future<void> upsertCommand(CommandItem item) async {
    final idx = commands.indexWhere((e) => e.id == item.id);
    if (idx >= 0) {
      commands[idx] = item;
    } else {
      commands.add(item);
      _outputs.putIfAbsent(item.id, () => []);
    }
    await storage.saveCommands(commands);
    notifyListeners();
  }

  Future<void> deleteCommand(String commandId) async {
    await stopCommand(commandId);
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

  int get activeRunningCount =>
      _runtime.values.where((r) => r.isRunning).length;

  Future<void> _syncForegroundService(String detailText) async {
    final count = activeRunningCount;
    if (count > 0) {
      final title = count == 1
          ? 'Komut Paneli • 1 aktif gorev'
          : 'Komut Paneli • $count aktif gorev';
      await nativeBridge.updateForegroundService(title, detailText);
    } else {
      await nativeBridge.stopForegroundService();
    }
  }

  Future<void> startCommand(CommandItem cmd, {String inputText = ''}) async {
    final profile = profileById(cmd.profileId);
    if (profile == null) return;

    await nativeBridge.requestNotificationPermission();

    final st = runtimeOf(cmd.id);
    if (st.isRunning) return;

    final wasIdle = activeRunningCount == 0;
    st.stopRequested = false;
    st.isRunning = true;
    st.cyclicActive = cmd.mode.isCyclic;
    st.cycleCount = 0;
    st.progress = 0.05;
    st.statusText = 'GitHub deposuna emir gonderiliyor...';
    notifyListeners();

    if (wasIdle) {
      await nativeBridge.startForegroundService(
        'Komut Paneli Calisiyor',
        '${cmd.title} baslatiliyor...',
      );
    } else {
      await _syncForegroundService('${cmd.title} baslatiliyor...');
    }

    if (cmd.mode.isCyclic) {
      await _runCyclicLoop(cmd, profile, inputText);
    } else {
      await _runSingleCycle(cmd, profile, inputText, 1);
      st.isRunning = false;
      st.activeRunId = null;
      notifyListeners();
      await _syncForegroundService('${cmd.title} tamamlandi');
    }
  }

  Future<void> _runCyclicLoop(
      CommandItem cmd, RepoProfile profile, String inputText) async {
    final st = runtimeOf(cmd.id);
    while (!st.stopRequested) {
      st.cycleCount++;
      await _runSingleCycle(cmd, profile, inputText, st.cycleCount);
      if (st.stopRequested) break;

      final waitSec = cmd.cycleIntervalSeconds.clamp(5, 3600);
      for (int rem = waitSec; rem > 0; rem--) {
        if (st.stopRequested) break;
        st.progress = 0.0;
        st.statusText = 'Tur #${st.cycleCount} bitti • Sonraki tur: ${rem}s';
        notifyListeners();
        if (rem == waitSec || rem % 10 == 0) {
          await _syncForegroundService('${cmd.title} • Tur #${st.cycleCount} (${rem}s)');
        }
        await Future.delayed(const Duration(seconds: 1));
      }
    }

    st.isRunning = false;
    st.cyclicActive = false;
    st.activeRunId = null;
    st.statusText = 'Dongu durduruldu.';
    notifyListeners();
    await _syncForegroundService('${cmd.title} durduruldu');
  }

  Future<void> _runSingleCycle(
    CommandItem cmd,
    RepoProfile profile,
    String inputText,
    int cycleNum,
  ) async {
    final st = runtimeOf(cmd.id);
    try {
      final startedAt = DateTime.now().toUtc();
      final tag = '${cmd.id}_${startedAt.millisecondsSinceEpoch}';

      st.progress = 0.08;
      st.statusText = cmd.mode.isCyclic
          ? 'Tur #$cycleNum: Emir iletiliyor...'
          : 'Emir iletiliyor...';
      notifyListeners();

      await github.dispatchWorkflow(
        profile: profile,
        workflowFile: cmd.workflowFile,
        userInput: inputText,
        mode: cmd.mode.protocolMode,
        runTag: tag,
      );

      int? runId;
      for (int i = 0; i < 15 && !st.stopRequested; i++) {
        await Future.delayed(const Duration(seconds: 2));
        runId = await github.findRecentRunId(
          profile: profile,
          workflowFile: cmd.workflowFile,
          triggeredAfterUtc: startedAt,
        );
        if (runId != null) break;
      }

      if (st.stopRequested) return;
      if (runId == null) {
        throw Exception('GitHub Actions calistirmasi baslatilamadi (zaman asimi).');
      }

      st.activeRunId = runId;

      RunProgressSnapshot? snap;
      for (int i = 0; i < 120 && !st.stopRequested; i++) {
        snap = await github.getRunProgress(profile: profile, runId: runId);
        st.progress = snap.progress;
        st.statusText = cmd.mode.isCyclic
            ? 'Tur #$cycleNum • ${snap.currentStep}'
            : snap.currentStep;
        notifyListeners();
        await _syncForegroundService('${cmd.title} (%${(snap.progress * 100).round()})');
        if (snap.status == 'completed') break;
        await Future.delayed(const Duration(seconds: 3));
      }

      if (st.stopRequested) return;

      st.progress = 0.96;
      st.statusText = 'Cikti ve dosyalar indiriliyor...';
      notifyListeners();

      final entry = await github.fetchResultArtifact(
        profile: profile,
        runId: runId,
        cycleNumber: cycleNum,
        conclusion: snap?.conclusion,
      );

      final list = List<CommandOutputEntry>.from(_outputs[cmd.id] ?? []);
      list.insert(0, entry);
      if (list.length > 30) {
        _cleanupFiles(list.removeLast());
      }
      _outputs[cmd.id] = list;
      await storage.saveOutputs(cmd.id, list);

      st.progress = 1.0;
      st.statusText = 'Tamamlandi (${entry.timestamp})';
      notifyListeners();

      bool shouldNotify = false;
      if (!cmd.mode.isCyclic) {
        shouldNotify = true;
      } else {
        if (cmd.cyclicNotificationPolicy == CyclicNotificationPolicy.everyCycle) {
          shouldNotify = true;
        } else {
          shouldNotify = entry.notifyFlag;
        }
      }

      if (shouldNotify) {
        final notifBody = entry.notifyMessage.isNotEmpty
            ? entry.notifyMessage
            : (entry.summary.isNotEmpty ? entry.summary : entry.title);
        await nativeBridge.showResultNotification(
          commandId: cmd.id,
          title: cmd.mode.isCyclic
              ? '${cmd.title} (Tur #$cycleNum)'
              : '${cmd.title} • Tamamlandi',
          body: notifBody,
        );
      }
    } catch (e) {
      final errEntry = CommandOutputEntry(
        id: 'err_${DateTime.now().millisecondsSinceEpoch}',
        timestamp: _nowShort(),
        status: 'error',
        title: 'Calistirma Hatasi',
        summary: e.toString().replaceFirst('Exception: ', ''),
        cycleNumber: cycleNum,
        notifyFlag: true,
      );
      final list = List<CommandOutputEntry>.from(_outputs[cmd.id] ?? []);
      list.insert(0, errEntry);
      _outputs[cmd.id] = list;
      await storage.saveOutputs(cmd.id, list);
      st.statusText = 'Hata olustu';
      notifyListeners();

      await nativeBridge.showResultNotification(
        commandId: cmd.id,
        title: '${cmd.title} • Hata',
        body: errEntry.summary,
      );
    } finally {
      st.activeRunId = null;
    }
  }

  Future<void> stopCommand(String commandId) async {
    final cmd = commandById(commandId);
    final st = runtimeOf(commandId);
    st.stopRequested = true;
    st.statusText = 'Durduruluyor ve aktif is iptal ediliyor...';
    notifyListeners();

    final profile = cmd != null ? profileById(cmd.profileId) : null;
    final runId = st.activeRunId;
    if (profile != null && runId != null) {
      try {
        await github.cancelRun(profile: profile, runId: runId);
      } catch (_) {}
    }

    st.isRunning = false;
    st.cyclicActive = false;
    st.activeRunId = null;
    st.statusText = 'Durduruldu.';
    notifyListeners();
    await _syncForegroundService('Islem durduruldu');
  }

  String _nowShort() {
    final dt = DateTime.now();
    String t(int n) => n.toString().padLeft(2, '0');
    return '${t(dt.hour)}:${t(dt.minute)}:${t(dt.second)}';
  }
}
