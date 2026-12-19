import 'live_market_data.dart';
import 'models.dart';

/// Use confirmed identifiers only. Tickers and issuer names may be shared
/// across different share classes, funds and listings.
String? _isin(String? value) {
  final candidate = value?.toUpperCase().replaceAll(RegExp(r'[\s-]'), '');
  if (candidate == null || !LiveMarketDataRepository.isValidIsin(candidate)) {
    return null;
  }
  return candidate;
}

class PortfolioPosition {
  PortfolioPosition._(this.key, this.isin, List<Holding> purchases,
      Map<String, Instrument?> quotes)
      : purchases = List.unmodifiable(purchases
          ..sort((a, b) => b.purchaseDate.compareTo(a.purchaseDate))),
        instruments = List.unmodifiable(purchases
            .map((h) => h.instrumentId)
            .toSet()
            .map((id) => quotes[id])
            .whereType<Instrument>()),
        currentValueEuro = _value(purchases, quotes);

  final String key;
  final String? isin;
  final List<Holding> purchases;
  final List<Instrument> instruments;
  final double? currentValueEuro;

  late final double quantity = purchases.fold(0.0, (v, h) => v + h.quantity);
  late final double feesEuro =
      purchases.fold(0.0, (v, h) => v + h.purchaseFeeEuro);
  late final double investedEuro =
      purchases.fold(0.0, (v, h) => v + h.investedEuro);
  double get averageEntryEuro => quantity > 0 ? investedEuro / quantity : 0;
  double? get resultEuro =>
      currentValueEuro == null ? null : currentValueEuro! - investedEuro;
  double? get resultPercent => investedEuro > 0 && resultEuro != null
      ? resultEuro! / investedEuro * 100
      : null;

  // Value every lot at the price of its own listing. An unavailable quote
  // must not turn a share into a total loss.
  static double? _value(
      List<Holding> purchases, Map<String, Instrument?> quotes) {
    var total = 0.0;
    for (final purchase in purchases) {
      final price = quotes[purchase.instrumentId]?.euroPrice;
      if (price == null || !price.isFinite || price <= 0) return null;
      total += price * purchase.quantity;
    }
    return total.isFinite ? total : null;
  }
}

List<PortfolioPosition> portfolioPositions(
    Iterable<Holding> purchases, Instrument? Function(String) find) {
  final quotes = <String, Instrument?>{};
  final groups = <String, List<Holding>>{};
  for (final purchase in purchases) {
    final id = purchase.instrumentId;
    final quote = quotes.putIfAbsent(id, () => find(id));
    // The ISIN lookup uses the normalized ISIN itself as the instrument ID.
    final isin = _isin(quote?.isin) ?? _isin(id);
    final key = isin == null ? 'id:$id' : 'isin:$isin';
    groups.putIfAbsent(key, () => []).add(purchase);
  }
  return [
    for (final g in groups.entries)
      PortfolioPosition._(
          g.key,
          g.key.startsWith('isin:') ? g.key.substring(5) : null,
          g.value,
          quotes),
  ];
}

/// Accept decimal comma or decimal point. No scientific notation, signs,
/// thousands separators or non-finite numbers in the purchase form.
double? parsePurchaseAmount(String input, {bool fee = false}) {
  final text = input.trim();
  if (fee && text.isEmpty) return 0;
  final format = fee
      ? RegExp(r'^\d{1,12}([,.]\d{1,2})?$')
      : RegExp(r'^\d{1,12}([,.]\d{1,12})?$');
  if (!format.hasMatch(text)) return null;
  final value = double.tryParse(text.replaceAll(',', '.'));
  if (value == null || !value.isFinite || (!fee && value <= 0)) return null;
  return value;
}
