import 'dart:convert';

import 'package:elliott_vision/src/demo_data.dart';
import 'package:elliott_vision/src/models.dart';
import 'package:elliott_vision/src/news_models.dart';
import 'package:elliott_vision/src/news_screen.dart';
import 'package:elliott_vision/src/stock_news.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final now = DateTime.utc(2026, 12, 18, 11);
final stock = DemoMarketDataRepository().byId('aapl');
const link = 'https://news.google.com/rss/articles/CBMiTest?oc=5';
const rss = '''<rss version="2.0"><channel><item>
<title>Apple senkt Jahresprognose - Handelsblatt</title>
<link>$link</link><source url="https://www.handelsblatt.com">Handelsblatt</source>
<pubDate>Thu, 17 Dec 2026 10:00:00 GMT</pubDate>
</item></channel></rss>''';
const empty = '<rss><channel/></rss>';
final yahoo = jsonEncode({
  'news': [
    {
      'title': 'Apple releases quarterly results',
      'publisher': 'Reuters',
      'providerPublishTime': now.millisecondsSinceEpoch ~/ 1000 - 20,
      'relatedTickers': ['AAPL'],
      'link': 'https://finance.yahoo.com/news/quarterly.html'
    }
  ]
});

http.Response ok(String body) => http.Response.bytes(utf8.encode(body), 200);
StockNews source(String xml, String json) => StockNews(
      clock: () => now,
      client: MockClient((request) async =>
          ok(request.url.host == 'news.google.com' ? xml : json)),
    );

class _ScreenSource implements StockNews {
  bool offline = false;
  @override
  void close() {}

  @override
  Future<NewsReport> load(Instrument instrument) async {
    if (offline) return const NewsReport([], ['Google News', 'Yahoo Finance']);
    return NewsReport([
      NewsItem(
          NewsCandidate(
            title: 'Apple senkt Jahresprognose',
            publisher: 'Handelsblatt',
            url: Uri.parse(link),
            publishedAt: now,
            verifiedPublisher: true,
            tickerMatched: false,
          ),
          level: NewsLevel.review,
          topic: 'Geschäftsausblick',
          reason: 'Neue Ziele.',
          uncertain: false),
    ], const []);
  }
}

