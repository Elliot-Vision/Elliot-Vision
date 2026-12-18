import 'dart:convert';

import 'package:elliott_vision/elliott_vision.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
      'Analyse liest OHLC in Euro bei Richtungswechsel, Zoom und Reiterwechsel',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(430, 960));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferences.setMockInitialValues({});
    final repository = LiveMarketDataRepository(
      client: MockClient(_marketResponse),
      now: () => DateTime.utc(2025, 11, 14, 21, 1),
    );
    final state = AppState(
      marketData: repository,
      analysisGateway: RuleBasedAnalysisGateway(),
      store: SharedPreferencesLocalStore(),
    );
    await state.initialize();
    final instrument = await state.loadSeries(
      DemoMarketDataRepository().byId('aapl'),
      ChartTimeframe.oneMonth,
    );
    expect(instrument.isLive, isTrue);
    await tester.pumpWidget(AppScope(
      notifier: state,
      child: MaterialApp(home: AnalysisScreen(instrument: instrument)),
    ));
    await tester.pumpAndSettle();
    ElliottScenarioChart chart() =>
        tester.widget<ElliottScenarioChart>(find.byType(ElliottScenarioChart));
    String inspection() => tester
        .widget<Text>(find.byKey(const ValueKey('chart-inspection')))
        .data!;

    expect(chart().candleMode, isFalse);
    await tester.tap(find.text('Price Action'));
    await tester.pumpAndSettle();
    expect(chart().candleMode, isTrue);
    expect(chart().visibleScenarioIds, isEmpty);
    expect(chart().instrument.candlesEuro, hasLength(4));
    expect(find.textContaining('Kerzenintervall: 1d · Yahoo Finance'),
        findsOneWidget);

    final area = find.byKey(const ValueKey('chart-gestures'));
    final bounds = tester.getRect(area);
    final finger = await tester.startGesture(bounds.center);
    await finger.moveTo(bounds.centerRight - const Offset(12, 0));
    await tester.pump();
    expect(inspection(), contains('O 216,84 · H 220,77 · T 215,68 · S 217,93'));
    await tester.pump(const Duration(seconds: 1));
    await finger.moveTo(bounds.centerLeft + const Offset(12, 15));
    await tester.pump();
    expect(inspection(), contains('O 215,85 · H 220,73 · T 215,84 · S 220,20'));
    await finger.up();
    await tester.pumpAndSettle();

    final left = await tester.startGesture(bounds.center - const Offset(25, 0));
    final right =
        await tester.startGesture(bounds.center + const Offset(25, 0));
    await left.moveTo(bounds.center - const Offset(50, 0));
    await right.moveTo(bounds.center + const Offset(50, 0));
    await left.up();
    await right.up();
    await tester.pumpAndSettle();
    expect(find.text('Zurücksetzen (2.0×)'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('timeframe-dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('3 Monate').last);
    await tester.pumpAndSettle();
    expect(chart().candleMode, isTrue);
    expect(chart().instrument.timeframe, ChartTimeframe.threeMonths);
    expect(chart().instrument.candlesEuro, hasLength(5));
    expect(find.text('Zurücksetzen (2.0×)'), findsNothing);
    expect(inspection(), isNot(contains('O 215,85')));

    await tester.tap(find.text('Elliott-Wellen'));
    await tester.pumpAndSettle();
    expect(chart().candleMode, isFalse);
    expect(chart().visibleScenarioIds, hasLength(2));
    expect(chart().instrument.timeframe, ChartTimeframe.threeMonths);
    await tester.tap(find.text('Price Action'));
    await tester.pumpAndSettle();
    final after = tester.getRect(area);
    final reading = await tester.startGesture(after.center);
    await reading.moveTo(after.centerLeft + const Offset(12, 0));
    await tester.pump();
    expect(inspection(), contains('O 215,17 · H 218,98 · T 213,96 · S 215,54'));
    await reading.up();
    await tester.pumpAndSettle();
  });
}

// Tageswerte AAPL in USD, 10.–14.11.2025, mit festem Testwechselkurs.
// https://chartexchange.com/symbol/nasdaq-aapl/historical/
Future<http.Response> _marketResponse(http.Request request) async {
  final fx = request.url.path.endsWith('/USDEUR=X');
  if (!fx && !request.url.path.endsWith('/AAPL')) {
    throw StateError('Unerwartetes Symbol: ${request.url.path}');
  }
  final start = request.url.queryParameters['range'] == '1mo' ? 1 : 0;
  final times = [
    for (var day = 10 + start; day <= 14; day++)
      DateTime.utc(2025, 11, day, 14, 30).millisecondsSinceEpoch ~/ 1000,
  ];
  final result = {
    'meta': {
      'currency': fx ? 'EUR' : 'USD',
      'regularMarketPrice': fx ? 0.80 : 272.41,
      'regularMarketTime': times.last + 23400,
      'fullExchangeName': 'Nasdaq',
      'longName': 'Apple Inc.',
    },
    'timestamp': times,
    'indicators': {
      if (!fx)
        'quote': [
          {
            'open': [268.96, 269.81, 275.00, 274.11, 271.05].sublist(start),
            'high': [273.73, 275.91, 275.73, 276.70, 275.96].sublist(start),
            'low': [267.45, 269.80, 271.70, 272.09, 269.60].sublist(start),
            'close': [269.43, 275.25, 273.47, 272.95, 272.41].sublist(start),
          },
        ],
    },
  };
  return http.Response(
      jsonEncode({
        'chart': {
          'result': [result],
          'error': null,
        },
      }),
      200);
}
