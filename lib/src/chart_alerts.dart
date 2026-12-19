import 'dart:convert';

import 'package:flutter/foundation.dart' show listEquals;

import 'formatters.dart';
import 'models.dart';
import 'news_models.dart';
import 'quote_quality.dart';

enum AlertType {
  entry('Einstiegszone'),
  exit('Möglicher Ausstieg'),
  target('Kursziel erreicht'),
  stop('Stop-Zone'),
  invalidation('Invalidierung'),
  scenario('Hauptszenario'),
  wave('Wellenzählung'),
  probability('Szenariowahrscheinlichkeit'),
  company('Wichtige Unternehmensmeldungen');

  const AlertType(this.label);
  final String label;
}

class AlertSettings {
  const AlertSettings({
    this.types = const {},
    this.zoneChangePercent = 2,
    this.probabilityPoints = 10,
    this.cooldownMinutes = 30,
    this.deviceNotifications = false,
    this.background = false,
    this.quietFrom = 22,
    this.quietUntil = 7,
    this.quiet = false,
  });

  final Set<AlertType> types;
  final double zoneChangePercent;
  final int probabilityPoints;
  final int cooldownMinutes;
  final bool deviceNotifications;
  final bool background;
  final int quietFrom;
  final int quietUntil;
  final bool quiet;

  bool get runsInBackground =>
      deviceNotifications && background && types.isNotEmpty;
  bool mutedAt(DateTime time) {
    if (!quiet || quietFrom == quietUntil) return false;
    final hour = time.toLocal().hour;
    return quietFrom < quietUntil
        ? hour >= quietFrom && hour < quietUntil
        : hour >= quietFrom || hour < quietUntil;
  }

  Map<String, Object?> toJson() => {
        'types': types.map((type) => type.name).toList(),
        'zoneChangePercent': zoneChangePercent,
        'probabilityPoints': probabilityPoints,
        'cooldownMinutes': cooldownMinutes,
        'deviceNotifications': deviceNotifications,
        'background': background,
        'quiet': quiet,
        'quietFrom': quietFrom,
        'quietUntil': quietUntil,
      };

  factory AlertSettings.fromJson(Map<String, Object?> json) {
    final names = json['types'];
    final zone = (json['zoneChangePercent'] as num?)?.toDouble() ?? 2.0;
    final points = (json['probabilityPoints'] as num?)?.toInt() ?? 10;
    final minutes = (json['cooldownMinutes'] as num?)?.toInt() ?? 30;
    return AlertSettings(
      types: Set.unmodifiable(AlertType.values.where(
        (type) => names is List && names.contains(type.name),
      )),
      zoneChangePercent: zone.clamp(0.5, 10).toDouble(),
      probabilityPoints: points.clamp(1, 30),
      cooldownMinutes: minutes.clamp(5, 240),
      deviceNotifications: json['deviceNotifications'] == true,
      background:
          json['background'] == true && json['deviceNotifications'] == true,
      quiet: json['quiet'] == true,
      quietFrom: ((json['quietFrom'] as num?)?.toInt() ?? 22).clamp(0, 23),
      quietUntil: ((json['quietUntil'] as num?)?.toInt() ?? 7).clamp(0, 23),
    );
  }
}

class ChartAlert {
  const ChartAlert({
    required this.id,
    required this.instrumentId,
    required this.instrumentName,
    required this.venue,
    required this.timeframe,
    required this.type,
    required this.message,
    required this.priceEuro,
    required this.quoteTime,
    required this.createdAt,
    required this.qualityLabel,
  });

  final String id;
  final String instrumentId;
  final String instrumentName;
  final String venue;
  final ChartTimeframe timeframe;
  final AlertType type;
  final String message;
  final double priceEuro;
  final DateTime quoteTime;
  final DateTime createdAt;
  final String qualityLabel;

  Map<String, Object?> toJson() => {
        'id': id,
        'instrumentId': instrumentId,
        'instrumentName': instrumentName,
        'venue': venue,
        'timeframe': timeframe.name,
        'type': type.name,
        'message': message,
        'priceEuro': priceEuro,
        'quoteTime': quoteTime.toUtc().toIso8601String(),
        'createdAt': createdAt.toUtc().toIso8601String(),
        'qualityLabel': qualityLabel,
      };

