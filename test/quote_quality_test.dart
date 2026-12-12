import 'dart:convert';

import 'package:elliott_vision/src/demo_data.dart';
import 'package:elliott_vision/src/live_market_data.dart';
import 'package:elliott_vision/src/models.dart';
import 'package:elliott_vision/src/quote_quality.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  final now = DateTime.utc(2026, 12, 11, 16);
  final open = now.subtract(const Duration(hours: 2));
  final close = now.add(const Duration(hours: 1));
  final demo = DemoMarketDataRepository().byId('aapl');

  Instrument stock({DateTime? fx, DateTime? timestamp}) => demo.copyWith(
        isLive: true,
        dataTimestamp: timestamp ?? now,
        quoteInfo: QuoteInfo(
          origin: QuoteOrigin.yahooQuote,
          fetchedAt: now,
          marketOpen: open,
          marketClose: close,
          fxTimestamp: fx,
        ),
      );

  test('Demo, ältere Dateien und neu eingelesene Kurse bleiben gesperrt', () {
    expect(assessQuote(demo, now).allowsAlerts, isFalse);
    final old = stock(fx: now).toJson()..remove('quoteInfo');
    expect(assessQuote(Instrument.fromJson(old), now).allowsAlerts, isFalse);
    final reloaded = Instrument.fromJson(stock(fx: now).toJson());
    expect(reloaded.quoteInfo.fxTimestamp, now);
    expect(reloaded.quoteInfo.marketOpen, open);
    expect(reloaded.quoteInfo.marketClose, close);
    final repository = LiveMarketDataRepository(seed: [reloaded]);
    expect(
        assessQuote(repository.byId(reloaded.id), now).allowsAlerts, isFalse);
  });

  test('Kursalter und reguläres Handelsfenster gelten unabhängig vom Abruf',
      () {
    final quote = stock(fx: now);
    expect(assessQuote(quote, now).allowsAlerts, isTrue);
    expect(
        assessQuote(quote, now.add(const Duration(minutes: 20))).allowsAlerts,
        isTrue);
    expect(
        assessQuote(quote, now.add(const Duration(minutes: 21))).allowsAlerts,
        isFalse);
    expect(assessQuote(quote, close).label, contains('Außerhalb'));
    expect(assessQuote(quote, open).allowsAlerts, isFalse);
    expect(
        assessQuote(
                stock(timestamp: now.add(const Duration(seconds: 1)), fx: now),
                now)
            .allowsAlerts,
        isFalse);
    final missing = quote.copyWith(
        quoteInfo: QuoteInfo(
            origin: QuoteOrigin.yahooQuote, fetchedAt: now, fxTimestamp: now));
    expect(assessQuote(missing, now).label, contains('Handelszeit unbekannt'));
  });

  test('Devisenkurs muss datiert und höchstens 30 Minuten alt sein', () {
    for (final fx in [
      null,
      now.subtract(const Duration(minutes: 31)),
      now.add(const Duration(minutes: 1))
    ]) {
      expect(assessQuote(stock(fx: fx), now).allowsAlerts, isFalse);
    }
    expect(
        assessQuote(stock(fx: now.subtract(const Duration(minutes: 30))), now)
            .allowsAlerts,
        isTrue);
  });

  test(
      'Datenqualität folgt der Yahoo-Antwort einschließlich USD-Alias und FX-Cache',
      () async {
    int seconds(DateTime time) => time.millisecondsSinceEpoch ~/ 1000;
    final meta = <String, Object>{
      'currency': 'USD',
      'symbol': 'AAPL',
      'regularMarketPrice': 100,
      'regularMarketTime': seconds(now),
      'currentTradingPeriod': {
        'regular': {'start': seconds(open), 'end': seconds(close)},
      },
    };
    var fetched = now;
    var fxRequests = 0;
    final repo = LiveMarketDataRepository(
      now: () => fetched,
      client: MockClient((request) async {
        final isFx = request.url.path.endsWith('USDEUR=X');
        if (isFx) fxRequests++;
        return http.Response(
            jsonEncode({
              'chart': {
                'result': [
                  {
                    'meta': isFx
                        ? {
                            'symbol': 'EUR=X',
                            'currency': 'EUR',
                            'regularMarketPrice': 0.9,
                            'regularMarketTime': seconds(now),
                          }
                        : meta,
                    'timestamp': [seconds(open), seconds(now)],
                    'indicators': {
                      'quote': [
                        {
                          'close': [90, 100]
                        }
                      ],
                    },
                  },
                ],
              },
            }),
            200);
      }),
    );
    Future<Instrument> load() => repo.loadSeries(demo, ChartTimeframe.maximum);
    final fresh = await load();
    expect(fresh.euroPrice, 90);
    expect(fresh.quoteInfo.marketOpen, open);
    expect(fresh.quoteInfo.marketClose, close);
    expect(fresh.quoteInfo.reportedDelay, isNull);
    expect(assessQuote(fresh, now).allowsAlerts, isTrue);
    fetched = now.add(const Duration(minutes: 2));
    meta['exchangeDataDelayedBy'] = 900;
    final delayed = await load();
    expect(fxRequests, 1);
    expect(delayed.quoteInfo.fxTimestamp, now);
    expect(delayed.quoteInfo.fetchedAt, fetched);
    expect(assessQuote(delayed, fetched).label, contains('Verzögert'));
    meta.remove('regularMarketTime');
    final fallback = await load();
    expect(fallback.quoteInfo.origin, QuoteOrigin.yahooClose);
    expect(assessQuote(fallback, fetched).allowsAlerts, isFalse);
    meta['symbol'] = 'MSFT';
    await expectLater(load(), throwsA(isA<MarketDataException>()));
    meta.remove('currency');
    await expectLater(load(), throwsA(isA<MarketDataException>()));
  });
}
