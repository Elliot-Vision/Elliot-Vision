// Optional live check using only public examples. Never read a user's holdings.
import 'dart:io';

import 'package:elliott_vision/src/demo_data.dart';
import 'package:elliott_vision/src/news_models.dart';
import 'package:elliott_vision/src/stock_news.dart';

Future<void> main() async {
  final demo = DemoMarketDataRepository();
  final sample = demo.byId('aapl');
  final news = StockNews();
  try {
    for (final stock in [
      sample,
      sample.copyWith(name: 'SAP SE', ticker: 'SAP.DE'),
      sample.copyWith(name: 'Siemens AG', ticker: 'SIE.DE'),
      demo.byId('nvda'),
      demo.byId('msft'),
    ]) {
      final result = await news.load(stock);
      stdout.writeln(
          '${stock.selectedSymbol} · ${result.level?.label ?? "Unvollständig"}'
          ' · Ausfälle: ${result.unavailable.join(", ")}');
      for (final item in result.items) {
        stdout.writeln(
            '  ${item.publishedAt.toUtc()} ${item.publisher} · ${item.topic} · ${item.title}');
      }
      if (result.unavailable.isNotEmpty) exitCode = 1;
    }
  } finally {
    news.close();
  }
}
