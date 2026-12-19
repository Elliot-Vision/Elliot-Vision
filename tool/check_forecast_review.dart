// Optional end-to-end check using only public examples. No user data or
// historic price rows are read from the device or written to disk.
import 'dart:convert';
import 'dart:io';

import 'package:elliott_vision/src/demo_data.dart';
import 'package:elliott_vision/src/forecast_review.dart';
import 'package:elliott_vision/src/kraken_market_data.dart';
import 'package:elliott_vision/src/live_market_data.dart';
import 'package:elliott_vision/src/models.dart';
import 'package:http/http.dart' as http;

Future<void> main() async {
  final client = http.Client();
  try {
    final live = LiveMarketDataRepository(client: client);
    final kraken = KrakenMarketData(client, () => DateTime.now().toUtc());
    final apple = DemoMarketDataRepository().byId('aapl');
    for (final load in [
      () => live.loadSeries(apple, ChartTimeframe.maximum),
      () => live.loadSeries(apple, ChartTimeframe.threeMonths),
      () => kraken.load('XBTEUR', ChartTimeframe.maximum),
    ]) {
      try {
        final stock = await load();
        final study = ForecastReview.run(stock);
        if (study.problem != null) {
          stderr.writeln('${stock.ticker} · ${study.problem}');
          exitCode = 1;
          continue;
        }
        stdout.writeln(jsonEncode({
          'symbol': stock.selectedSymbol,
          'interval': stock.candleInterval,
          'candles': stock.candlesEuro.length,
          'firstOrigin': study.trials.first.origin.toUtc().toIso8601String(),
          'lastOrigin': study.trials.last.origin.toUtc().toIso8601String(),
          for (final kind in [ScenarioKind.bullish, ScenarioKind.bearish])
            kind.name: {
              for (final outcome in ForecastOutcome.values)
                outcome.name: study.summary(kind).count(outcome),
            },
        }));
      } on Exception catch (error) {
        stderr.writeln(error);
        exitCode = 1;
      }
    }
  } finally {
    client.close();
  }
}
