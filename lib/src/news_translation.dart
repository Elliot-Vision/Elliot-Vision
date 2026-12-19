import 'dart:async';

import 'package:flutter/services.dart';

import 'news_models.dart';

/// Only the public headline crosses the Android bridge. The app always keeps
/// the publisher's original for comparison and for ranking and deduplication.
class NewsTranslation {
  const NewsTranslation._({this.german, this.notice});

  final String? german;
  final String? notice;

  static const _bridge = MethodChannel('de.elliottvision/news_translation');
  static const _original = NewsTranslation._();
  static const _offline = NewsTranslation._(
    notice: 'Original · Übersetzung derzeit nicht verfügbar. '
        'Für das Sprachmodell wird WLAN benötigt.',
  );

  static Future<NewsTranslation> forArticle(NewsItem item) async {
    try {
      final result = await _bridge
          .invokeMethod<String>('translate', item.title)
          .timeout(const Duration(seconds: 45));
      if (result == null) return _original; // No English detected.
      final translated = result.trim();
      if (!_consistent(item, translated)) {
        return const NewsTranslation._(
          notice: 'Original · Die Übersetzung war nicht eindeutig.',
        );
      }
      return NewsTranslation._(german: translated);
    } on PlatformException {
      return _offline;
    } on TimeoutException {
      return _offline;
    } on MissingPluginException {
      // The app also supports builds without the native Android plugin.
      return _original;
    }
  }
}

final _numbers = RegExp(r'[+\-−]?\d+(?:[.,]\d+)*');

/// Accept locale-specific notation only when both sides agree on magnitude,
/// sign and order. Do not silently interpret an English decimal as thousands.
String _figures(String text, {required bool german}) {
  final group = german ? '.' : ',';
  final decimal = german ? ',' : '.';
  final format = german
      ? RegExp(r'^[+-]?(?:\d{1,3}(?:\.\d{3})+|\d+)(?:,\d+)?$')
      : RegExp(r'^[+-]?(?:\d{1,3}(?:,\d{3})+|\d+)(?:\.\d+)?$');
  return _numbers.allMatches(text).map((match) {
    final raw = match.group(0)!.replaceAll('−', '-');
    if (!format.hasMatch(raw)) return german ? 'invalid-de' : 'invalid-en';
    return raw.replaceAll(group, '').replaceAll(decimal, '.');
  }).join('|');
}

// These are conservative consistency checks, not a proof of accuracy.
final _quantities = [
  (RegExp(r'%|\bpercent\b'), RegExp(r'%|\bprozent\b')),
  (RegExp(r'\$|\busd\b|\bdollars?\b'), RegExp(r'\$|\busd\b|\bdollar\b')),
  (RegExp(r'€|\beuros?\b|\beur\b'), RegExp(r'€|\beuros?\b|\beur\b')),
  (RegExp(r'£|\bgbp\b'), RegExp(r'£|\bgbp\b|\bpfund\b')),
  (RegExp(r'\btrillions?\b|\d\s?tn?\b'), RegExp(r'\bbillion(?:en)?\b')),
  (RegExp(r'\bbillions?\b|\d\s?bn?\b'), RegExp(r'\bmilliarden?\b|\bmrd\b')),
  (RegExp(r'\bmillions?\b|\d\s?mn?\b'), RegExp(r'\bmillion(?:en)?\b|\bmio\b')),
];

final _tentative = RegExp(
  r'gerücht|möglich|soll\b|sollen\b|sollte|kann\b|könn|dürft|angeblich|'
  r'laut\b|zufolge|offenbar|vermut|erwäg|plant|planen|prüft|erwart|'
  r'voraussichtlich|vorläufig|droht|gespräch|verhandel|spekul|'
  r'wahrscheinlich|potenziell|unbestätigt|vorschau|berichten zufolge|quellen|\?',
);

bool _consistent(NewsItem item, String translated) {
  final en = item.title.toLowerCase();
  final de = translated.toLowerCase();
  if (de.isEmpty ||
      translated.length > 840 ||
      en == de ||
      _figures(en, german: false) != _figures(de, german: true) ||
      (item.uncertain && !_tentative.hasMatch(de)) ||
      (en.contains('?') != de.contains('?'))) {
    return false;
  }
  for (final (source, target) in _quantities) {
    if (source.allMatches(en).length != target.allMatches(de).length) {
      return false;
    }
  }
  final negative = RegExp(r"\b(?:not|no|never|without|cannot)\b|n['’]t\b");
  final negation = RegExp(r'\b(?:nicht|nie|ohne|kein\w*)\b');
  if (negative.hasMatch(en) != negation.hasMatch(de)) return false;
  final up = RegExp(
      r'\b(?:rise[sn]?|rose|rising|raise[sd]?|grew|grow[sn]?|increase[sd]?)\b');
  final down = RegExp(
      r'\b(?:decline[sd]?|fall[sen]*|fell|drop(?:s|ped)?|cuts?|lower[sed]*)\b');
  if (up.hasMatch(en) &&
      RegExp(r'\b(?:sinkt|senkt|fällt|sank|gesunken|rückgang)\b')
          .hasMatch(de)) {
    return false;
  }
  if (down.hasMatch(en) &&
      RegExp(r'\b(?:steigt|stieg|erhöht|gestiegen|wächst|anstieg)\b')
          .hasMatch(de)) {
    return false;
  }
  return true;
}

final _terms = {
  RegExp(r'\beps\b|earnings per share'): 'EPS bezeichnet den Gewinn je Aktie.',
  RegExp(r'\bebitda\b'):
      'EBITDA ist das Ergebnis vor Zinsen, Steuern und Abschreibungen.',
  RegExp(r'\bebit\b'): 'EBIT ist das Ergebnis vor Zinsen und Steuern.',
  RegExp(r'\bguidance\b'):
      'Mit „Guidance“ ist die Prognose des Unternehmens gemeint.',
  RegExp(r'\bbuybacks?\b|share repurchase'):
      'Bei einem Rückkauf erwirbt das Unternehmen eigene Aktien.',
  RegExp(r'\bceo\b'): 'Der CEO leitet das Unternehmen.',
  RegExp(r'\bcfo\b'): 'Der CFO verantwortet die Finanzen des Unternehmens.',
  RegExp(r'\byoy\b|year.over.year'):
      'Der Vergleich bezieht sich auf den gleichen Zeitraum im Vorjahr.',
};

String? explainNewsTerm(String title) {
  final text = title.toLowerCase();
  for (final entry in _terms.entries) {
    if (entry.key.hasMatch(text)) return entry.value;
  }
  return null;
}
