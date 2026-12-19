import 'dart:convert';
import 'dart:io';

import 'package:elliott_vision/src/analysis_engine.dart';
import 'package:elliott_vision/src/app_state.dart';
import 'package:elliott_vision/src/background_checks.dart';
import 'package:elliott_vision/src/chart_alerts.dart';
import 'package:elliott_vision/src/demo_data.dart';
import 'package:elliott_vision/src/local_store.dart';
import 'package:elliott_vision/src/models.dart';
import 'package:elliott_vision/src/news_models.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _company = AlertSettings(
  types: {AlertType.company},
  deviceNotifications: true,
  background: true,
);

NewsItem _news(DateTime at,
        {bool uncertain = false, NewsLevel level = NewsLevel.review}) =>
    NewsItem(
      NewsCandidate(
        title: 'Apple veröffentlicht Ergebnis',
        publisher: 'Testquelle',
        url: Uri.https('example.org', '/ergebnis'),
        publishedAt: at,
        tickerMatched: true,
        verifiedPublisher: true,
      ),
      level: level,
      reason: 'Geschäftszahlen prüfen.',
      topic: 'Geschäftszahlen',
      uncertain: uncertain,
    );

ChartAlertBook _restore(ChartAlertBook book) => ChartAlertBook.fromJson(
    jsonDecode(jsonEncode(book.toJson())) as Map<String, Object?>);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final stock = DemoMarketDataRepository().byId('aapl');
  const control = MethodChannel('de.elliottvision/background');
  const worker = MethodChannel('de.elliottvision/check');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(control, null);
    messenger.setMockMethodCallHandler(worker, null);
  });

  test('Alte Gerätefreigabe aktiviert weder Hintergrund noch Ruhezeit', () {
    final old = AlertSettings.fromJson({
      'deviceNotifications': true,
      'types': ['scenario', 'unknown'],
    });
    expect(old.types, {AlertType.scenario});
    expect(old.runsInBackground, isFalse);
    expect(old.mutedAt(DateTime(2026, 12, 12, 23)), isFalse);
    final book = ChartAlertBook()..configure(stock.id, old);
    expect(book.backgroundEnabled, isFalse);
    book.configure(stock.id,
        const AlertSettings(types: {AlertType.company}, background: true));
    expect(book.settingsFor(stock.id).background, isFalse);
    expect(book.backgroundEnabled, isFalse);
    book.configure(stock.id, _company);
    expect(_restore(book).backgroundEnabled, isTrue);
    book.configure(stock.id,
        const AlertSettings(deviceNotifications: true, background: true));
    expect(book.backgroundEnabled, isFalse);
  });

  test('Ruhezeit beginnt und endet zur gewählten Ortszeit', () {
    DateTime at(int hour, [int minute = 0]) =>
        DateTime(2026, 12, 11, hour, minute).toUtc();
    const night = AlertSettings(quiet: true);
    expect(night.mutedAt(at(21, 59)), isFalse);
    expect(night.mutedAt(at(22)), isTrue);
    expect(night.mutedAt(at(0)), isTrue);
    expect(night.mutedAt(at(6, 59)), isTrue);
    expect(night.mutedAt(at(7)), isFalse);
    const day = AlertSettings(quiet: true, quietFrom: 11, quietUntil: 14);
    final restored = AlertSettings.fromJson(day.toJson());
    expect(restored.mutedAt(at(10, 59)), isFalse);
    expect(restored.mutedAt(at(11)), isTrue);
    expect(restored.mutedAt(at(13, 59)), isTrue);
    expect(restored.mutedAt(at(14)), isFalse);
    const equal = AlertSettings(quiet: true, quietFrom: 12, quietUntil: 12);
    expect(equal.mutedAt(at(12)), isFalse);
  });

  test(
      'Unternehmenshinweise erfordern Aktie, Aktivierung und neue gesicherte Meldung',
      () {
    final old = DateTime.now().toUtc().subtract(const Duration(minutes: 1));
    final book = ChartAlertBook()..configure(stock.id, _company);
    final now = DateTime.now().toUtc().add(const Duration(minutes: 10));
    final latest = _news(now);
    final etf = Instrument.fromJson({...stock.toJson(), 'assetType': 'etf'});
    expect(book.observeNews(etf, [latest], now), isEmpty);
    expect(
        book.observeNews(
            stock,
            [
              _news(old),
              _news(now.add(const Duration(seconds: 1))),
              _news(now, level: NewsLevel.watch),
              _news(now, uncertain: true),
            ],
            now),
        isEmpty);
    final event = book
        .observeNews(stock,
            [_news(now.subtract(const Duration(minutes: 1))), latest], now)
        .single;
    expect(event.type, AlertType.company);
    expect(event.quoteTime, now);
    expect(event.message, contains('Testquelle'));
    expect(alertQuoteLine(event), startsWith('Veröffentlicht'));
    expect(alertQuoteLine(event), isNot(contains('Kurs vom')));
    final later = now.add(const Duration(hours: 1));
    book.configure(stock.id, const AlertSettings());
    expect(book.observeNews(stock, [_news(later)], later), isEmpty);
    expect(book.history, hasLength(1));
  });

  test(
      'Sperrfrist verwirft neue Meldung nicht und Neustart spielt Altes nicht erneut ab',
      () {
    final book = ChartAlertBook()..configure(stock.id, _company);
    final first = DateTime.now().toUtc().add(const Duration(minutes: 1));
    final second = first.add(const Duration(minutes: 5));
    final boundary = first.add(const Duration(minutes: 30));
    expect(book.observeNews(stock, [_news(first)], first), hasLength(1));
    expect(book.observeNews(stock, [_news(second)], second), isEmpty);
    final reopened = _restore(book);
    expect(reopened.observeNews(stock, [_news(first)], boundary), isEmpty);
    expect(
        reopened.observeNews(stock, [_news(second)], boundary).single.quoteTime,
        second);
    final later = boundary.add(const Duration(hours: 1));
    expect(
        _restore(reopened).observeNews(stock, [_news(second)], later), isEmpty);
  });

  test(
      'Doppelter oder veralteter Import respektiert neuere Einstellungen und Zeitpunkt',
      () {
    final ui = ChartAlertBook()..configure(stock.id, _company);
    final workerCopy = _restore(ui);
    final first = DateTime.now().toUtc().add(const Duration(minutes: 1));
    final second = first.add(const Duration(hours: 1));
    workerCopy.observeNews(stock, [_news(first)], first);
    ui.configure(
        stock.id,
        const AlertSettings(
            types: {AlertType.company},
            deviceNotifications: true,
            background: true,
            quiet: true));
    ui.mergeChecks(workerCopy);
    expect(ui.settingsFor(stock.id).quiet, isTrue);
    expect(ui.observeNews(stock, [_news(first)], second), isEmpty);
    ui.observeNews(stock, [_news(second)], second);
    ui.mergeChecks(_restore(workerCopy));
    expect(ui.history.map((event) => event.quoteTime), [second, first]);
    expect(
        ui.observeNews(
            stock, [_news(second)], second.add(const Duration(hours: 2))),
        isEmpty);
    final disabled = ChartAlertBook()
      ..configure(stock.id, const AlertSettings(types: {AlertType.company}));
    disabled.mergeChecks(workerCopy);
    expect(disabled.history, isEmpty);
    expect(disabled.backgroundEnabled, isFalse);
  });

  test(
      'Android erhält nur aktive Aufträge und fehlende Planung bleibt sichtbar',
      () async {
    SharedPreferences.setMockInitialValues({});
    final calls = <bool>[];
    messenger.setMockMethodCallHandler(control, (call) async {
      if (call.method == 'pending') return null;
      expect(call.method, 'schedule');
      calls.add(call.arguments as bool);
      return false;
    });
    final state = AppState(
      marketData: DemoMarketDataRepository(),
      analysisGateway: RuleBasedAnalysisGateway(),
      store: SharedPreferencesLocalStore(),
      backgroundChecks: BackgroundChecks(),
    );
    addTearDown(state.dispose);
    await state.initialize();
    expect(state.backgroundUnavailable, isFalse);
    await state.configureAlerts(stock, _company);
    expect(state.backgroundUnavailable, isTrue);
    await state.configureAlerts(stock, const AlertSettings());
    expect(state.backgroundUnavailable, isFalse);
    expect(calls, [false, true, false]);
  });

  test('Android-Posteingang wird erst nach erfolgreicher Übernahme bestätigt',
      () async {
    final pending = ChartAlertBook()..configure(stock.id, _company);
    final payload = jsonEncode(pending.toJson());
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(control, (call) async {
      calls.add(call);
      return call.method == 'pending' ? payload : null;
    });
    final service = BackgroundChecks();
    await expectLater(
        service.importPending((_) async => throw const FileSystemException()),
        throwsA(isA<FileSystemException>()));
    expect(calls.map((call) => call.method), ['pending']);
    await service.importPending((book) async {
      expect(book.settingsFor(stock.id).runsInBackground, isTrue);
      expect(calls.last.method, 'pending');
    });
    expect(calls.map((call) => call.method), ['pending', 'pending', 'ack']);
    expect(calls.last.arguments, payload);
  });

  test('Fehlender Nachrichtenzeitpunkt wird ohne Nachmeldung wiederhergestellt',
      () {
    final book = ChartAlertBook.fromJson({
      'settings': {stock.id: _company.toJson()},
    });
    final start = DateTime.utc(2026, 12, 18, 12);
    final next = start.add(const Duration(minutes: 15));
    expect(book.observeNews(stock, [_news(start)], start), isEmpty);
    final restored = _restore(book);
    expect(restored.observeNews(stock, [_news(next)], next), hasLength(1));
  });

  test('Fehlende oder gesperrte Android-Schnittstelle meldet keinen Erfolg',
      () async {
    final service = BackgroundChecks();
    expect(await service.schedule(true), isFalse);
    messenger.setMockMethodCallHandler(
        control, (_) async => throw PlatformException(code: 'disabled'));
    expect(await service.schedule(true), isFalse);
    await service.importPending((_) async => fail('Kein Auftrag verfügbar'));
  });

  test(
      'Auftrag ohne Freigabe übermittelt keine Depotdaten und verändert die Datei nicht',
      () async {
    final dir = await Directory.systemTemp.createTemp('ev-background-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/${DurableLocalStore.fileName}');
    final data = jsonEncode({
      'chartAlerts': (ChartAlertBook()
            ..configure(
                stock.id, const AlertSettings(types: {AlertType.scenario})))
          .toJson(),
      'instruments': [stock.toJson()],
      'holdings': [
        {'id': 'private-position'}
      ],
    });
    await file.writeAsString(data);
    final output = <Map>[];
    messenger.setMockMethodCallHandler(worker, (call) async {
      if (call.method == 'input') return [dir.path, null];
      expect(call.method, 'done');
      output.add(call.arguments as Map);
      return null;
    });
    await runScheduledCheck();
    expect(output.single['alerts'], isEmpty);
    expect(output.single['book'], isNot(contains('private-position')));
    expect(jsonDecode(output.single['book'] as String)['settings'],
        contains(stock.id));
    expect(await file.readAsString(), data);
    await file.writeAsString('{broken');
    await runScheduledCheck();
    expect(output.last, isEmpty);
    expect(await file.readAsString(), '{broken');
  });
}
