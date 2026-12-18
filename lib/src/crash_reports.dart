import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Native Android crashes are handled by the SDK. Dart exceptions are
/// diagnostic events; never forward exception messages, URLs or inputs.
class CrashReports {
  static const _channel = MethodChannel('de.elliottvision/crash_reports');
  static final _frame = RegExp(
    r'^#\d+\s+([a-zA-Z0-9_.$<>]+).*?\(package:elliott_vision/([\w/]+\.dart):(\d+):\d+\)',
    multiLine: true,
  );

  static Future<void> record(
      Object error, StackTrace? stack, String source) async {
    try {
      final frames = _frame.allMatches(stack?.toString() ?? '').take(32);
      await _channel.invokeMethod<void>('report', {
        'source': source,
        'type': error.runtimeType.toString(),
        'frames': [
          for (final m in frames)
            {'function': m[1], 'file': m[2], 'line': int.parse(m[3]!)},
        ],
      });
    } on Object {
      // A build without Firebase must retain Flutter's normal error handling.
    }
  }

  static void install() {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    final previousFlutter = FlutterError.onError;
    FlutterError.onError = (details) {
      unawaited(record(details.exception, details.stack, 'Flutter'));
      previousFlutter?.call(details);
    };
    final previousAsync = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (error, stack) {
      unawaited(record(error, stack, 'Dart'));
      return previousAsync?.call(error, stack) ?? false;
    };
    if (kDebugMode && const bool.fromEnvironment('EV_CRASH_TEST')) {
      unawaited(record(StateError('Diagnostic'), StackTrace.current, 'Test'));
    }
  }
}