  factory ChartAlert.fromJson(Map<String, Object?> json) => ChartAlert(
        id: json['id']! as String,
        instrumentId: json['instrumentId']! as String,
        instrumentName: json['instrumentName']! as String,
        venue: json['venue']! as String,
        timeframe: ChartTimeframe.values.byName(json['timeframe']! as String),
        type: AlertType.values.byName(json['type']! as String),
        message: json['message']! as String,
        priceEuro: (json['priceEuro']! as num).toDouble(),
        quoteTime: DateTime.parse(json['quoteTime']! as String),
        createdAt: DateTime.parse(json['createdAt']! as String),
        qualityLabel: json['qualityLabel']! as String,
      );
}

/// One reference per market and timeframe, without duplicating price histories.
/// Only accepted, strictly newer quotes can advance the reference.
class ChartAlertBook {
  ChartAlertBook();

  static const maxHistory = 100;
  final _settings = <String, AlertSettings>{};
  final _references = <String, Map<String, _Reference>>{};
  final _history = <ChartAlert>[];
  final _newsCursor = <String, DateTime>{};
  bool get backgroundEnabled => _settings.values.any((s) => s.runsInBackground);

  Set<String> get instrumentIds => Set.unmodifiable(_settings.keys);
  List<ChartAlert> get history => List.unmodifiable(_history);

  AlertSettings settingsFor(String instrumentId) =>
      _settings[instrumentId] ?? const AlertSettings();

  void configure(String instrumentId, AlertSettings settings) {
    if (!settings.types.contains(AlertType.company)) {
      _newsCursor.remove(instrumentId);
    } else {
      _newsCursor.putIfAbsent(instrumentId, () => DateTime.now().toUtc());
    }
    if (settings.types.isEmpty) {
      _settings.remove(instrumentId);
      _references.remove(instrumentId);
      return;
    }
    _settings[instrumentId] = AlertSettings.fromJson(settings.toJson());
  }

  /// Never replay an existing week's worth of articles when enabling alerts.
  List<ChartAlert> observeNews(
      Instrument stock, List<NewsItem> items, DateTime now) {
    if (stock.assetType != AssetType.stock ||
        !settingsFor(stock.id).types.contains(AlertType.company)) {
      return [];
    }
    final since = _newsCursor.putIfAbsent(stock.id, () => now.toUtc());
    final recent = items
        .where((item) =>
            item.level == NewsLevel.review &&
            !item.uncertain &&
            item.publishedAt.isAfter(since) &&
            !item.publishedAt.isAfter(now))
        .toList()
      ..sort((a, b) => b.publishedAt.compareTo(a.publishedAt));
    if (recent.isEmpty) return [];
    final current = recent.first;
    final last = _history
        .where((e) => e.instrumentId == stock.id && e.type == AlertType.company)
        .firstOrNull;
    if (last != null &&
        now.difference(last.createdAt) <
            Duration(minutes: settingsFor(stock.id).cooldownMinutes)) {
      return [];
    }
    _newsCursor[stock.id] = current.publishedAt;
    final event = ChartAlert(
      id: jsonEncode(
          [stock.id, 'company', current.publishedAt.millisecondsSinceEpoch]),
      instrumentId: stock.id,
      instrumentName: stock.name,
      venue: stock.defaultVenue,
      timeframe: stock.timeframe,
      type: AlertType.company,
      message: '${current.topic} · ${current.publisher}\n${current.reason}',
      priceEuro: stock.euroPrice,
      quoteTime: current.publishedAt,
      createdAt: now,
      qualityLabel: 'Genauer prüfen',
    );
    _history.insert(0, event);
    if (_history.length > maxHistory) _history.length = maxHistory;
    return [event];
  }

