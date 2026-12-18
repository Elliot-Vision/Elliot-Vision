import 'models.dart';
import 'news_models.dart';

/// Conservative headline filter for one issuer. Provider tags alone are not
/// evidence that a story is about the company (e.g. market round-ups).
List<NewsItem> selectNews(
  Instrument stock,
  Iterable<NewsCandidate> candidates,
  DateTime now,
) {
  if (stock.assetType != AssetType.stock) return const [];
  final issuer = _Issuer(stock);
  final ranked = <NewsItem>[];
  for (final story in candidates) {
    final age = now.difference(story.publishedAt);
    if (age.isNegative ||
        age > const Duration(days: 7) ||
        !story.verifiedPublisher ||
        story.publisher.trim().isEmpty ||
        !_articleLink(story.url) ||
        story.title.length > 420) {
      continue;
    }

    final words = _words(story.title);
    if (words.isEmpty ||
        _noise.hasMatch(words) ||
        !issuer.mentioned(story, words)) {
      continue;
    }
    final topic = _topics.where((e) => e.pattern.hasMatch(words)).firstOrNull;
    if (topic == null) continue;

    final uncertain = story.title.contains('?') || _uncertain.hasMatch(words);
    ranked.add(NewsItem(
      story,
      level: uncertain ? NewsLevel.watch : topic.level,
      topic: topic.label,
      uncertain: uncertain,
      reason: uncertain
          ? 'Die Überschrift lässt Details offen. Bitte in der Quelle prüfen.'
          : topic.reason,
    ));
  }

  ranked.sort((a, b) {
    if (a.level != b.level) return a.level == NewsLevel.review ? -1 : 1;
    final byTime = b.publishedAt.compareTo(a.publishedAt);
    if (byTime != 0) return byTime;
    if (a.tickerMatched != b.tickerMatched) return a.tickerMatched ? -1 : 1;
    return a.url.toString().compareTo(b.url.toString());
  });
  final result = <NewsItem>[];
  for (final item in ranked) {
    if (result.any((other) => _sameStory(item, other))) continue;
    result.add(item);
    if (result.length == 3) break;
  }
  return result;
}

bool _articleLink(Uri uri) =>
    uri.scheme == 'https' &&
    uri.host.contains('.') &&
    uri.userInfo.isEmpty &&
    uri.port == 443 &&
    uri.path.length > 1;

String _articleId(Uri uri) {
  final params = uri.query.split('&')
    ..removeWhere((part) {
      final key = part.split('=').first.toLowerCase();
      return key.startsWith('utm_') ||
          const {'guccounter', 'gclid', 'fbclid', 'ref', 'source'}
              .contains(key);
    })
    ..sort();
  return uri.replace(query: params.join('&'), fragment: '').toString();
}

bool _sameStory(NewsItem a, NewsItem b) {
  if (_articleId(a.url) == _articleId(b.url)) return true;
  final first = _words(a.title).split(' ').toSet();
  final second = _words(b.title).split(' ').toSet();
  // Catch syndication, including a different preamble or publisher suffix.
  final common = first.intersection(second).length;
  if (common >= first.union(second).length * .75) return true;
  // Different language or wording for the same topic. Show only its best
  // representative in a two-day window, not several independent confirmations.
  return a.topic == b.topic &&
      _singleEventTopics.contains(a.topic) &&
      a.publishedAt.difference(b.publishedAt).abs() <= const Duration(days: 2);
}

// Two different legal cases or product releases can occur on the same day.
// Group by time alone only for normally infrequent company-wide announcements.
const _singleEventTopics = {
  'Zahlungsfähigkeit',
  'Geschäftsausblick',
  'Geschäftszahlen',
  'Dividende',
  'Aktienrückkauf',
  'Kapitalerhöhung',
};

final _separator = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

String _words(String text) =>
    text.toLowerCase().replaceAll(_separator, ' ').trim();

final _legalSuffix = RegExp(
  r'(?: (?:incorporated|inc|corp|corporation|plc|limited|ltd|llc|ag|se|'
  r'kgaa|co|company|s a|sa|n v|nv|holdings?|group|class [a-z]|com|'
  r'aktiengesellschaft|s p a|s e|p l c|o y j|oyj|ab|as|'
  r'common stock|ordinary shares|registered shares|adr))+$',
);

/// Search terms for the provider and the matching rule use the same issuer.
String newsSearchName(Instrument stock) => _words(stock.name)
    .replaceFirst(_legalSuffix, '')
    .replaceFirst(RegExp(r'^the '), '');

class _Issuer {
  _Issuer(Instrument stock)
      : name = newsSearchName(stock),
        ticker = stock.ticker.split('.').first.toUpperCase();

  final String name;
  final String ticker;

