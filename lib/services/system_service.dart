import 'package:flutter/services.dart';

class SystemService {
  static const MethodChannel _channel = MethodChannel('com.mphatic.mflix/system');

  static Future<bool> openInExternalPlayer({
    required String url,
    required String title,
    bool isLocal = false,
  }) async {
    try {
      final res = await _channel.invokeMethod<bool>('openInExternalPlayer', {
        'url': url,
        'title': title,
        'is_local': isLocal,
      });
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> setKeepScreenOn(bool keepOn) async {
    try {
      await _channel.invokeMethod('setKeepScreenOn', {'keepOn': keepOn});
    } catch (_) {}
  }

  static Future<void> setScreenBrightness(double brightness) async {
    try {
      await _channel.invokeMethod('setScreenBrightness', {'brightness': brightness});
    } catch (_) {}
  }

  static Future<double> getScreenBrightness() async {
    try {
      final b = await _channel.invokeMethod<double>('getScreenBrightness');
      return b ?? 0.5;
    } catch (_) {
      return 0.5;
    }
  }

  static Future<List<String>> getLocalIps() async {
    try {
      final list = await _channel.invokeListMethod<String>('getLocalIps');
      return list ?? [];
    } catch (_) {
      return [];
    }
  }
}

