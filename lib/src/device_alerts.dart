import 'package:flutter/services.dart';

/// Android delivers a saved notification ID on cold start and later taps
/// through the same channel. The app resolves the ID against its own history.
class DeviceAlerts {
  static const _channel = MethodChannel('de.elliottvision/chart_alerts');
  void Function(String)? _onTap;

  Future<void> initialize(void Function(String alertId) onTap) async {
    _onTap = onTap;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onTap') {
        _open(call.arguments);
      }
    });
    final pending = await _invoke<String>('takeLaunchAlert');
    _open(pending);
  }

  void _open(Object? id) {
    if (id is String && id.isNotEmpty) {
      _onTap?.call(id);
    }
  }

  Future<bool> requestPermission() async =>
      await _invoke<bool>('requestPermission') ?? false;

  Future<bool> show({
    required String alertId,
    required String title,
    required String body,
  }) async =>
      await _invoke<bool>('show', {
        'alertId': alertId,
        'title': title,
        'body': body,
      }) ??
      false;

  Future<T?> _invoke<T>(String method, [Map<String, String>? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      // The in-app history stays available if Android rejects delivery.
      return null;
    }
  }

  void dispose() {
    _onTap = null;
    _channel.setMethodCallHandler(null);
  }
}
