import 'dart:math' as math;

import 'analysis_engine.dart';
import 'models.dart';

enum ForecastOutcome {
  targetFirst,
  invalidatedFirst,
  neither,
  ambiguous,
  invalidAtStart,
}

/// One directional hypothesis, fixed before examining the subsequent bars.
/// All price levels are expressed relative to that origin's close.
class ForecastTrial {
  const ForecastTrial({
    required this.kind,
    required this.weight,
    required this.origin,
    required this.targetChange,
    required this.invalidationChange,
    required this.outcome,
  });

  final ScenarioKind kind;
  final int weight;
  final DateTime origin;
  final double targetChange;
  final double invalidationChange;
  final ForecastOutcome outcome;
}

class ForecastSummary {
  ForecastSummary(Iterable<ForecastTrial> trials) {
    for (final trial in trials) {
      final result = trial.outcome;
      _counts[result] = count(result) + 1;
    }
  }

  final _counts = <ForecastOutcome, int>{};

  int count(ForecastOutcome outcome) => _counts[outcome] ?? 0;
  int get hits => count(ForecastOutcome.targetFirst);
  int get ambiguous => count(ForecastOutcome.ambiguous);
  int get excluded => count(ForecastOutcome.invalidAtStart);

  // The target has a fixed deadline. Unresolved and ambiguous outcomes may
  // not simply disappear from the denominator, which would inflate hit rates.
  int get eligible =>
      hits +
      count(ForecastOutcome.invalidatedFirst) +
      count(ForecastOutcome.neither) +
      ambiguous;
  double? get confirmedShare => eligible == 0 ? null : hits / eligible;
}

class ForecastReview {
  const ForecastReview._(
    this.trials,
    this.problem, {
    this.saved = const [],
    this.pending = 0,
    this.incompatible = 0,
  });

  static const warmup = 20;
  static const horizon = 5;
  static const minimumBars = warmup + horizon + 1;

  final List<ForecastTrial> trials;
  final String? problem;
  final List<ForecastTrial> saved;
  final int pending;
  final int incompatible;

  ForecastSummary summary(ScenarioKind kind) =>
      ForecastSummary(trials.where((trial) => trial.kind == kind));

