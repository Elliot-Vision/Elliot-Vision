import 'dart:async';

import 'package:elliott_vision/src/demo_data.dart';
import 'package:elliott_vision/src/models.dart';
import 'package:elliott_vision/src/news_models.dart';
import 'package:elliott_vision/src/news_screen.dart';
import 'package:elliott_vision/src/news_translation.dart';
import 'package:elliott_vision/src/stock_news.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _bridge = MethodChannel('de.elliottvision/news_translation');
const _english = 'Apple may raise guidance by 2.5%';
const _german = 'Apple könnte die Prognose um 2,5 % erhöhen';

NewsItem _news(String title, {bool uncertain = false}) => NewsItem(
      NewsCandidate(
        title: title,
        publisher: 'Reuters',
        url: Uri.parse('https://www.reuters.com/example'),
        publishedAt: DateTime.utc(2026, 12, 19, 9),
        tickerMatched: true,
        verifiedPublisher: true,
      ),
      topic: 'Geschäftsausblick',
      level: uncertain ? NewsLevel.watch : NewsLevel.review,
      reason: 'Einschätzung anhand der Überschrift.',
      uncertain: uncertain,
    );

class _Source implements StockNews {
  NewsItem item = _news(_english, uncertain: true);

  @override
  Future<NewsReport> load(Instrument stock) async =>
      NewsReport([item], const []);

  @override
  void close() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(_bridge, null));

  test('Übersetzung erhält nur die Überschrift, keine Depot- oder Artikeldaten',
      () async {
    final story = _news('Apple revenue rises by \$1,250.5 million');
    messenger.setMockMethodCallHandler(_bridge, (call) async {
      expect(call.method, 'translate');
      expect(call.arguments, story.title);
      return 'Apples Umsatz steigt um 1.250,5 Millionen US-Dollar';
    });
    final result = await NewsTranslation.forArticle(story);
    expect(result.german, contains('1.250,5 Millionen US-Dollar'));
    expect(result.notice, isNull);
    messenger.setMockMethodCallHandler(
        _bridge, (call) async => 'Apple investiert 2,5 Milliarden US-Dollar');
    final abbreviated =
        await NewsTranslation.forArticle(_news('Apple invests \$2.5B'));
    expect(abbreviated.german, contains('Milliarden'));
  });

  test(
      'Zahlen, Vorzeichen, Währung, Richtung, Verneinung und Unsicherheit schützen',
      () async {
    for (final (source, candidate) in [
      (
        'Apple acquires a firm for \$5 billion',
        'Apple kauft eine Firma für 5 Billionen Dollar'
      ),
      ('Apple revenue rises by 4%', 'Apples Umsatz steigt um 5 %'),
      ('Apple invests \$5B', 'Apple investiert 5 Dollar'),
      ('Apple revenue rises by 4%', 'Apples Umsatz sinkt um 4 %'),
      ('Apple profit -4%', 'Apple-Gewinn +4 %'),
      ('Apple profit up by \$100', 'Apples Gewinn steigt um 100 Euro'),
      ('Apple will not pay dividend', 'Apple wird Dividende zahlen'),
      ('Apple dismisses 1,000 employees', 'Apple entlässt 1,000 Mitarbeiter'),
      ('Apple revenue falls by 3%', 'Apples Umsatz steigt um 3 Prozent'),
      (_english, 'Apple erhöht die Prognose um 2,5 %'),
      (_english, _english),
      (_english, ''),
    ]) {
      messenger.setMockMethodCallHandler(_bridge, (call) async => candidate);
      final result = await NewsTranslation.forArticle(
          _news(source, uncertain: source == _english));
      expect(result.german, isNull, reason: candidate);
      expect(result.notice, contains('Original'), reason: candidate);
    }
  });

  test('Deutsch bleibt unverändert. Ohne Modell bleibt das Original nutzbar.',
      () async {
    messenger.setMockMethodCallHandler(_bridge, (call) async => null);
    final original = await NewsTranslation.forArticle(_news(_german));
    expect(original.german, isNull);
    expect(original.notice, isNull);
    messenger.setMockMethodCallHandler(
        _bridge, (call) async => throw PlatformException(code: 'unavailable'));
    final offline = await NewsTranslation.forArticle(_news(_english));
    expect(offline.notice, contains('WLAN'));
    expect(offline.german, isNull);
    expect(explainNewsTerm('EPS down'), contains('Gewinn je Aktie'));
    expect(explainNewsTerm('Q2 EBITDA'), contains('Abschreibungen'));
    expect(explainNewsTerm('Apple erhält Auftrag'), isNull);
  });

  testWidgets('Kleines Display mit Übersetzung, Original, Quelle und Hinweisen',
      (tester) async {
    tester.view.physicalSize = const Size(320, 680);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    var calls = 0;
    messenger.setMockMethodCallHandler(_bridge, (call) async {
      calls++;
      return _german;
    });
    await tester.pumpWidget(MaterialApp(
        home: MediaQuery.withClampedTextScaling(
      minScaleFactor: 1.35,
      child: NewsScreen(
          stocks: [DemoMarketDataRepository().byId('aapl')], source: _Source()),
    )));
    await tester.pumpAndSettle();
    expect(find.text(_german), findsOneWidget);
    expect(find.text(_english), findsNothing);
    expect(find.textContaining('Unsicher ·'), findsOneWidget);
    expect(find.textContaining('Mit „Guidance“'), findsOneWidget);
    expect(find.text('Quelle öffnen'), findsOneWidget);
    final toggle = find.text('Original anzeigen');
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.text(_english), findsOneWidget);
    expect(find.text(_german), findsOneWidget);
    expect(calls, 1);
    final info = find.byTooltip('Über die Übersetzung');
    await tester.ensureVisible(info);
    await tester.pumpAndSettle();
    await tester.tap(info);
    await tester.pumpAndSettle();
    expect(find.text('Automatische Übersetzung'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Verspätete Übersetzung überschreibt nach dem Aktualisieren keine neue Meldung',
      (tester) async {
    final pending = Completer<String?>();
    messenger.setMockMethodCallHandler(_bridge,
        (call) async => call.arguments == _english ? pending.future : null);
    final source = _Source();
    await tester.pumpWidget(MaterialApp(
        home: NewsScreen(
            stocks: [DemoMarketDataRepository().byId('aapl')],
            source: source)));
    await tester.pumpAndSettle();
    expect(find.text(_english), findsOneWidget);
    source.item = _news('Apple meldet Quartalszahlen');
    await tester.tap(find.byTooltip('Nachrichten aktualisieren'));
    await tester.pumpAndSettle();
    pending.complete(_german);
    await tester.pumpAndSettle();
    expect(find.text('Apple meldet Quartalszahlen'), findsOneWidget);
    expect(find.text(_german), findsNothing);
  });
}
