import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'analysis_engine.dart';
import 'chart_alerts.dart';
import 'formatters.dart';
import 'live_market_data.dart';
import 'local_store.dart';
import 'models.dart';
import 'stock_news.dart';

/// No work is scheduled for existing installations without an explicit opt-in.
class BackgroundChecks {
  static const _control = MethodChannel('de.elliottvision/background');

  Future<bool> schedule(bool enabled) async {
    try {
      return await _control.invokeMethod<bool>('schedule', enabled) ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> importPending(
      Future<void> Function(ChartAlertBook) merge) async {
    try {
      final raw = await _control.invokeMethod<String>('pending');
      if (raw == null) return;
      final data = jsonDecode(raw) as Map<String, Object?>;
      await merge(ChartAlertBook.fromJson(data));
      await _control.invokeMethod<void>('ack', raw);
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }
}

String alertQuoteLine(ChartAlert alert) => alert.type == AlertType.company
    ? 'Veröffentlicht · ${dateTimeText(alert.quoteTime)}'
    : '${euro(alert.priceEuro)} · ${alert.venue} · ${alert.timeframe.label}\n'
        'Kurs vom ${dateTimeText(alert.quoteTime)}\n'
        'Bei Meldung: ${alert.qualityLabel}';

const _job = MethodChannel('de.elliottvision/check');

/// Worker reads but never writes the portfolio. Android publishes its output
/// only if the job is still running and the app has not returned to the front.
Future<void> runScheduledCheck() async {
  final client = http.Client();
  final news = StockNews();
  final output = <String, Object?>{};
  try {
    final input = await _job.invokeListMethod<String?>('input');
    if (input == null || input.length != 2 || input.first == null) return;
    final file = File('${input.first}/${DurableLocalStore.fileName}');
    final data = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    final book =
        ChartAlertBook.fromJson(data['chartAlerts'] as Map<String, dynamic>);
    if (input.last != null) {
      book.mergeChecks(ChartAlertBook.fromJson(
          jsonDecode(input.last!) as Map<String, dynamic>));
    }
    final stocks = <String, Instrument>{};
    for (final raw in data['instruments'] as List) {
      if (raw is Map<String, dynamic> &&
          book.instrumentIds.contains(raw['id'])) {
        final stock = Instrument.fromJson(raw);
        if (book.settingsFor(stock.id).runsInBackground) {
          stocks[stock.id] = stock;
        }
      }
    }
    final market =
        LiveMarketDataRepository(client: client, seed: stocks.values);
    final engine = RuleBasedAnalysisGateway();
    final events = <ChartAlert>[];
    final deadline = DateTime.now().add(const Duration(seconds: 78));
    final queue = stocks.values.iterator;
    Future<void> check() async {
      while (DateTime.now().isBefore(deadline) && queue.moveNext()) {
        final stock = queue.current;
        final types = book.settingsFor(stock.id).types;
        if (types.any((type) => type != AlertType.company)) {
          try {
            final quote = await market
                .refresh(stock)
                .timeout(const Duration(seconds: 14));
            final now = DateTime.now();
            events.addAll(
                book.observe(quote, engine.analyze(quote, now: now), now));
          } on Exception {
            // Keep the last accepted reference on timeout or bad data.
          }
        }
        if (types.contains(AlertType.company) &&
            stock.assetType == AssetType.stock) {
          try {
            final report = await news.load(stock);
            events
                .addAll(book.observeNews(stock, report.items, DateTime.now()));
          } on Exception {
            // An unavailable feed never moves the publication cursor.
          }
        }
      }
    }

    await Future.wait([check(), check()]);
    output['book'] = jsonEncode(book.toJson());
    output['alerts'] = [
      for (final event in events)
        if (!book.settingsFor(event.instrumentId).mutedAt(DateTime.now()))
          {
            'id': event.id,
            'title': '${event.instrumentName} · ${event.type.label}',
            'body':
                '${event.message}\n${alertQuoteLine(event)}\nAnalytischer Hinweis · Keine Anlageberatung.',
          },
    ];
  } on Object {
    // Invalid snapshots are retried on the next job, without replacing the inbox.
    output.clear();
  } finally {
    client.close();
    news.close();
    await _job.invokeMethod<void>('done', output);
  }
}
