import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:xml/xml.dart';

import 'models.dart';
import 'news_models.dart';
import 'news_quality.dart';

class NewsReport {
  const NewsReport(this.items, this.unavailable);

  final List<NewsItem> items;
  final List<String> unavailable;

  // A failure is never interpreted as an all-clear.
  NewsLevel? get level => items.isNotEmpty
      ? items.first.level
      : unavailable.isEmpty
          ? NewsLevel.quiet
          : null;
}

// Match the source URL supplied by Google, never a suffix in the headline.
// Accept only the listed editorial hosts and their www aliases.
const _publishers = {
  'handelsblatt.com': 'Handelsblatt',
  'tagesschau.de': 'tagesschau.de',
  'manager-magazin.de': 'manager magazin',
  'faz.net': 'FAZ',
  'wiwo.de': 'WirtschaftsWoche',
  'reuters.com': 'Reuters',
  'zdfheute.de': 'ZDFheute',
  'boersen-zeitung.de': 'Börsen-Zeitung',
  'sueddeutsche.de': 'Süddeutsche Zeitung',
  'spiegel.de': 'DER SPIEGEL',
  'n-tv.de': 'ntv',
  'heise.de': 'heise online',
  'cnbc.com': 'CNBC',
  'bloomberg.com': 'Bloomberg',
  'apnews.com': 'Associated Press',
};

const _syndicated = {
  'Reuters',
  'Bloomberg',
  'Associated Press',
  'AP Finance',
  'CNBC',
  'Yahoo Finance',
  'Yahoo Finanzen',
  'dpa',
  'dpa-AFX',
  'Dow Jones Newswires',
};

Uri? _secure(String? value) {
  if (value == null || value.length > 4096) return null;
  final uri = Uri.tryParse(value);
  return uri != null &&
          uri.scheme == 'https' &&
          uri.host.isNotEmpty &&
          uri.userInfo.isEmpty &&
          uri.port == 443
      ? uri
      : null;
}

String? _publisher(Uri link) =>
    _publishers[link.host.replaceFirst(RegExp(r'^www\.'), '')];

class StockNews {
  StockNews({http.Client? client, DateTime Function()? clock})
      : _client = client ?? http.Client(),
        _clock = clock ?? DateTime.now;
  final http.Client _client;
  final DateTime Function() _clock;

  void close() => _client.close();

  Future<NewsReport> load(Instrument stock) async {
    if (stock.assetType != AssetType.stock) {
      throw ArgumentError('Die Nachrichtensuche ist nur für Aktien verfügbar.');
    }
    final failed = <String>[];
    Future<List<NewsCandidate>> fetch(
      String provider,
      Future<List<NewsCandidate>> Function() read,
    ) async {
      try {
        return await read().timeout(const Duration(seconds: 12));
      } on Exception {
        failed.add(provider);
        return [];
      }
    }

    final groups = await Future.wait([
      fetch('Google News', () => _google(stock)),
      fetch('Yahoo Finance', () => _yahoo(stock)),
    ]);
    return NewsReport(
      selectNews(stock, groups.expand((items) => items), _clock()),
      failed..sort(),
    );
  }

  Future<String> _read(Uri uri) async {
    const limit = 1500000;
    final request = http.Request('GET', uri)..followRedirects = false;
    request.headers['User-Agent'] =
        'ElliottVision/0.6.0 (Android; personal beta)';
    final response = await _client.send(request);
    if (response.statusCode != 200 || (response.contentLength ?? 0) > limit) {
      await response.stream.listen(null).cancel();
      throw const FormatException('Feed nicht verfügbar');
    }
    final bytes = <int>[];
    await for (final part
        in response.stream.timeout(const Duration(seconds: 10))) {
      if (bytes.length + part.length > limit) {
        throw const FormatException('Feed zu groß');
      }
      bytes.addAll(part);
    }
    return utf8.decode(bytes);
  }

