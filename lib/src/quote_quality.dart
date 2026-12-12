import 'models.dart';

/// Re-evaluated at the time of use. A saved assessment would age silently.
class QuoteQuality {
  const QuoteQuality(this.label, this.reason, {this.allowsAlerts = false});

  final String label;
  final String reason;
  final bool allowsAlerts;
}

String _ageText(Duration age) {
  if (age.inDays > 0) return '${age.inDays} T. ${age.inHours % 24} Std. alt';
  if (age.inHours > 0) {
    return '${age.inHours} Std. ${age.inMinutes % 60} Min. alt';
  }
  if (age.inMinutes > 0) return '${age.inMinutes} Min. alt';
  return 'unter 1 Min. alt';
}

QuoteQuality assessQuote(Instrument instrument, DateTime now) {
  final info = instrument.quoteInfo;
  final fetchedAt = info.fetchedAt;
  final timestamp = instrument.dataTimestamp;
  final age = now.difference(timestamp);
  if (info.origin == QuoteOrigin.unknown || fetchedAt == null) {
    return const QuoteQuality(
      'Ungeprüfter Datenstand',
      'Lokale, ältere oder simulierte Daten. Für Hinweise ist ein neuer Kursabruf erforderlich.',
    );
  }
  if (age.isNegative ||
      fetchedAt.isAfter(now) ||
      timestamp.isAfter(fetchedAt)) {
    return const QuoteQuality(
      'Zeitangaben widersprüchlich',
      'Kurszeit, Abrufzeit und Gerätezeit passen nicht zusammen.',
    );
  }
  final ageText = _ageText(age);
  if (!instrument.isLive) {
    return QuoteQuality('Gespeichert · $ageText',
        'Ein neuer Abruf muss den Kurs für Hinweise bestätigen.');
  }
  if (info.origin == QuoteOrigin.yahooClose) {
    return QuoteQuality('Chartwert · $ageText',
        'Ein datierter Schlusskurs ersetzt die fehlende aktuelle Kursangabe.');
  }
  if (!instrument.euroPrice.isFinite ||
      instrument.euroPrice <= 0 ||
      !instrument.fxRate.isFinite ||
      instrument.fxRate <= 0 ||
      instrument.historyEuro.length < 2 ||
      instrument.historyEuro.any((price) => !price.isFinite || price <= 0) ||
      (instrument.historyTimestamps.isNotEmpty &&
          instrument.historyTimestamps.last.isAfter(timestamp))) {
    return QuoteQuality('Inkonsistent · $ageText',
        'Kurs, Umrechnung oder Zeitreihe sind unplausibel.');
  }
  final crypto = instrument.assetType == AssetType.crypto;
  if (!crypto) {
    final open = info.marketOpen;
    final close = info.marketClose;
    if (open == null || close == null || !open.isBefore(close)) {
      return QuoteQuality('Handelszeit unbekannt · $ageText',
          'Der Anbieter liefert kein gültiges reguläres Handelsfenster.');
    }
    if (now.isBefore(open) || !now.isBefore(close)) {
      return QuoteQuality('Außerhalb der Handelszeit · $ageText',
          'Die aktuelle Uhrzeit liegt außerhalb der gemeldeten Sitzung.');
    }
    if (timestamp.isBefore(open)) {
      return QuoteQuality('Vor der Sitzung · $ageText',
          'Für die aktuelle Sitzung liegt noch kein Kurs vor.');
    }
  }
  // App policy, independent of candle interval and provider delay metadata.
  final limit = crypto ? 5 : 20;
  if (age > Duration(minutes: limit)) {
    return QuoteQuality('Veraltet · $ageText',
        'Das Kursalter überschreitet die Grenze von $limit Minuten.');
  }
  if (instrument.originalCurrency != 'EUR') {
    final fx = info.fxTimestamp;
    if (fx == null ||
        fx.isAfter(now) ||
        now.difference(fx) > const Duration(minutes: 30)) {
      return QuoteQuality('Umrechnung unsicher · $ageText',
          'Der Wechselkurs ist undatiert, liegt in der Zukunft oder ist älter als 30 Minuten.');
    }
  }
  if (info.origin == QuoteOrigin.krakenTrade) {
    return QuoteQuality('Kraken-Trade · $ageText',
        'Direkter EUR-Handel auf Kraken. Andere Handelsplätze können abweichen.',
        allowsAlerts: true);
  }
  final delayed = info.reportedDelay == true;
  return QuoteQuality('${delayed ? 'Verzögert' : 'Anbieterkurs'} · $ageText',
      'Datierter Yahoo-Kurs aus einer Quelle. Echtzeit und unabhängige Bestätigung fehlen.',
      allowsAlerts: true);
}
