import 'dart:io';

import 'package:elliott_vision/elliott_vision.dart';
import 'package:elliott_vision/src/device_alerts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Device extends DeviceAlerts {
  void Function(String)? open;
  String? notificationId;
  String? body;
  int permissionRequests = 0;

  @override
  Future<void> initialize(void Function(String) onTap) async {
    open = onTap;
  }

  @override
  Future<bool> requestPermission() async {
    permissionRequests++;
    return false;
  }

  @override
  Future<bool> show(
      {required String alertId,
      required String title,
      required String body}) async {
    notificationId = alertId;
    this.body = body;
    return true;
  }
}

class _Quotes extends DemoMarketDataRepository {
  _Quotes() {
    initial = _makeQuote(byId('aapl'), 190, 2);
    restore([initial]);
  }

  late final Instrument initial;
  int refreshCount = 0;
  bool jump = false;

  Instrument _makeQuote(Instrument instrument, double price, int ageMinutes) {
    final stamp =
        DateTime.now().toUtc().subtract(Duration(minutes: ageMinutes));
    return instrument.copyWith(
      originalCurrency: 'EUR',
      fxRate: 1,
      originalPrice: price,
      euroPrice: price,
      historyEuro: [...instrument.historyEuro.take(35), price],
      dataTimestamp: stamp,
      timeframe: ChartTimeframe.oneMonth,
      isLive: true,
      quoteInfo: QuoteInfo(
        origin: QuoteOrigin.yahooQuote,
        fetchedAt: stamp,
        marketOpen: stamp.subtract(const Duration(hours: 1)),
        marketClose: stamp.add(const Duration(hours: 1)),
      ),
    );
  }

  late final changed = _makeQuote(initial, 380, 1);

  @override
  Future<Instrument> refresh(Instrument instrument) async {
    refreshCount++;
    final result = jump ? changed : instrument;
    restore([result]);
    return result;
  }
}

AppState _state(_Quotes quotes, LocalStore store, _Device device) => AppState(
      marketData: quotes,
      store: store,
      analysisGateway: RuleBasedAnalysisGateway(),
      deviceAlerts: device,
    );