  Future<List<NewsCandidate>> _google(Instrument stock) async {
    final name = newsSearchName(stock);
    if (name.length < 2 || name.length > 120) {
      throw const FormatException('Firmenname nicht eindeutig');
    }
    final sites =
        _publishers.keys.take(12).map((site) => 'site:$site').join(' OR ');
    final raw = await _read(Uri.https('news.google.com', '/rss/search', {
      'q': 'when:7d intitle:"$name" ($sites)',
      'hl': 'de',
      'gl': 'DE',
      'ceid': 'DE:de',
    }));
    if (raw.contains('<!DOCTYPE') || raw.contains('<!ENTITY')) {
      throw const FormatException('Ungültiger Feed');
    }
    final root = XmlDocument.parse(raw).rootElement;
    final channel = root.getElement('channel');
    if (root.name.local != 'rss' || channel == null) {
      throw const FormatException('Kein RSS-Kanal');
    }
    final stories = <NewsCandidate>[];
    var malformed = 0;
    for (final item in channel.findElements('item').take(100)) {
      final source = item.getElement('source');
      final outlet = _secure(source?.getAttribute('url'));
      final url = _secure(item.getElement('link')?.innerText.trim());
      var title = item.getElement('title')?.innerText.trim() ?? '';
      if (outlet == null ||
          url == null ||
          url.host != 'news.google.com' ||
          !url.path.startsWith('/rss/articles/') ||
          title.isEmpty) {
        malformed++;
        continue;
      }
      final publisher = _publisher(outlet);
      if (publisher == null) continue;
      final suffix = ' - ${source!.innerText.trim()}';
      if (title.endsWith(suffix)) {
        title = title.substring(0, title.length - suffix.length).trim();
      }
      try {
        stories.add(NewsCandidate(
          title: title,
          publisher: publisher,
          url: url,
          publishedAt:
              parseHttpDate(item.getElement('pubDate')?.innerText.trim() ?? ''),
          verifiedPublisher: true,
          tickerMatched: false,
        ));
      } on FormatException {
        malformed++;
      }
    }
    if (malformed > 0 && stories.isEmpty) {
      throw const FormatException('Keine lesbaren Meldungen');
    }
    return stories;
  }

  Future<List<NewsCandidate>> _yahoo(Instrument stock) async {
    final symbol = stock.selectedSymbol.trim().toUpperCase();
    if (!RegExp(r'^[A-Z0-9._-]{1,32}$').hasMatch(symbol)) {
      throw const FormatException('Ungültiges Symbol');
    }
    final raw = await _read(
        Uri.https('query1.finance.yahoo.com', '/v1/finance/search', {
      'q': symbol,
      'quotesCount': '0',
      'newsCount': '20',
    }));
    final data = jsonDecode(raw);
    if (data is! Map || data['news'] is! List || data['error'] != null) {
      throw const FormatException('Ungültige Meldungen');
    }
    final stories = <NewsCandidate>[];
    var malformed = 0;
    for (final item in (data['news'] as List).take(20)) {
      if (item is! Map ||
          item['title'] is! String ||
          item['publisher'] is! String ||
          item['link'] is! String ||
          item['relatedTickers'] is! List ||
          item['providerPublishTime'] is! int) {
        malformed++;
        continue;
      }
      if (!(item['relatedTickers'] as List).contains(symbol)) continue;
      final publisher = (item['publisher'] as String).trim();
      final url = _secure(item['link']);
      final seconds = item['providerPublishTime'] as int;
      if (url == null || seconds < 1 || seconds > 9999999999) {
        malformed++;
        continue;
      }
      final hosted = const {
            'finance.yahoo.com',
            'de.finance.yahoo.com',
            'uk.finance.yahoo.com',
            'ca.finance.yahoo.com'
          }.contains(url.host) &&
          url.path.endsWith('.html') &&
          _syndicated.contains(publisher);
      if (!hosted && _publisher(url) != publisher) continue;
      stories.add(NewsCandidate(
        title: (item['title'] as String).trim(),
        publisher: publisher,
        url: url,
        publishedAt:
            DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true),
        verifiedPublisher: true,
        tickerMatched: true,
      ));
    }
    if (malformed > 0 && stories.isEmpty) {
      throw const FormatException('Keine lesbaren Meldungen');
    }
    return stories;
  }
}
