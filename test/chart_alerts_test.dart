import 'dart:convert';

import 'package:elliott_vision/src/chart_alerts.dart';
import 'package:elliott_vision/src/models.dart';
import 'package:flutter_test/flutter_test.dart';

final _start = DateTime.utc(2026, 12, 12, 12);

Instrument _quote(
  int minute,
  double price, {
  String id = 'btc',
  String venue = 'Kraken',
  ChartTimeframe timeframe = ChartTimeframe.oneDay,
}) {
  final time = _start.add(Duration(minutes: minute));
  return Instrument(
    id: id,
    name: 'Bitcoin',
    ticker: 'BTC/EUR',
    isin: '',
    defaultVenue: venue,
    venues: [venue],
    originalCurrency: 'EUR',
    originalPrice: price,
    euroPrice: price,
    fxRate: 1,
    athEuro: 150,
    atlEuro: 50,
    dataTimestamp: time,
    historyEuro: [90, 100, price],
    historyTimestamps: [
      _start.subtract(const Duration(minutes: 10)),
      _start.subtract(const Duration(minutes: 5)),
      time,
    ],
    assetType: AssetType.crypto,
    timeframe: timeframe,
    isLive: true,
    quoteInfo: QuoteInfo(origin: QuoteOrigin.krakenTrade, fetchedAt: time),
  );
}

AnalysisScenario _scenario({
  ScenarioKind kind = ScenarioKind.bullish,
  double? target,
  double entryLow = 94,
  double entryHigh = 96,
  int weight = 60,
  List<WaveMarker> markers = const [],
}) {
  final bearish = kind == ScenarioKind.bearish;
  return AnalysisScenario(
    id: kind.name,
    title: kind.label,
    kind: kind,
    probability: weight,
    score: 70,
    targetEuro: target ?? (bearish ? 90 : 110),
    invalidationEuro: bearish ? 109 : 91,
    stopLossEuro: bearish ? 110 : 90,
    entryLowEuro: entryLow,
    entryHighEuro: entryHigh,
    exitLowEuro: bearish ? 88 : 108,
    exitHighEuro: bearish ? 92 : 112,
    projectionEuro: const [],
    thesis: '',
    waveMarkers: markers,
  );
}

List<ChartAlert> _observe(
  ChartAlertBook book,
  Instrument quote, {
  AnalysisScenario? primary,
  AnalysisScenario? alternative,
  DateTime? now,
  bool silent = false,
}) {
  final main = primary ?? _scenario();
  final analysis = AnalysisResult(
    id: 'test',
    instrumentId: quote.id,
    createdAt: quote.dataTimestamp,
    dataTimestamp: quote.dataTimestamp,
    timeframe: quote.timeframe,
    overallScore: 60,
    primaryScenarioId: main.id,
    scenarios: [main, if (alternative != null) alternative],
    engineVersion: '1',
    explanationModel: '',
    promptVersion: '',
  );
  return book.observe(quote, analysis, now ?? quote.dataTimestamp,
      silent: silent);
}

ChartAlertBook _restore(ChartAlertBook book) => ChartAlertBook.fromJson(
    jsonDecode(jsonEncode(book.toJson())) as Map<String, Object?>);

