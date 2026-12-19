import 'package:elliott_vision/src/analysis_engine.dart';
import 'package:elliott_vision/src/forecast_review.dart';
import 'package:elliott_vision/src/forecast_screen.dart';
import 'package:elliott_vision/src/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime _time(int i) => DateTime.utc(2025, 1, 1 + i);

PriceCandle _bar(int i,
        {double open = 100,
        double high = 101,
        double low = 99,
        double close = 100}) =>
    PriceCandle(
        timestamp: _time(i), open: open, high: high, low: low, close: close);

Instrument _stock(
    {int count = 26, Map<int, PriceCandle> overrides = const {}}) {
  final candles = List.generate(count, (i) => overrides[i] ?? _bar(i));
  return Instrument(
      id: 'test',
      name: 'Test AG',
      ticker: 'TST',
      isin: '',
      defaultVenue: 'Xetra',
      venues: const ['Xetra'],
      originalCurrency: 'EUR',
      originalPrice: 100,
      euroPrice: 100,
      fxRate: 1,
      athEuro: 999,
      atlEuro: 1,
      dataTimestamp: _time(count),
      historyEuro: candles.map((c) => c.close).toList(),
      historyTimestamps: candles.map((c) => c.timestamp).toList(),
      candlesEuro: candles,
      isLive: true,
      quoteInfo: QuoteInfo(fetchedAt: _time(count)));
}

class _Engine implements AnalysisGateway {
  _Engine({this.bullInvalidation = 95});
  final double bullInvalidation;
  final seen = <Instrument>[];

  @override
  AnalysisResult analyze(Instrument instrument, {DateTime? now}) {
    seen.add(instrument);
    return AnalysisResult(
        id: 'a',
        instrumentId: instrument.id,
        createdAt: now ?? instrument.dataTimestamp,
        dataTimestamp: instrument.dataTimestamp,
        overallScore: 70,
        primaryScenarioId: 'up',
        engineVersion: 'frozen-test',
        explanationModel: 'test',
        promptVersion: '',
        instrumentSnapshot: instrument,
        timeframe: instrument.timeframe,
        scenarios: [
          AnalysisScenario(
              id: 'up',
              title: 'Up',
              kind: ScenarioKind.bullish,
              probability: 70,
              score: 70,
              targetEuro: 110,
              invalidationEuro: bullInvalidation,
              projectionEuro: const [],
              thesis: 'test'),
          const AnalysisScenario(
              id: 'down',
              title: 'Down',
              kind: ScenarioKind.bearish,
              probability: 30,
              score: 30,
              targetEuro: 90,
              invalidationEuro: 105,
              projectionEuro: [],
              thesis: 'test'),
        ]);
  }
}