  /// Only advance newer references for instruments that are still watched.
  /// The UI owns settings, portfolio data and all edits to those settings.
  void mergeChecks(ChartAlertBook changes) {
    for (final id in changes.instrumentIds) {
      if (!settingsFor(id).runsInBackground) continue;
      final refs = _references.putIfAbsent(id, () => {});
      changes._references[id]?.forEach((key, ref) {
        if (refs[key] == null || ref.stamp.isAfter(refs[key]!.stamp)) {
          refs[key] = ref;
        }
      });
      final cursor = changes._newsCursor[id];
      if (cursor != null &&
          _newsCursor[id] != null &&
          cursor.isAfter(_newsCursor[id]!)) {
        _newsCursor[id] = cursor;
      }
    }
    final known = _history.map((e) => e.id).toSet();
    for (final entry in changes.history) {
      final config = settingsFor(entry.instrumentId);
      if (config.runsInBackground &&
          config.types.contains(entry.type) &&
          known.add(entry.id)) {
        _history.add(entry);
      }
    }
    _history.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    if (_history.length > maxHistory) _history.length = maxHistory;
  }

  List<ChartAlert> observe(
    Instrument instrument,
    AnalysisResult analysis,
    DateTime now, {
    bool silent = false,
  }) {
    final settings = _settings[instrument.id];
    if (settings == null ||
        analysis.instrumentId != instrument.id ||
        analysis.timeframe != instrument.timeframe ||
        !analysis.dataTimestamp.isAtSameMomentAs(instrument.dataTimestamp) ||
        !analysis.scenarios.any((s) => s.id == analysis.primaryScenarioId)) {
      return const [];
    }
    final quality = assessQuote(instrument, now);
    if (!quality.allowsAlerts) return const [];
    final key = jsonEncode([
      instrument.defaultVenue,
      instrument.selectedSymbol,
      instrument.timeframe.name,
      instrument.candleInterval,
      instrument.quoteInfo.origin.name,
      analysis.engineVersion,
    ]);
    final charts = _references.putIfAbsent(instrument.id, () => {});
    final previous = charts[key];
    final stamp = instrument.dataTimestamp;
    if (previous != null && !stamp.isAfter(previous.stamp)) return const [];

    final next = _Reference.capture(instrument, analysis, previous?.lastSent);
    charts[key] = next;
    if (previous == null || silent) return const [];

    final changes = _changes(previous, next, analysis, settings);
    final alerts = <ChartAlert>[];
    for (final change in changes.entries) {
      final type = change.key;
      if (!settings.types.contains(type)) continue;
      final sent = next.lastSent[type];
      if (sent != null &&
          now.difference(sent) < Duration(minutes: settings.cooldownMinutes)) {
        continue;
      }
      next.lastSent[type] = now;
      alerts.add(ChartAlert(
        id: jsonEncode(
            [instrument.id, key, stamp.microsecondsSinceEpoch, type.name]),
        instrumentId: instrument.id,
        instrumentName: instrument.name,
        venue: instrument.defaultVenue,
        timeframe: instrument.timeframe,
        type: type,
        message: change.value,
        priceEuro: instrument.euroPrice,
        quoteTime: stamp,
        createdAt: now,
        qualityLabel: quality.label,
      ));
    }
    _history.insertAll(0, alerts);
    if (_history.length > maxHistory) _history.length = maxHistory;
    return alerts;
  }

  Map<String, Object?> toJson() => {
        'settings':
            _settings.map((id, config) => MapEntry(id, config.toJson())),
        'references': _references.map((id, charts) => MapEntry(
              id,
              charts.map((key, reference) => MapEntry(key, reference.toJson())),
            )),
        'history': _history.map((alert) => alert.toJson()).toList(),
        'newsCursor': _newsCursor
            .map((id, time) => MapEntry(id, time.toUtc().toIso8601String())),
      };