void main() {
  late ChartAlertBook book;
  setUp(() {
    book = ChartAlertBook()
      ..configure('btc', AlertSettings(types: AlertType.values.toSet()));
  });

  test('Erster Kurs, fremde Instrumente und getrennte Charts bleiben still',
      () {
    expect(_observe(book, _quote(0, 100)), isEmpty);
    expect(_observe(book, _quote(1, 120, id: 'other')), isEmpty);
    expect(_observe(book, _quote(1, 120, venue: 'Andere Börse')), isEmpty);
    expect(_observe(book, _quote(1, 120, timeframe: ChartTimeframe.oneMonth)),
        isEmpty);
    expect(book.history, isEmpty);
    expect(book.settingsFor('other').types, isEmpty);
    expect(_observe(book, _quote(1, 110)).map((a) => a.type),
        unorderedEquals([AlertType.target, AlertType.exit]));
  });

  test('Kursziel und Ausstieg verwenden die zuvor sichtbaren Marken', () {
    _observe(book, _quote(0, 100));
    final events =
        _observe(book, _quote(1, 110), primary: _scenario(target: 125));
    final target = events.singleWhere((a) => a.type == AlertType.target);
    expect(target.message, contains('110,00 €'));
    expect(target.instrumentName, 'Bitcoin');
    expect(target.venue, 'Kraken');
    expect(target.timeframe, ChartTimeframe.oneDay);
    expect(target.quoteTime, _start.add(const Duration(minutes: 1)));
    expect(target.priceEuro, 110);
    expect(target.qualityLabel, contains('Kraken'));
    expect(events.map((a) => a.id).toSet().length, events.length);
    expect(_observe(book, _quote(40, 115)), isEmpty);
  });

  for (final kind in [ScenarioKind.bullish, ScenarioKind.bearish]) {
    test('Stop, Invalidierung und Zielrichtung bei ${kind.label}', () {
      final bearish = kind == ScenarioKind.bearish;
      final scenario = _scenario(kind: kind);
      _observe(book, _quote(0, 100), primary: scenario);
      final failed =
          _observe(book, _quote(1, bearish ? 110 : 90), primary: scenario);
      expect(failed.map((a) => a.type),
          unorderedEquals([AlertType.stop, AlertType.invalidation]));
      expect(_observe(book, _quote(40, 100), primary: scenario), isEmpty);
      final reached =
          _observe(book, _quote(41, bearish ? 90 : 110), primary: scenario);
      expect(reached.map((a) => a.type),
          unorderedEquals([AlertType.target, AlertType.exit]));
    });
  }

  test('Einstieg bei neuer Zone, deutlicher Verschiebung und Eintritt', () {
    _observe(book, _quote(0, 100),
        primary: _scenario(entryLow: 0, entryHigh: 0));
    expect(_observe(book, _quote(1, 100)).single.message,
        contains('Neue Einstiegszone'));
    expect(_observe(book, _quote(33, 100), primary: _scenario(entryLow: 93)),
        isEmpty);
    expect(
        _observe(book, _quote(34, 100), primary: _scenario(entryLow: 90))
            .single
            .message,
        contains('verschoben'));
    final entered =
        _observe(book, _quote(65, 95), primary: _scenario(entryLow: 90));
    expect(entered.single.message, contains('erreicht'));
    expect(_observe(book, _quote(101, 95), primary: _scenario(entryLow: 90)),
        isEmpty);
  });

  test('Hauptszenario und Wahrscheinlichkeiten aller Alternativen', () {
    final bear = _scenario(kind: ScenarioKind.bearish, weight: 28);
    _observe(book, _quote(0, 100), alternative: bear);
    expect(
        _observe(book, _quote(1, 100),
            primary: _scenario(weight: 57),
            alternative: _scenario(kind: ScenarioKind.bearish, weight: 37)),
        isEmpty);
    final changed = _observe(book, _quote(2, 100),
        primary: _scenario(weight: 55),
        alternative: _scenario(kind: ScenarioKind.bearish, weight: 47));
    expect(changed.single.type, AlertType.probability);
    expect(changed.single.message, contains('Bärisch 37 % → 47 %'));
    final switched = _observe(book, _quote(3, 100), primary: bear);
    expect(switched.map((a) => a.type), contains(AlertType.scenario));
  });

  test('Nur relevante Änderungen an Wendepunkten melden', () {
    AnalysisScenario wave(int first, double price) => _scenario(markers: [
          WaveMarker(historyIndex: first, priceEuro: 90, label: '0'),
          WaveMarker(historyIndex: 2, priceEuro: price, label: '1'),
        ]);
    _observe(book, _quote(0, 100), primary: wave(0, 100));
    expect(_observe(book, _quote(1, 101), primary: wave(0, 101)), isEmpty);
    final changed = _observe(book, _quote(2, 101), primary: wave(1, 101));
    expect(changed.single.type, AlertType.wave);
    final moved = _observe(book, _quote(40, 105), primary: wave(1, 105));
    expect(moved.single.type, AlertType.wave);
  });

  test(
      'Verspätete Antworten, alte Kurse und lokale Daten ersetzen keine Referenz',
      () {
    _observe(book, _quote(0, 100));
    expect(_observe(book, _quote(0, 110)), isEmpty);
    expect(_observe(book, _quote(-1, 110)), isEmpty);
    expect(
        _observe(book, _quote(1, 110),
            now: _start.add(const Duration(hours: 1))),
        isEmpty);
    expect(_observe(book, _quote(2, 110).copyWith(isLive: false)), isEmpty);
    expect(_observe(book, _quote(3, 110)).map((a) => a.type),
        contains(AlertType.target));
  });

  test(
      'Konfiguration, Referenzen, Verlauf und Mindestabstand überleben Neustart',
      () {
    book.configure(
        'btc',
        const AlertSettings(
            types: {AlertType.target},
            cooldownMinutes: 15,
            deviceNotifications: true));
    _observe(book, _quote(0, 100));
    book = _restore(book);
    expect(book.instrumentIds, {'btc'});
    expect(book.settingsFor('btc').deviceNotifications, isTrue);
    final first = _observe(book, _quote(1, 110)).single;
    expect(first.type, AlertType.target);
    book = _restore(book);
    expect(book.history.single.toJson(), first.toJson());
    expect(_observe(book, _quote(1, 110)), isEmpty);
    _observe(book, _quote(2, 100));
    expect(_observe(book, _quote(3, 110)), isEmpty);
    _observe(book, _quote(4, 100));
    expect(_observe(book, _quote(16, 110)).single.type, AlertType.target);
    expect(book.history.last.id, first.id);
    book.configure('btc', const AlertSettings());
    expect(book.instrumentIds, isEmpty);
    book.configure('btc', const AlertSettings(types: {AlertType.stop}));
    expect(_observe(book, _quote(40, 85)), isEmpty);
    expect(book.history, hasLength(2));
  });

  test('Stilles Aktualisieren und beschädigte Einträge lösen keinen Alarm aus',
      () {
    _observe(book, _quote(0, 100));
    expect(_observe(book, _quote(1, 110), silent: true), isEmpty);
    expect(_observe(book, _quote(2, 112)), isEmpty);
    final backup = book.toJson();
    backup['history'] = [
      null,
      {'type': 'old'}
    ];
    expect(ChartAlertBook.fromJson(backup).history, isEmpty);
    expect(ChartAlertBook.fromJson({}).instrumentIds, isEmpty);
  });
}
