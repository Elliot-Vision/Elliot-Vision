import 'package:elliott_vision/src/crash_reports.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('de.elliottvision/crash_reports');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('Keine Freitexte, Depotangaben oder fremden Pfade im Fehlerbericht',
      () async {
    MethodCall? sent;
    messenger.setMockMethodCallHandler(channel, (call) async {
      sent = call;
      return null;
    });
    await CrashReports.record(
      StateError('Depotwert 9999 EUR'),
      StackTrace.fromString(
          '#0      AppState.refreshPortfolio (package:elliott_vision/src/app_state.dart:302:12)\n'
          '#1      Other (file:///private/abc.dart:1:2)'),
      'Flutter',
    );
    expect(sent?.method, 'report');
    expect(sent?.arguments, {
      'source': 'Flutter',
      'type': 'StateError',
      'frames': [
        {
          'function': 'AppState.refreshPortfolio',
          'file': 'src/app_state.dart',
          'line': 302
        }
      ],
    });
  });
  test('Fehlende oder gestörte Plattform blockiert die App nicht', () async {
    await CrashReports.record(Exception(), null, 'Dart');
    messenger.setMockMethodCallHandler(
        channel, (call) async => throw PlatformException(code: 'failed'));
    await CrashReports.record(Exception(), null, 'Dart');
  });
}
