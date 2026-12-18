import 'dart:async';

import 'package:elliott_vision/src/device_alerts.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('de.elliottvision/chart_alerts');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late DeviceAlerts alerts;

  setUp(() => alerts = DeviceAlerts());
  tearDown(() {
    alerts.dispose();
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('Kaltstart und weitere Benachrichtigungen öffnen den passenden Hinweis',
      () async {
    final opened = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'takeLaunchAlert');
      return 'first';
    });
    await alerts.initialize(opened.add);
    for (final argument in ['second', '', null, 123]) {
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall('onTap', argument)),
        null,
      );
    }
    expect(opened, ['first', 'second']);
  });

  test('Verspätete Startmeldung öffnet nach dispose keinen Chart', () async {
    final pending = Completer<String>();
    final opened = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) => pending.future);
    final starting = alerts.initialize(opened.add);
    alerts.dispose();
    pending.complete('late');
    await starting;
    expect(opened, isEmpty);
  });

  test('Nur explizite Anfrage öffnet die Berechtigungsabfrage', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return call.method == 'takeLaunchAlert' ? null : true;
    });
    await alerts.initialize((_) {});
    expect(calls.map((call) => call.method), ['takeLaunchAlert']);
    expect(await alerts.requestPermission(), isTrue);
    expect(await alerts.show(alertId: '23', title: 'X', body: 'Y'), isTrue);
    expect(calls.map((call) => call.method),
        ['takeLaunchAlert', 'requestPermission', 'show']);
    expect(calls.last.arguments, {'alertId': '23', 'title': 'X', 'body': 'Y'});
  });

  test('Fehlende Plattform und gesperrte Benachrichtigungen werden abgefangen',
      () async {
    await alerts.initialize((_) => fail('Unerwartetes Öffnen'));
    expect(await alerts.requestPermission(), isFalse);
    messenger.setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'disabled');
    });
    expect(await alerts.show(alertId: '1', title: 'X', body: 'Y'), isFalse);
  });
}
