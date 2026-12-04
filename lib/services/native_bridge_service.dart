import 'package:flutter/services.dart';
import '../models/app_models.dart';

class NativeBridgeService {
  static const MethodChannel _channel = MethodChannel('com.aktarya.komutpaneli/native');

  bool _handlerRegistered = false;
  void Function(String commandId)? _onNotificationTap;
  void Function(String commandId, Map<dynamic, dynamic> state)? _onStateChanged;
  void Function(String commandId)? _onOutputSaved;

  void _ensureHandler() {
    if (_handlerRegistered) return;
    _handlerRegistered = true;
    try {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'onNotificationTap') {
          final id = call.arguments as String?;
          if (id != null && id.isNotEmpty) {
            _onNotificationTap?.call(id);
          }
        } else if (call.method == 'onTaskStateChanged') {
          final args = call.arguments as Map<dynamic, dynamic>?;
          final id = args?['commandId'] as String?;
          final st = args?['state'] as Map<dynamic, dynamic>?;
          if (id != null && st != null) {
            _onStateChanged?.call(id, st);
          }
        } else if (call.method == 'onTaskOutputSaved') {
          final id = call.arguments as String?;
          if (id != null && id.isNotEmpty) {
            _onOutputSaved?.call(id);
          }
        }
      });
    } catch (_) {}
  }

  void setNotificationTapHandler(void Function(String commandId) onTap) {
    _onNotificationTap = onTap;
    _ensureHandler();
  }

  void setTaskEventHandlers({
    required void Function(String commandId, Map<dynamic, dynamic> state) onStateChanged,
    required void Function(String commandId) onOutputSaved,
  }) {
    _onStateChanged = onStateChanged;
    _onOutputSaved = onOutputSaved;
    _ensureHandler();
  }

  Future<String?> getInitialCommandId() async {
    try {
      return await _channel.invokeMethod<String>('getInitialCommandId');
    } catch (_) {
      return null;
    }
  }

  Future<void> requestNotificationPermission() async {
    try {
      await _channel.invokeMethod('requestNotificationPermission');
    } catch (_) {}
  }

  Future<void> syncScheduleAlarm(String commandJson) async {
    try {
      await _channel.invokeMethod('syncScheduleAlarm', {'commandJson': commandJson});
    } catch (_) {}
  }

  Future<void> cancelScheduleAlarm(String commandId) async {
    try {
      await _channel.invokeMethod('cancelScheduleAlarm', {'commandId': commandId});
    } catch (_) {}
  }

  Future<List<PickedInputFile>> pickFiles() async {
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>('pickFiles');
      if (raw == null) return [];
      return raw.map((item) {
        final m = item as Map<dynamic, dynamic>;
        return PickedInputFile(
          fileName: m['fileName'] as String? ?? 'dosya',
          localPath: m['localPath'] as String? ?? '',
          sizeBytes: (m['sizeBytes'] as num?)?.toInt() ?? 0,
        );
      }).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> startNativeTask({
    required String commandJson,
    required String profileJson,
    required String inputText,
    String inputFilesJson = '[]',
    String sessionId = '',
    String actionValue = '',
  }) async {
    await _channel.invokeMethod('startNativeTask', {
      'commandJson': commandJson,
      'profileJson': profileJson,
      'inputText': inputText,
      'inputFilesJson': inputFilesJson,
      'sessionId': sessionId,
      'actionValue': actionValue,
    });
  }

  Future<void> stopNativeTask(String commandId) async {
    try {
      await _channel.invokeMethod('stopNativeTask', {'commandId': commandId});
    } catch (_) {}
  }

  Future<Map<String, Map<dynamic, dynamic>>> getActiveStates() async {
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>('getActiveStates');
      if (raw == null) return {};
      final res = <String, Map<dynamic, dynamic>>{};
      raw.forEach((k, v) {
        if (k is String && v is Map<dynamic, dynamic>) {
          res[k] = v;
        }
      });
      return res;
    } catch (_) {
      return {};
    }
  }

  Future<String> saveToDownloads({
    required String sourcePath,
    required String fileName,
    bool openAfter = false,
  }) async {
    final res = await _channel.invokeMethod<String>('saveToDownloads', {
      'sourcePath': sourcePath,
      'fileName': fileName,
      'openAfter': openAfter,
    });
    return res ?? 'Indirilenler/KomutPaneli/$fileName';
  }

  Future<void> openUrl(String url) async {
    await _channel.invokeMethod('openUrl', {'url': url});
  }
}
