import 'package:elliott_vision/src/demo_data.dart';
import 'package:elliott_vision/src/models.dart';
import 'package:elliott_vision/src/news_models.dart';
import 'package:elliott_vision/src/news_quality.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime.utc(2026, 12, 18, 14);
final apple = DemoMarketDataRepository().byId('aapl');

// Synthetic headlines only. No live sources, clock, or portfolio are needed.
NewsCandidate news(
  String title, {
  Duration age = const Duration(hours: 1),
  String? link,
  bool tagged = false,
  bool verified = true,
  String publisher = 'Testredaktion',
}) =>
    NewsCandidate(
      title: title,
      publisher: publisher,
      url: link == null ? Uri.https('example.org', '/$title') : Uri.parse(link),
      publishedAt: now.subtract(age),
      tickerMatched: tagged,
      verifiedPublisher: verified,
    );

void main() {
  test(
      'provider search uses the company name without quotes and legal suffixes',
      () {
    expect(newsSearchName(apple), 'apple');
    expect(newsSearchName(apple.copyWith(name: 'SAP SE')), 'sap');
    expect(
        newsSearchName(
            apple.copyWith(name: '"Deutsche Bank" Aktiengesellschaft')),
        'deutsche bank');
    expect(
        newsSearchName(apple.copyWith(name: 'The Example Group, Inc. Class A')),
        'example');
    expect(
        newsSearchName(apple.copyWith(name: 'NVIDIA Corporation')), 'nvidia');
  });

  test('requires a verified publisher, article link and time in the past week',
      () {
    const title = 'Apple gibt Geschäftszahlen bekannt';
    for (final item in [
      news(title, verified: false),
      news(title, publisher: ' '),
      news(title, link: 'http://example.org/a'),
      news(title, link: 'https://example.org@other.org/a'),
      news(title, link: 'https://example.org:8080/a'),
      news(title, link: 'https://example.org/'),
      news(title, link: 'file:///local'),
      news(title, link: '/a'),
      news(title, age: const Duration(days: 7, seconds: 1)),
      news(title, age: const Duration(seconds: -1)),
    ]) {
      expect(selectNews(apple, [item], now), isEmpty,
          reason: item.url.toString());
    }
    final old = news(title, age: const Duration(days: 7));
    final item = selectNews(apple, [old], now).single;
    expect(item.title, old.title);
    expect(item.url, old.url);
    expect(item.publisher, old.publisher);
    expect(item.publishedAt, old.publishedAt);
    expect(item.reason, isNotEmpty);
    expect(item.topic, isNotEmpty);
    expect(item.level, NewsLevel.review);
    expect(item.uncertain, isFalse);
  });

  test('a related ticker does not prove relevance or a corporate event', () {
    for (final title in [
      'NVIDIA reports earnings',
      'Pineapple revenue is up',
      'Apple farmers report net loss',
      'Apple-Aktie legt zu',
      'Apple Dividende – jetzt kaufen?',
      'New Apple price target after earnings',
      'Apple quarterly results • Sponsored',
      'Apple stock picks before the dividend',
      'Top 5 Aktien mit steigenden Gewinnen – Apple dabei',
      'Marktüberblick – Apple vor den Quartalszahlen',
    ]) {
      expect(selectNews(apple, [news(title, tagged: true)], now), isEmpty,
          reason: title);
    }
  });

  test('matches full names, exchange symbols, German possessives and brands',
      () {
    for (final (name, ticker, title) in [
      ('Apple Inc.', 'AAPL', 'Apples Quartalsumsatz geht zurück'),
      (
        'NVIDIA Corporation',
        'NVDA',
        'Nvidia secures a 5 billion dollar contract'
      ),
      ('Tesla, Inc.', 'TSLA', 'NASDAQ:TSLA announces share repurchase'),
      (
        'Deutsche Bank Aktiengesellschaft',
        'DBK.DE',
        'Deutsche Bank hebt Jahresprognose an'
      ),
      ('SAP SE', 'SAP.DE', 'SAP erhält Großauftrag'),
      ('Allianz SE', 'ALV.DE', 'Allianz erhöht Dividende'),
      ('Shell plc', 'SHEL.L', 'Shell reports quarterly results'),
      ('Bayer AG', 'BAYN.DE', 'Bayer erhält Zulassung'),
      ('Alphabet Inc.', 'GOOGL', 'Google fined in antitrust case'),
      ('Meta Platforms, Inc.', 'META', 'Meta posts quarterly results'),
      ('DroneShield Ltd.', 'DRO.AX', 'DroneShield erhält weiteren Auftrag'),
      ('Ford Motor Company', 'F', r'$F reports earnings'),
    ]) {
      final stock = apple.copyWith(name: name, ticker: ticker);
      expect(
          selectNews(stock, [news(title)], now).single.level, NewsLevel.review,
          reason: title);
    }
    expect(
        selectNews(apple, [news('AAPL reports earnings', tagged: true)], now),
        hasLength(1));
  });

  test('avoids look-alikes, common names and ambiguous stock symbols', () {
    for (final (name, ticker, title) in [
      (
        'Deutsche Bank AG',
        'DBK.DE',
        'Deutsche Telekom meldet Rekord bei Geschäftszahlen'
      ),
      ('Siemens AG', 'SIE.DE', 'Siemens Energy übernimmt Wettbewerber'),
      ('Bayer AG', 'BAYN.DE', 'Bayern verzeichnet Umsatzplus'),
      ('Allianz SE', 'ALV.DE', 'Neue Allianz meldet steigenden Umsatz'),
      ('Target Corporation', 'TGT', 'Manufacturer misses profit target'),
      ('Next plc', 'NXT.L', 'NEXT quarter revenue estimates'),
      ('ON Holding AG', 'ON', 'Focus ON quarterly results'),
      ('Ford Motor Company', 'F', 'F and G report earnings'),
      ('Caterpillar Inc.', 'CAT', 'CAT food sales rise'),
    ]) {
      final stock = apple.copyWith(name: name, ticker: ticker);
      expect(selectNews(stock, [news(title, tagged: true)], now), isEmpty,
          reason: title);
    }
  });

  test('only individual equities receive company news', () {
    for (final type in [AssetType.etf, AssetType.crypto]) {
      final instrument =
          Instrument.fromJson({...apple.toJson(), 'assetType': type.name});
      expect(selectNews(instrument, [news('Apple reports earnings')], now),
          isEmpty);
    }
  });

  test('recognizes compound nouns and intervening words in German reports', () {
    final siemens = apple.copyWith(name: 'Siemens AG', ticker: 'SIE.DE');
    final sap = apple.copyWith(name: 'SAP SE', ticker: 'SAP.DE');
    for (final (stock, title, topic, level, uncertain) in [
      (
        apple,
        'Neues Werk: Apple startet Fertigung von Testgeräten',
        'Strategie und Produkte',
        NewsLevel.watch,
        false
      ),
      (
        siemens,
        'Siemens soll über 200 Maschinen an einen Hersteller liefern',
        'Auftrag oder Zulassung',
        NewsLevel.watch,
        true
      ),
      (
        sap,
        'Konzernleitung streicht erneut 15.000 Stellen – Folgen für SAP?',
        'Management und Personal',
        NewsLevel.watch,
        true
      ),
      (
        sap,
        'Milliardenklage gegen SAP wegen eines Vertragsstreits',
        'Rechtsverfahren',
        NewsLevel.review,
        false
      ),
    ]) {
      final item =
          selectNews(stock, [news(title, age: const Duration(days: 2))], now)
              .single;
      expect(item.topic, topic, reason: title);
      expect(item.level, level, reason: title);
      expect(item.uncertain, uncertain, reason: title);
    }
  });

  test('questions, speculation and preliminary reports remain watch items', () {
    for (final title in [
      'Übernahme durch Apple?',
      'Laut Insidern plant Apple Übernahme',
      'Apple veröffentlicht vorläufige Geschäftszahlen',
      'Apple reportedly in talks about a merger',
      'Apple could raise its dividend',
    ]) {
      final item = selectNews(apple, [news(title)], now).single;
      expect(item.uncertain, isTrue, reason: title);
      expect(item.level, NewsLevel.watch);
      expect(item.reason, contains('prüfen'));
    }
    final strategy =
        selectNews(apple, [news('Apple startet Partnerschaft')], now).single;
    expect(strategy.level, NewsLevel.watch);
    expect(strategy.uncertain, isFalse);
  });

  test('deduplicates tracked links, syndication and translated announcements',
      () {
    final newest = news('Apple meldet Quartalszahlen',
        age: Duration.zero, link: 'https://example.org/x?id=41');
    final selected = selectNews(
        apple,
        [
          news('Apple posts Q3 results', publisher: 'Weitere Redaktion'),
          news('Apple meldet Quartalszahlen – Testagentur'),
          news('Apple erhält Großauftrag',
              link: 'https://example.org/x?utm_source=a&id=41#details'),
          newest,
          news('Apple erhöht Dividende', link: 'https://example.org/x?id=42'),
        ],
        now);
    expect(selected.map((item) => item.title),
        [newest.title, 'Apple erhöht Dividende']);
  });

  test('keeps three most relevant distinct stories, with recency as tiebreaker',
      () {
    final candidates = [
      news('Apple stellt neues Produkt vor', age: Duration.zero),
      news('Apple erhöht Dividende', age: const Duration(hours: 4)),
      news('Apple announces share buyback', age: const Duration(hours: 3)),
      news('Apple issues profit warning', age: const Duration(hours: 2)),
      news('Apple discloses data breach'),
    ];
    for (final input in [candidates, candidates.reversed]) {
      final selected = selectNews(apple, input, now);
      expect(selected.map((item) => item.title),
          candidates.reversed.take(3).map((item) => item.title));
      expect(selected.every((item) => item.level == NewsLevel.review), isTrue);
    }
  });
}
