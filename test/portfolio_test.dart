import 'package:elliott_vision/elliott_vision.dart';
import 'package:elliott_vision/src/portfolio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Holding lot(
        String id, String symbol, double price, double quantity, double fee) =>
    Holding(
        id: id,
        instrumentId: symbol,
        purchaseDate: DateTime(2026, 1, int.parse(id)),
        purchasePriceEuro: price,
        quantity: quantity,
        purchaseFeeEuro: fee,
        note: 'Kauf $id');

void main() {
  test('Normalisierte ISIN, gewichteter Einstand und Handelsplätze', () {
    final apple = DemoMarketDataRepository().byId('aapl');
    final quotes = {
      'aapl': apple.copyWith(euroPrice: 200),
      'us0378331005': Instrument.fromJson({
        ...apple.toJson(),
        'id': 'us0378331005',
        'isin': 'us 0378-331005',
        'euroPrice': 198.0
      }),
    };
    final position = portfolioPositions(
        [lot('1', 'aapl', 100, 2, 1.5), lot('2', 'us0378331005', 150, .5, 2.5)],
        (id) => quotes[id]).single;
    expect(position.purchases.map((h) => h.id), ['2', '1']);
    expect(position.instruments, hasLength(2));
    expect(position.quantity, 2.5);
    expect(position.feesEuro, 4);
    expect(position.investedEuro, 279);
    expect(position.averageEntryEuro, 111.6);
    expect(position.currentValueEuro, 499);
    expect(position.resultEuro, 220);
    expect(position.resultPercent, closeTo(220 / 279 * 100, .00001));
  });

  test(
      'Ohne bestätigte ISIN zählt nur die Instrument-ID, kein Verlust bei fehlendem Kurs',
      () {
    final apple = DemoMarketDataRepository().byId('aapl');
    for (final isin in ['Nicht verfügbar', '', 'US0378331006']) {
      final positions = portfolioPositions([
        lot('1', 'a', 100, 1, 1),
        lot('2', 'b', 100, 1, 2),
        lot('3', 'b', 100, 2, 3),
        lot('4', 'missing', 100, 2, 4),
      ], (id) => id == 'missing' ? null : apple.copyWith(isin: isin));
      expect(positions, hasLength(3));
      expect(positions[1].quantity, 3);
      expect(positions.last.currentValueEuro, isNull);
      expect(positions.last.resultEuro, isNull);
      expect(positions.last.investedEuro, 204);
    }
  });

  test('Kaufgebühren sind optional und werden je Kauf genau einmal gespeichert',
      () {
    final h = lot('1', 'aapl', 100, 3, 2.49);
    final raw = h.toJson();
    expect(Holding.fromJson(raw).investedEuro, 302.49);
    raw.remove('purchaseFeeEuro');
    expect(Holding.fromJson(raw).investedEuro, 300);
    expect(parsePurchaseAmount('', fee: true), 0);
    expect(parsePurchaseAmount(' 1,29 ', fee: true), 1.29);
    expect(parsePurchaseAmount('0.01', fee: true), .01);
    expect(parsePurchaseAmount('0,00000001'), .00000001);
    for (final bad in ['-1', '1,000', 'NaN', 'Infinity', '1e3', '1.000,00']) {
      expect(parsePurchaseAmount(bad, fee: true), isNull, reason: bad);
    }
  });

  testWidgets(
      'Depot öffnet eigene Ansicht, korrigiert Gebühren und löscht nur den gewählten Kauf',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = SharedPreferencesLocalStore();
    final state = AppState(
        marketData: DemoMarketDataRepository(),
        analysisGateway: RuleBasedAnalysisGateway(),
        store: store);
    await state.initialize();
    await state.addHolding(lot('1', 'aapl', 50, 2, 0));
    await state.addHolding(lot('2', 'aapl', 100, 1, 1));
    await tester.binding.setSurfaceSize(const Size(380, 840));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ElliottVisionApp(state: state));
    Future<void> tap(Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    await tap(find.byIcon(Icons.account_balance_wallet_outlined));
    expect(find.text('201,00 €'), findsOneWidget);
    expect(find.text('Einzelkäufe'), findsNothing);
    await tap(find.text('3 Stück · 2 Käufe'));
    expect(find.text('Positionsdetails'), findsOneWidget);
    expect(find.textContaining('US0378331005'), findsOneWidget);
    await tester.drag(find.text('Gesamtposition'), const Offset(0, -180));
    await tester.pumpAndSettle();
    expect(find.text('Kauf 1'), findsOneWidget);
    expect(find.text('Kauf 2'), findsOneWidget);
    await tap(find.byTooltip('Kauf bearbeiten').first);
    final fee = find.byKey(const ValueKey('holding-fee'));
    await tester.enterText(fee, '-1');
    await tap(find.text('Änderungen speichern'));
    expect(find.textContaining('Kaufgebühren müssen'), findsOneWidget);
    await tester.enterText(fee, '2,25');
    await tap(find.text('Änderungen speichern'));
    expect((await store.loadHoldings()).first.purchaseFeeEuro, 2.25);
    expect(find.textContaining('Investiert 202,25 €'), findsOneWidget);
    await tap(find.byTooltip('Kauf löschen').first);
    await tap(find.text('Löschen'));
    expect(state.holdings.single.id, '1');
    expect(find.text('Kauf 1'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('2 Stück · 1 Kauf'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