void main() {
  test('Stichtage verwenden nur frühere Daten und getrennte Testfenster', () {
    final engine = _Engine();
    final stock = _stock(count: 31, overrides: {
      20: _bar(20, high: 112, close: 110),
      25: _bar(25, low: 80),
      30: _bar(30, high: 1500, low: 1),
    }).copyWith(euroPrice: 1500, originalPrice: 1500, fxRate: 2);
    final review = ForecastReview.run(stock, gateway: engine);
    expect(engine.seen.map((i) => i.historyEuro.length), [20, 25]);
    final first = engine.seen.first;
    expect(first.dataTimestamp, _time(19));
    expect(first.historyTimestamps.last, _time(19));
    expect(first.euroPrice, 100);
    expect(first.originalPrice, 100);
    expect(first.fxRate, 1);
    expect(first.isLive, isFalse);
    expect(first.quoteInfo.fetchedAt, isNull);
    expect(first.athEuro, 101);
    expect(first.atlEuro, 99);
    expect(first.candlesEuro.length, 20);
    expect(engine.seen.last.athEuro, 112);
    expect(engine.seen.last.atlEuro, 99);
    expect(review.trials.map((t) => t.outcome), [
      ForecastOutcome.targetFirst,
      ForecastOutcome.invalidatedFirst,
      ForecastOutcome.invalidatedFirst,
      ForecastOutcome.targetFirst,
    ]);
    expect(review.trials.last.origin, _time(24));
    expect(stock.candlesEuro.length, 31);
    expect(stock.euroPrice, 1500);
  });

  test('Nur das zuerst erreichte Niveau zählt, die letzte Kerze entfällt', () {
    for (final (high, low, open, expected) in [
      (110.0, 95.0, 100.0, ForecastOutcome.ambiguous),
      (111.0, 94.0, 111.0, ForecastOutcome.targetFirst),
      (111.0, 94.0, 94.0, ForecastOutcome.invalidatedFirst),
      (110.0, 98.0, 100.0, ForecastOutcome.targetFirst),
      (106.0, 95.0, 100.0, ForecastOutcome.invalidatedFirst),
    ]) {
      final outcome = ForecastReview.run(
              _stock(overrides: {
                20: _bar(20, high: high, low: low, open: open),
                21: _bar(21, high: 120, low: 80)
              }),
              gateway: _Engine())
          .trials
          .first
          .outcome;
      expect(outcome, expected);
    }
    final open = ForecastReview.run(
        _stock(overrides: {25: _bar(25, high: 111)}),
        gateway: _Engine());
    expect(open.trials.first.outcome, ForecastOutcome.neither);
  });

  test(
      'Bärischer Kursrutsch zur Eröffnung und beide Schwellen sind unterscheidbar',
      () {
    final result = ForecastReview.run(
        _stock(count: 31, overrides: {
          20: _bar(20, open: 85, low: 80, high: 106),
          25: _bar(25, low: 85, high: 106),
        }),
        gateway: _Engine());
    final bear = result.summary(ScenarioKind.bearish);
    expect(bear.ambiguous, 1);
    expect(bear.hits, 1);
    expect(bear.eligible, 2);
    expect(bear.confirmedShare, 0.5);
    expect(result.summary(ScenarioKind.bullish).hits, 0);
  });

  test('Abgelaufene Fenster bleiben im Nenner, unmögliche Marken nicht', () {
    final stock = _stock(count: 31, overrides: {24: _bar(24, high: 112)});
    final data = ForecastReview.run(stock, gateway: _Engine())
        .summary(ScenarioKind.bullish);
    expect(data.confirmedShare, 0.5);
    expect(data.count(ForecastOutcome.neither), 1);
    final noValid =
        ForecastReview.run(stock, gateway: _Engine(bullInvalidation: 100))
            .summary(ScenarioKind.bullish);
    expect(noValid.excluded, 2);
    expect(noValid.confirmedShare, isNull);
  });

  test(
      'Zu kurze Serien, Lücken und widersprüchliche Kerzen liefern keine Quote',
      () {
    for (final stock in [
      _stock(count: 25),
      _stock(overrides: {1: _bar(0)}),
      _stock(overrides: {1: _bar(2)}),
      _stock(overrides: {3: _bar(3, high: 94)}),
      _stock().copyWith(
          historyTimestamps: [_time(0).add(const Duration(hours: 1))]),
      _stock().copyWith(quoteInfo: QuoteInfo(fetchedAt: _time(12))),
    ]) {
      final engine = _Engine();
      final result = ForecastReview.run(stock, gateway: engine);
      expect(result.problem, isNotNull);
      expect(engine.seen, isEmpty);
      expect(result.trials, isEmpty);
    }
  });

  test(
      'Archiv bleibt unverändert, nur vollständige neue Kerzen und ursprüngliche Marken',
      () {
    final old = _stock(count: 20).copyWith(dataTimestamp: _time(19));
    final saved =
        _Engine().analyze(old, now: _time(19).add(const Duration(hours: 7)));
    final fromArchive = saved.toJson();
    final current = _stock(count: 31, overrides: {
      19: _bar(19, low: 89),
      22: _bar(22, high: 106), // actual gateway may set a different target
      24: _bar(24, high: 110),
    });
    final result = ForecastReview.run(current, history: [
      saved,
      _Engine().analyze(old.copyWith(defaultVenue: 'andere Börse')),
      _Engine().analyze(current, now: _time(31)),
      _Engine().analyze(old.copyWith(fxRate: 1.55), now: _time(19)),
    ]);
    expect(result.saved.length, 2);
    expect(result.saved.first.weight, 70);
    expect(result.saved.first.outcome, ForecastOutcome.targetFirst);
    expect(result.saved.last.outcome, ForecastOutcome.invalidatedFirst);
    expect(result.incompatible, 1);
    expect(result.pending, 1);
    expect(saved.toJson(), fromArchive);
  });

  test('Echte Regelengine bleibt bei zusätzlicher Zukunft stabil', () {
    final series = {
      for (var i = 0; i < 50; i++)
        i: _bar(i, high: 104, low: 96, close: 98 + (i % 6).toDouble())
    };
    final short = ForecastReview.run(_stock(overrides: series));
    final long = ForecastReview.run(_stock(count: 50, overrides: series));
    expect(short.trials.map((t) => t.kind),
        [ScenarioKind.bullish, ScenarioKind.bearish]);
    for (var i = 0; i < 2; i++) {
      final a = short.trials[i], b = long.trials[i];
      expect(a.targetChange, b.targetChange);
      expect(a.invalidationChange, b.invalidationChange);
      expect(a.weight, b.weight);
      expect(a.outcome, b.outcome);
    }
  });

  testWidgets('Bericht funktioniert auf schmalem Display mit großer Schrift',
      (tester) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final stock = _stock(count: 72, overrides: {20: _bar(20, high: 111)});
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: MediaQuery.withClampedTextScaling(
                minScaleFactor: 1.45,
                child: ForecastReport(
                    instrument: stock,
                    review: ForecastReview.run(stock, gateway: _Engine()))))));
    expect(find.text('1 von 10 · Ziel zuerst'), findsOneWidget);
    expect(find.text('10,0 % bestätigte Treffer'), findsOneWidget);
    final toggle = find.text('Gewichte und Beispiele').first;
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.text('ab 50 % · 1 von 10'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Wie wird geprüft?'), 470,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