  /// Expanding history and disjoint forward windows. The grid is anchored at
  /// the beginning so appending bars cannot move previous forecast origins.
  static ForecastReview run(
    Instrument instrument, {
    AnalysisGateway? gateway,
    List<AnalysisResult> history = const [],
  }) {
    final candles = instrument.candlesEuro;
    if (candles.length < minimumBars) {
      return const ForecastReview._(
          [],
          'Für den Rücktest sind mindestens '
          '$minimumBars vollständige Kurskerzen nötig. Wähle einen längeren '
          'Zeitraum oder lade den Chart neu.');
    }
    final fetched = instrument.quoteInfo.fetchedAt ?? instrument.dataTimestamp;
    for (var i = 0; i < candles.length; i++) {
      final candle = candles[i];
      if (!candle.isValid ||
          candle.timestamp.isAfter(fetched) ||
          i > 0 && !candle.timestamp.isAfter(candles[i - 1].timestamp)) {
        return const ForecastReview._(
            [],
            'Die Kurskerzen sind unvollständig '
            'oder zeitlich widersprüchlich. Lade den Chart neu.');
      }
    }
    final stamps = candles.map((c) => c.timestamp.toUtc()).toSet();
    if (instrument.historyTimestamps.any((stamp) =>
        stamp.isBefore(candles.last.timestamp) &&
        !stamps.contains(stamp.toUtc()))) {
      return const ForecastReview._(
          [],
          'Zu einzelnen Kursen fehlen Hoch- '
          'oder Tiefwerte. Ein zuverlässiger Vergleich ist hier nicht möglich.');
    }

    // The quote provider may convert the entire series with today's FX rate.
    // Indexing to the first close cancels that common scale factor. Never
    // place the current quote, today's extrema or today's FX in the model.
    final indexFactor = 100 / candles.first.close;
    final bars = candles
        .take(candles.length - 1)
        .map((c) => _scaled(c, indexFactor))
        .toList(growable: false);
    if (bars.any((c) => !c.isValid)) {
      return const ForecastReview._([], 'Die Kursreihe ist nicht auswertbar.');
    }
    final engine = gateway ?? RuleBasedAnalysisGateway();
    final trials = <ForecastTrial>[];
    for (var end = warmup; end + horizon <= bars.length; end += horizon) {
      final training = bars.sublist(0, end);
      final cutoff = training.last;
      final sample = instrument.copyWith(
        dataTimestamp: cutoff.timestamp,
        historyEuro: training.map((c) => c.close).toList(growable: false),
        historyTimestamps:
            training.map((c) => c.timestamp).toList(growable: false),
        candlesEuro: training,
        euroPrice: cutoff.close,
        originalPrice: cutoff.close,
        originalCurrency: 'EUR',
        fxRate: 1,
        athEuro: training.map((c) => c.high).reduce(math.max),
        atlEuro: training.map((c) => c.low).reduce(math.min),
        isLive: false,
        quoteInfo: const QuoteInfo(),
        dataSource: 'Rücktest',
        dataDelay: '',
      );
      final forecast = engine.analyze(sample, now: cutoff.timestamp);
      final future = bars.getRange(end, end + horizon);
      trials.addAll(_score(forecast, cutoff.close, future));
    }

    // Keep saved forecasts separate. They may overlap, use an older engine
    // and reflect the user's choice of when to save, unlike the regular grid.
    final saved = <ForecastTrial>[];
    var pending = 0;
    var incompatible = 0;
    for (final forecast in history) {
      final old = forecast.instrumentSnapshot;
      if (forecast.instrumentId != instrument.id ||
          forecast.timeframe != instrument.timeframe ||
          old == null ||
          old.defaultVenue != instrument.defaultVenue ||
          old.selectedSymbol != instrument.selectedSymbol ||
          old.candleInterval != instrument.candleInterval) {
        continue;
      }
      final when = forecast.createdAt;
      if (when.isBefore(candles.first.timestamp) ||
          old.id != forecast.instrumentId ||
          old.timeframe != forecast.timeframe ||
          old.originalCurrency != instrument.originalCurrency ||
          old.dataSource != instrument.dataSource ||
          old.candlesEuro.length < 2 ||
          old.candlesEuro.last.timestamp.isAfter(when) ||
          old.dataTimestamp.isAfter(when) ||
          !old.fxRate.isFinite ||
          old.fxRate <= 0 ||
          !instrument.fxRate.isFinite ||
          instrument.fxRate <= 0 ||
          !old.euroPrice.isFinite ||
          old.euroPrice <= 0) {
        incompatible++;
        continue;
      }
      final following = candles
          .take(candles.length - 1)
          .where((c) => c.timestamp.isAfter(when))
          .take(horizon)
          .toList();
      if (following.length < horizon) {
        pending++;
        continue;
      }
      // Rebase to the stored FX rate. A changed historical price basis
      // (e.g. split or retrospective adjustment) makes the levels unsafe.
      final ratio = old.fxRate / instrument.fxRate;
      final anchor = old.candlesEuro[old.candlesEuro.length - 2];
      final matching = candles
          .where((c) => c.timestamp.isAtSameMomentAs(anchor.timestamp))
          .firstOrNull;
      if (!anchor.isValid ||
          matching == null ||
          !ratio.isFinite ||
          ratio <= 0 ||
          (matching.close * ratio / anchor.close - 1).abs() > 0.00001) {
        incompatible++;
        continue;
      }
      saved.addAll(_score(
          forecast, old.euroPrice, following.map((c) => _scaled(c, ratio))));
    }
    if (trials.isEmpty) {
      return const ForecastReview._([], 'Keine Richtungsszenarien vorhanden.');
    }
    return ForecastReview._(List.unmodifiable(trials), null,
        saved: List.unmodifiable(saved),
        pending: pending,
        incompatible: incompatible);
  }

  static PriceCandle _scaled(PriceCandle c, double factor) => PriceCandle(
        timestamp: c.timestamp,
        open: c.open * factor,
        high: c.high * factor,
        low: c.low * factor,
        close: c.close * factor,
      );

  static Iterable<ForecastTrial> _score(AnalysisResult forecast, double close,
      Iterable<PriceCandle> future) sync* {
    for (final scenario in forecast.scenarios) {
      if (scenario.kind == ScenarioKind.neutral) continue;
      yield ForecastTrial(
        kind: scenario.kind,
        weight: scenario.probability,
        origin: forecast.createdAt,
        targetChange: (scenario.targetEuro / close - 1) * 100,
        invalidationChange: (scenario.invalidationEuro / close - 1) * 100,
        outcome: _evaluate(scenario, close, future),
      );
    }
  }

  static ForecastOutcome _evaluate(
      AnalysisScenario scenario, double close, Iterable<PriceCandle> future) {
    final rising = scenario.kind == ScenarioKind.bullish;
    final target = scenario.targetEuro;
    final invalid = scenario.invalidationEuro;
    bool hits(double price) => rising ? price >= target : price <= target;
    bool breached(double price) => rising ? price <= invalid : price >= invalid;
    if (!target.isFinite ||
        !invalid.isFinite ||
        target <= 0 ||
        invalid <= 0 ||
        hits(close) ||
        breached(close)) {
      return ForecastOutcome.invalidAtStart;
    }
    for (final bar in future) {
      // A gap through one level settles the order even when both levels
      // appear inside the candle. Otherwise OHLC has no intrabar ordering.
      if (hits(bar.open)) return ForecastOutcome.targetFirst;
      if (breached(bar.open)) return ForecastOutcome.invalidatedFirst;
      final success = hits(rising ? bar.high : bar.low);
      final failure = breached(rising ? bar.low : bar.high);
      if (success && failure) return ForecastOutcome.ambiguous;
      if (success) return ForecastOutcome.targetFirst;
      if (failure) return ForecastOutcome.invalidatedFirst;
    }
    return ForecastOutcome.neither;
  }
}