  factory ChartAlertBook.fromJson(Map<String, Object?> json) {
    final book = ChartAlertBook();
    final cursors = json['newsCursor'];
    if (cursors is Map<String, Object?>) {
      for (final entry in cursors.entries) {
        final time = DateTime.tryParse(entry.value.toString());
        if (time != null) book._newsCursor[entry.key] = time;
      }
    }
    final settings = json['settings'];
    final references = json['references'];
    if (settings is Map<String, Object?>) {
      for (final entry in settings.entries) {
        final config = _decode(entry.value, AlertSettings.fromJson);
        if (config == null || config.types.isEmpty) continue;
        book._settings[entry.key] = config;
        if (references is! Map<String, Object?>) continue;
        final charts = references[entry.key];
        if (charts is! Map<String, Object?>) continue;
        for (final chart in charts.entries) {
          final reference = _decode(chart.value, _Reference.fromJson);
          if (reference == null) continue;
          (book._references[entry.key] ??= {})[chart.key] = reference;
        }
      }
    }
    final history = json['history'];
    if (history is List) {
      for (final raw in history) {
        final alert = _decode(raw, ChartAlert.fromJson);
        if (alert != null) book._history.add(alert);
        if (book._history.length == maxHistory) break;
      }
    }
    return book;
  }

  // An obsolete event type or a damaged record must not block app startup.
  static T? _decode<T>(Object? raw, T Function(Map<String, Object?>) read) {
    if (raw is! Map<String, Object?>) return null;
    try {
      return read(raw);
    } on Object {
      return null;
    }
  }
}

class _Reference {
  _Reference({
    required this.stamp,
    required this.price,
    required this.primary,
    required this.weights,
    required this.anchors,
    required this.lastSent,
  });

  final DateTime stamp;
  final double price;
  final AnalysisScenario primary;
  final Map<String, int> weights;
  final List<int> anchors;
  final Map<AlertType, DateTime> lastSent;

  factory _Reference.capture(
    Instrument instrument,
    AnalysisResult analysis,
    Map<AlertType, DateTime>? lastSent,
  ) {
    final markers = analysis.primaryScenario.waveMarkers;
    final times = instrument.historyTimestamps;
    // The last extremum can still move. Fixed pivots use absolute timestamps
    // so a sliding chart window does not look like a different wave count.
    final anchors = <int>[];
    for (var i = 0; i + 1 < markers.length; i++) {
      final index = markers[i].historyIndex;
      if (index >= 0 && index < times.length) {
        anchors.add(times[index].microsecondsSinceEpoch);
      }
    }
    return _Reference(
      stamp: instrument.dataTimestamp,
      price: instrument.euroPrice,
      primary: analysis.primaryScenario,
      weights: {for (final s in analysis.scenarios) s.id: s.probability},
      anchors: anchors,
      lastSent: lastSent ?? {},
    );
  }

  Map<String, Object?> toJson() => {
        'stamp': stamp.toUtc().toIso8601String(),
        'price': price,
        'primary': primary.toJson(),
        'weights': weights,
        'anchors': anchors,
        'lastSent': lastSent.map(
          (type, time) => MapEntry(type.name, time.toUtc().toIso8601String()),
        ),
      };

  factory _Reference.fromJson(Map<String, Object?> json) => _Reference(
        stamp: DateTime.parse(json['stamp']! as String),
        price: (json['price']! as num).toDouble(),
        primary:
            AnalysisScenario.fromJson(json['primary']! as Map<String, Object?>),
        weights: Map<String, int>.from(json['weights']! as Map),
        anchors: List<int>.from(json['anchors']! as List),
        lastSent: (json['lastSent']! as Map<String, Object?>).map(
          (name, value) => MapEntry(
            AlertType.values.byName(name),
            DateTime.parse(value! as String),
          ),
        ),
      );
}

