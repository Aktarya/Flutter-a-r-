import 'package:flutter/services.dart';

class NativeBridgeService {
  static const MethodChannel _channel = MethodChannel('com.aktarya.komutpaneli/native');

  void setNotificationTapHandler(void Function(String commandId) onTap) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onNotificationTap') {
        final id = call.arguments as String?;
        if (id != null && id.isNotEmpty) {
          onTap(id);
        }
      }
    });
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

  Future<void> startForegroundService(String title, String text) async {
    try {
      await _channel.invokeMethod('startForegroundService', {
        'title': title,
        'text': text,
      });
    } catch (_) {}
  }

  Future<void> updateForegroundService(String title, String text) async {
    try {
      await _channel.invokeMethod('updateForegroundService', {
        'title': title,
        'text': text,
      });
    } catch (_) {}
  }

  Future<void> stopForegroundService() async {
    try {
      await _channel.invokeMethod('stopForegroundService');
    } catch (_) {}
  }

  Future<void> showResultNotification({
    required String commandId,
    required String title,
    required String body,
  }) async {
    try {
      await _channel.invokeMethod('showResultNotification', {
        'commandId': commandId,
        'title': title,
        'body': body,
      });
    } catch (_) {}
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