  bool mentioned(NewsCandidate story, String words) {
    final headline = ' $words ';
    // Neither an isolated short ticker nor the first word of a multiword
    // name (e.g. Deutsche Bank vs. Deutsche Telekom) identifies an issuer.
    if (ticker.isNotEmpty &&
        story.title.contains(RegExp(
          r'(?:\$|\b(?:NASDAQ|NYSE|XETRA):\s*)' + RegExp.escape(ticker) + r'\b',
        ))) {
      return true;
    }
    final tickerInTitle = ticker.length >= 3 &&
        RegExp(r'^[A-Z][A-Z0-9]+$').hasMatch(ticker) &&
        RegExp('\\b${RegExp.escape(ticker)}\\b').hasMatch(story.title);
    if (tickerInTitle &&
        story.tickerMatched &&
        !_commonNames.contains(ticker.toLowerCase())) {
      return true;
    }
    if (name.length < 3) return false;
    if (name == 'siemens' &&
        RegExp(r'\bsiemens (energy|healthineers)\b').hasMatch(words)) {
      return false;
    }
    if (name == 'apple' &&
        RegExp(r'\bapple (juice|farmers?|harvest|crop|orchards?|growers?)\b')
            .hasMatch(words)) {
      return false;
    }
    final brand = switch (name) {
      'meta platforms' => 'meta',
      'alphabet' => 'google',
      'bayerische motoren werke' => 'bmw',
      'international business machines' => 'ibm',
      _ => name,
    };
    bool containsName(String term) =>
        headline.contains(' $term ') ||
        term.length >= 4 && headline.contains(' ${term}s ');
    if (!containsName(name) && !containsName(brand)) {
      return false;
    }
    if (_commonNames.contains(name)) {
      // Avoid interpreting terms such as "profit target" or "neue Allianz"
      // as corporate news merely because of a provider tag.
      return headline.contains(' $name inc ') ||
          headline.contains(' $name ag ') ||
          headline.contains(' $name plc ') ||
          headline.contains(' $name aktie ') ||
          words.startsWith('$name ') &&
              _companyAction.hasMatch(words.substring(name.length + 1));
    }
    if (name.length == 3) {
      return tickerInTitle ||
          story.tickerMatched ||
          headline.contains(' $name ag ');
    }
    return true;
  }
}

const _commonNames = {
  'all',
  'now',
  'one',
  'arm',
  'cat',
  'real',
  'target',
  'block',
  'gap',
  'next',
  'orange',
  'united',
  'total',
  'unity',
  'square',
  'shell',
  'allianz',
  'e on',
  'for',
  'are',
  'can',
  'new',
  'has',
  'the',
  'low',
  'stock',
  'net',
  'open',
};

final _companyAction = RegExp(
  r'^(?:meldet|veröffentlicht|erhöht|senkt|übernimmt|streicht|kauft|'
  r'reports|raises|cuts|acquires|announces|files|posts|q[1-4])\b',
);

final _noise = RegExp(
  r'\b(aktientipps?|kursziel\w*|kursprognose\w*|kaufempfehlung\w*|jetzt (kaufen|verkaufen)|'
  r'kaufen oder verkaufen|beste[nr]? aktien|top \d+|top aktien|'
  r'kaufchance|kursexplosion|geheimtipp|musterdepot|marktüberblick|'
  r'price targets?|stock picks?|price (predictions?|forecasts?)|buy now|buy or sell|'
  r'why (buy|sell)|earnings calendar|analyst\w* (sagt|rät|empfiehlt|predicts)|'
  r'stocks? to (buy|sell|watch)|should you|best \w+ stocks|'
  r'will make you rich|sponsored|advertisement|anzeige|werbung)\b',
);

final _uncertain = RegExp(
  r'\b(gerücht\w*|soll(?:en|te)?|möglich\w*|laut (insidern|kreisen)|'
  r'insider\w*|spekul\w*|erwägt|könnt\w*|angeblich|offenbar|verhandel\w*|'
  r'plant|prüft|erwartet|voraussichtlich|vorläufig\w*|droht|'
  r'may(?! \d)|might|could|rumou?rs?|reportedly|alleged\w*|sources|in talks|'
  r'considers?|considering|weighs?|plans? to|potential|expected|preview|'
  r'preliminary|likely|unconfirmed)\b',
);

class _Topic {
  _Topic(String expression, this.label, this.reason,
      {this.level = NewsLevel.review})
      // Match the spaces inserted by _words. RegExp word boundaries do not
      // recognize an initial umlaut in e.g. "Übernahme".
      : pattern = RegExp('(?:^| )(?:$expression)(?= |\$)');

  final RegExp pattern;
  final String label;
  final String reason;
  final NewsLevel level;
}

