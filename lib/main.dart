import 'package:flutter/material.dart';

import 'src/app.dart';
import 'src/app_state.dart';
import 'src/analysis_engine.dart';
import 'src/background_checks.dart';
import 'src/crash_reports.dart';
import 'src/demo_data.dart';
import 'src/live_market_data.dart';
import 'src/local_store.dart';

@pragma('vm:entry-point')
Future<void> checkQuotes() async {
  WidgetsFlutterBinding.ensureInitialized();
  await runScheduledCheck();
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  CrashReports.install();

  final state = AppState(
    marketData: LiveMarketDataRepository(
      seed: DemoMarketDataRepository().instruments,
    ),
    analysisGateway: RuleBasedAnalysisGateway(),
    store: await DurableLocalStore.open(),
    backgroundChecks: BackgroundChecks(),
  );
  await state.initialize();

  runApp(ElliottVisionApp(state: state));
}