Map<AlertType, String> _changes(
  _Reference before,
  _Reference after,
  AnalysisResult analysis,
  AlertSettings settings,
) {
  final changes = <AlertType, String>{};
  final old = before.primary;
  final current = after.primary;
  final bearish = old.kind == ScenarioKind.bearish;
  final previousName = old.kind.label;
  final name = current.kind.label;

  // New projections follow the price. Check the levels the user actually saw
  // before the update and only report a crossing in the relevant direction.
  bool crossed(double level, {required bool down}) =>
      level > 0 &&
      (down
          ? before.price > level && after.price <= level
          : before.price < level && after.price >= level);
  if (crossed(old.invalidationEuro, down: !bearish)) {
    changes[AlertType.invalidation] =
        '$previousName · Invalidierungsgrenze ${euro(old.invalidationEuro)} erreicht.';
  }
  if (crossed(old.stopLossEuro, down: !bearish)) {
    changes[AlertType.stop] =
        '$previousName · Stop-Marke ${euro(old.stopLossEuro)} erreicht.';
  }
  if (crossed(old.targetEuro,
      down: bearish ||
          old.kind == ScenarioKind.neutral && before.price > old.targetEuro)) {
    changes[AlertType.target] =
        '$previousName · Kursziel ${euro(old.targetEuro)} erreicht.';
  }
  if (old.exitLowEuro > 0 &&
      old.exitHighEuro >= old.exitLowEuro &&
      crossed(bearish ? old.exitHighEuro : old.exitLowEuro, down: bearish)) {
    changes[AlertType.exit] =
        '$previousName · Ausstiegszone ${_zone(old.exitLowEuro, old.exitHighEuro)} erreicht.';
  }
  final switched = old.id != current.id || old.kind != current.kind;
  if (switched) {
    changes[AlertType.scenario] =
        'Hauptszenario wechselt von ${old.title} zu ${current.title}.';
  }
  final threshold = settings.zoneChangePercent;
  final entry = _entryChange(before, after, switched, threshold);
  if (entry != null) changes[AlertType.entry] = entry;
  if (_waveChanged(before, after, threshold)) {
    changes[AlertType.wave] =
        '$name · Neue Zählung nach ${current.countMethod} '
        '(${current.rulesSatisfied}/${current.rulesTotal} Regeln erfüllt).';
  }
  final probabilities = <String>[];
  for (final scenario in analysis.scenarios) {
    final previous = before.weights[scenario.id];
    if (previous != null &&
        (scenario.probability - previous).abs() >= settings.probabilityPoints) {
      probabilities.add(
          '${scenario.kind.label} $previous % → ${scenario.probability} %');
    }
  }
  if (probabilities.isNotEmpty) {
    changes[AlertType.probability] = probabilities.join(' · ');
  }
  return changes;
}

String _zone(double low, double high) => '${euro(low)} – ${euro(high)}';

bool _moved(double previous, double current, double threshold) =>
    previous > 0 && (current - previous).abs() * 100 >= previous * threshold;

String? _entryChange(
  _Reference before,
  _Reference after,
  bool switched,
  double threshold,
) {
  final old = before.primary;
  final current = after.primary;
  final low = current.entryLowEuro;
  final high = current.entryHighEuro;
  if (low <= 0 || high < low) return null;
  final name = current.kind.label;
  if (switched ||
      old.entryLowEuro <= 0 ||
      old.entryHighEuro < old.entryLowEuro) {
    return '$name · Neue Einstiegszone ${_zone(low, high)}.';
  }
  if (_moved(old.entryLowEuro, low, threshold) ||
      _moved(old.entryHighEuro, high, threshold)) {
    return '$name · Einstiegszone verschoben auf ${_zone(low, high)}.';
  }
  if ((before.price < old.entryLowEuro || before.price > old.entryHighEuro) &&
      after.price >= old.entryLowEuro &&
      after.price <= old.entryHighEuro) {
    return '$name · Einstiegszone ${_zone(old.entryLowEuro, old.entryHighEuro)} erreicht.';
  }
  return null;
}

bool _waveChanged(_Reference before, _Reference after, double threshold) {
  final old = before.primary;
  final current = after.primary;
  if (old.countMethod != current.countMethod ||
      old.passesAllHardRules != current.passesAllHardRules ||
      !listEquals(old.waveLabels, current.waveLabels) ||
      !listEquals(before.anchors, after.anchors) ||
      old.waveMarkers.length != current.waveMarkers.length) {
    return true;
  }
  for (var i = 0; i < old.waveMarkers.length; i++) {
    final start = old.waveMarkers[i];
    final end = current.waveMarkers[i];
    if (start.label != end.label ||
        _moved(start.priceEuro, end.priceEuro, threshold)) {
      return true;
    }
  }
  return false;
}