// First matching topic wins. These labels describe the story's subject,
// never a buy/sell signal or an independently verified financial conclusion.
final _topics = [
  _Topic(
    r'insolvenz\w*|zahlungsunfähig\w*|bankruptcy|chapter 11|insolvency',
    'Zahlungsfähigkeit',
    'Die Meldung betrifft die Finanzierung des laufenden Geschäfts.',
  ),
  _Topic(
    r'gewinnwarnung\w*|umsatzwarnung\w*|(?:jahres|gewinn|umsatz|ergebnis)?prognose\w*|jahresausblick|'
        r'profit warning|guidance|earnings outlook|revenue forecast',
    'Geschäftsausblick',
    'Neue Erwartungen können die bisherigen Geschäftsziele verändern.',
  ),
  _Topic(
    r'übernahme\w*|übernimmt|fusion\w*|zukauf|akquisition\w*|abspaltung|'
        r'acquires?|acquisition\w*|merg(?:e|es|er|ers)|buyout|takeover|spin off',
    'Übernahme oder Fusion',
    'Das Geschäft kann die Konzernstruktur und den Finanzbedarf verändern.',
  ),
  _Topic(
    r'quartals\S*|geschäftszahlen|jahresergebnis|halbjahres\S*|bilanz\S*|'
        r'umsatz\S*|umsätze|gewinn(?:e|rückgang|anstieg|sprung|einbruch)?|ebitda?|'
        r'earnings|quarterly results|(?:q[1-4]|annual|year) results|'
        r'revenue\w*|profits?|net income|net loss|sales (?:rise|fall|drop|grow)\w*',
    'Geschäftszahlen',
    'Die Zahlen geben Hinweise auf die Geschäftsentwicklung.',
  ),
  _Topic(
    r'kapitalerhöhung\w*|capital increase|stock offering',
    'Kapitalerhöhung',
    'Neue Aktien können den Anteil bestehender Aktionäre verwässern.',
  ),
  _Topic(
    r'aktienrückkauf\w*|buybacks?|share repurchase\w*',
    'Aktienrückkauf',
    'Der Rückkauf kann die Zahl der umlaufenden Aktien verändern.',
  ),
  _Topic(
    r'dividende\w*|dividends?',
    'Dividende',
    'Die Meldung betrifft Ausschüttungen an Aktionäre.',
  ),
  _Topic(
    r'kartell\w*|ermittlung\w*|bußgeld\w*|strafe\w*|verurteilt|'
        r'(?:millionen|milliarden|sammel|patent|schadens?ersatz)?klage\w*|verklagt|'
        r'antitrust|investigation\w*|fined|fines?|lawsuits?|sues|sued|settlement',
    'Rechtsverfahren',
    'Der Ausgang kann finanzielle oder rechtliche Folgen haben.',
  ),
  _Topic(
    r'rückruf\w*|cyberangriff\w*|datenleck|recalls?|data breach|cyberattack',
    'Betriebsrisiken',
    'Mögliche Kosten und operative Folgen verdienen Aufmerksamkeit.',
  ),
  _Topic(
    r'großauftrag|großaufträge|auftragseingang|zuschlag|zulassung\w*|'
        r'(?:erhält|gewinnt|sichert sich) (?:\w+ ){0,4}(?:auftrag|aufträge)|'
        r'(?:soll|wird|darf) (?:\S+ ){0,3}\d+ (?:\S+ ){1,8}liefern|'
        r'(?:wins?|secures?) (?:\w+ ){0,6}(?:contract|order)|fda approval',
    'Auftrag oder Zulassung',
    'Umfang, Bedingungen und Laufzeit bestimmen die wirtschaftliche Bedeutung.',
  ),
  _Topic(
    r'personalabbau|stellenabbau|entlassung\w*|restrukturierung|'
        r'(?:streicht|baut) (?:\S+ ){0,6}(?:stellen|jobs|arbeitsplätze)|'
        r'vorstand\w*|chefwechsel|ceo|cfo|layoffs?|job cuts|restructuring',
    'Management und Personal',
    'Veränderungen im Unternehmen können die Umsetzung der Strategie betreffen.',
    level: NewsLevel.watch,
  ),
  _Topic(
    r'kooperation\w*|partnerschaft\w*|investiert|investition\w*|'
        r'(?:produktions|fertigungs)start|markteinführung|stellt \w+ (?:\w+ ){0,3}vor|'
        r'(?:startet|beginnt|erweitert|verlagert) (?:\S+ ){0,3}(?:fertigung|produktion)|'
        r'partnership\w*|partners with|invests|launches|unveils|new factory',
    'Strategie und Produkte',
    'Wie stark sich dies auf das Geschäft auswirkt, bleibt abzuwarten.',
    level: NewsLevel.watch,
  ),
];