const _settings = AlertSettings(
  types: {AlertType.probability},
  probabilityPoints: 1,
  deviceNotifications: true,
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('Parallele Aktualisierungen und Neustart behalten einen Hinweis',
      () async {
    final dir = await Directory.systemTemp.createTemp('ev-alerts-');
    addTearDown(() => dir.delete(recursive: true));
    final store = await DurableLocalStore.open(directory: dir);
    final quotes = _Quotes();
    final state = _state(quotes, store, _Device());
    await state.initialize();
    await state.configureAlerts(quotes.initial, _settings);
    expect(state.alertHistory, isEmpty);
    quotes.jump = true;
    await Future.wait([
      state.refreshInstrument(quotes.initial),
      state.refreshPortfolio(watchedOnly: true),
    ]);
    final item = state.alertHistory.single;
    expect(item.type, AlertType.probability);
    expect(item.quoteTime, quotes.changed.dataTimestamp);
    expect(state.history, isEmpty);
    final reopened = await DurableLocalStore.open(directory: dir);
    final otherQuotes = _Quotes();
    final restored = _state(otherQuotes, reopened, _Device());
    await restored.initialize();
    while (restored.isRefreshingPortfolio) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(otherQuotes.refreshCount, 1);
    expect(restored.alertHistory.single.id, item.id);
    expect(restored.alertSettings('aapl').probabilityPoints, 1);
    await restored.configureAlerts(otherQuotes.initial, const AlertSettings());
    expect(restored.watchedInstruments, isEmpty);
    expect(restored.alertHistory.single.id, item.id);
  });

  testWidgets(
      'Glocke speichert die Auswahl auch bei abgelehnter Gerätefreigabe',
      (tester) async {
    final quotes = _Quotes();
    final device = _Device();
    final state = _state(quotes, SharedPreferencesLocalStore(), device);
    await state.initialize();
    await tester.pumpWidget(AppScope(
      notifier: state,
      child: MaterialApp(home: AnalysisScreen(instrument: quotes.initial)),
    ));
    await tester.tap(find.byTooltip('Chart-Hinweise einstellen'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('alert-type-entry')));
    await tester.pumpAndSettle();
    final toggle = find.byKey(const ValueKey('alert-device'));
    await tester.scrollUntilVisible(toggle, 240,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    expect(device.permissionRequests, 0);
    await tester.tap(find.byKey(const ValueKey('save-alerts')));
    await tester.pumpAndSettle();
    expect(device.permissionRequests, 1);
    expect(state.alertSettings('aapl').types, {AlertType.entry});
    expect(state.alertSettings('aapl').deviceNotifications, isFalse);
    expect(
        find.textContaining('Gerätemeldungen sind gesperrt'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Verlauf und Gerätetipp öffnen denselben Chart nach Zeitraumwechsel',
      (tester) async {
    final quotes = _Quotes();
    final device = _Device();
    final state = _state(quotes, SharedPreferencesLocalStore(), device);
    await state.initialize();
    await state.configureAlerts(quotes.initial, _settings);
    await tester.pumpWidget(ElliottVisionApp(state: state));
    await tester.pumpAndSettle();
    quotes.jump = true;
    await state.refreshPortfolio(watchedOnly: true);
    await tester.pumpAndSettle();
    final alert = state.alertHistory.single;
    expect(find.textContaining('Analytischer Hinweis'), findsOneWidget);
    expect(device.notificationId, alert.id);
    expect(device.body, contains('1 Monat'));
    expect(device.body, contains(alert.qualityLabel));
    await tester.tap(find.textContaining('Analytischer Hinweis'));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<AnalysisScreen>(find.byType(AnalysisScreen))
            .instrument
            .id,
        alert.instrumentId);
    await tester.tap(find.byTooltip('Zurück'));
    await tester.pumpAndSettle();
    await state.loadSeries(quotes.changed, ChartTimeframe.fiveDays);
    await tester.pumpAndSettle();
    device.open!(alert.id);
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<AnalysisScreen>(find.byType(AnalysisScreen))
            .instrument
            .timeframe,
        ChartTimeframe.oneMonth);
    await tester.tap(find.byTooltip('Zurück'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Chart-Hinweise öffnen'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('alert-${alert.id}')));
    await tester.pumpAndSettle();
    final chart = tester.widget<AnalysisScreen>(find.byType(AnalysisScreen));
    expect(chart.instrument.id, 'aapl');
    expect(chart.instrument.timeframe, ChartTimeframe.oneMonth);
    expect(chart.instrument.defaultVenue, alert.venue);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Favoriten und Depot teilen sich einen Abruf pro Wert',
      (tester) async {
    final quotes = _Quotes();
    final state = _state(quotes, SharedPreferencesLocalStore(), _Device());
    await state.initialize();
    await state.toggleFavorite('aapl');
    await tester.pumpWidget(ElliottVisionApp(state: state));
    await tester.pumpAndSettle();
    var before = quotes.refreshCount;
    await tester.pump(const Duration(minutes: 5));
    expect(quotes.refreshCount, before + 1);
    expect(state.alertHistory, isEmpty);
    await state.addHolding(Holding(
      id: 'one',
      instrumentId: 'aapl',
      purchaseDate: DateTime.utc(2026, 1, 1),
      purchasePriceEuro: 170,
      quantity: 1,
    ));
    await tester.pumpAndSettle();
    await state.configureAlerts(quotes.initial, _settings);
    await tester.pumpAndSettle();
    before = quotes.refreshCount;
    await tester.pump(const Duration(minutes: 5));
    expect(quotes.refreshCount, before + 1);
    await state.toggleFavorite('aapl');
    await state.configureAlerts(quotes.initial, const AlertSettings(types: {}));
    await tester.pumpAndSettle();
    before = quotes.refreshCount;
    await tester.pump(const Duration(minutes: 5));
    expect(quotes.refreshCount, before + 1);
    await state.removeHolding('one');
    await tester.pumpAndSettle();
    await tester.pump(const Duration(minutes: 10));
    expect(quotes.refreshCount, before + 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Automatische Abrufe laufen nur im Vordergrund', (tester) async {
    final quotes = _Quotes();
    final state = _state(quotes, SharedPreferencesLocalStore(), _Device());
    await state.initialize();
    await state.configureAlerts(quotes.initial, _settings);
    await tester.pumpWidget(ElliottVisionApp(state: state));
    await tester.pumpAndSettle();
    final initialCount = quotes.refreshCount;
    await tester.pump(const Duration(minutes: 5));
    expect(quotes.refreshCount, initialCount + 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(minutes: 10));
    expect(quotes.refreshCount, initialCount + 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