void main() {
  test('Beide Quellen liefern zuordenbare Meldungen mit Zeit und Herausgeber',
      () async {
    final report = await source(rss, yahoo).load(stock);
    expect(report.level, NewsLevel.review);
    expect(report.unavailable, isEmpty);
    expect(report.items.map((item) => item.publisher),
        ['Reuters', 'Handelsblatt']);
    final item = report.items.last;
    expect(item.title, 'Apple senkt Jahresprognose');
    expect(item.publishedAt, DateTime.utc(2026, 12, 17, 10));
    expect(item.url.toString(), link);
  });

  test('Kein Vertrauen in Textlabels, fremde Domains oder unpassende Symbole',
      () async {
    for (final xml in [
      rss.replaceFirst(
          'www.handelsblatt.com', 'www.handelsblatt.com.example.org'),
      rss.replaceFirst('www.handelsblatt.com', 'jobs.handelsblatt.com'),
      rss.replaceFirst('news.google.com', 'news.google.com@outside.org'),
      rss.replaceFirst('/rss/articles/', '/search/'),
      rss.replaceFirst('https:', 'http:'),
    ]) {
      final result =
          await source(xml, yahoo.replaceFirst('AAPL', 'MSFT')).load(stock);
      expect(result.items, isEmpty);
    }
    for (final json in [
      yahoo.replaceFirst('finance.yahoo.com', 'finance.yahoo.com.evil.example'),
      yahoo.replaceFirst('Reuters', 'Unbekannt'),
      yahoo.replaceFirst('Apple', 'Microsoft'),
    ]) {
      expect((await source(empty, json).load(stock)).items, isEmpty);
    }
  });

  test('Leere Suchergebnisse und Ausfälle werden getrennt', () async {
    expect((await source(empty, '{"news":[]}').load(stock)).level,
        NewsLevel.quiet);
    final partial = await source(rss, '{}').load(stock);
    expect(partial.level, NewsLevel.review);
    expect(partial.unavailable, ['Yahoo Finance']);
    for (final xml in [
      '<html>offline</html>',
      '<rss>',
      rss.replaceFirst('Thu, 17 Dec 2026 10:00:00 GMT', 'ohne Datum'),
      '<!DOCTYPE rss>$rss'
    ]) {
      final report = await source(xml, 'kein JSON').load(stock);
      expect(report.unavailable, hasLength(2));
      expect(report.level, isNull);
    }
  });

  test(
      'Recherche sendet nur Firmenname oder Symbol und verarbeitet keine Weiterleitungen',
      () async {
    final calls = <Uri>[];
    final news = StockNews(client: MockClient((request) async {
      calls.add(request.url);
      expect(request.url.scheme, 'https');
      expect(request.body, isEmpty);
      expect(request.followRedirects, isFalse);
      return http.Response('', 302,
          headers: {'location': 'https://example.org'});
    }));
    final report = await news
        .load(stock.copyWith(venueSymbols: {stock.defaultVenue: 'APC.DE'}));
    expect(calls, hasLength(2));
    expect(
        calls
            .firstWhere((u) => u.host == 'query1.finance.yahoo.com')
            .queryParameters['q'],
        'APC.DE');
    expect(
        calls
            .firstWhere((u) => u.host == 'news.google.com')
            .queryParameters['q'],
        contains('"apple"'));
    expect(calls.join(), isNot(contains(stock.isin)));
    expect(report.unavailable, hasLength(2));
    expect(report.level, isNull);
  });

  testWidgets('Depot fasst Zukäufe zusammen und fragt beim Aufbau nichts ab',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: DepotNewsEntry(instruments: [
      stock,
      stock,
      stock.copyWith(ticker: 'APC.DE'),
      null
    ]))));
    expect(find.textContaining('1 Aktie · Abruf'), findsOneWidget);
    expect(find.byType(NewsScreen), findsNothing);
  });

  testWidgets('Kleines Display, Quellenlink, Fallback und offline erneut laden',
      (tester) async {
    tester.view.physicalSize = const Size(340, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const bridge = MethodChannel('de.elliottvision/news_links');
    const translation = MethodChannel('de.elliottvision/news_translation');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    // The sample headline is German and needs no translation.
    messenger.setMockMethodCallHandler(translation, (call) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(translation, null));
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(bridge, (call) async {
      calls.add(call);
      return calls.length == 1;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(bridge, null));
    final api = _ScreenSource();
    await tester.pumpWidget(MaterialApp(
        home: MediaQuery.withClampedTextScaling(
      minScaleFactor: 1.3,
      child: NewsScreen(stocks: [stock], source: api),
    )));
    await tester.pumpAndSettle();
    expect(find.text('Genauer prüfen'), findsOneWidget);
    expect(find.textContaining('Handelsblatt ·'), findsOneWidget);
    expect(find.textContaining('Einordnung ·'), findsOneWidget);
    final open = find.text('Quelle über Google News öffnen');
    await tester.ensureVisible(open);
    await tester.pumpAndSettle();
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(calls.single.method, 'open');
    expect(calls.single.arguments, link);
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(find.text('Link kopieren'), findsOneWidget);
    ScaffoldMessenger.of(tester.element(open)).hideCurrentSnackBar();
    await tester.pumpAndSettle();
    api.offline = true;
    await tester.tap(find.byTooltip('Nachrichten aktualisieren'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 Aktie · Abruf unvollständig').hitTestable(),
        findsOneWidget);
    expect(
        find.textContaining('Keine verlässliche Einordnung'), findsOneWidget);
    expect(find.text('Aktuell keine wesentlichen Neuigkeiten'), findsNothing);
    expect(find.textContaining('Apple senkt'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
