import 'dart:convert';
import 'dart:io';

import 'package:elliott_vision/src/chart_alerts.dart';
import 'package:elliott_vision/src/local_store.dart';
import 'package:elliott_vision/src/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('Daten aus 0.5.0 überstehen das erste Speichern und einen Neustart',
      () async {
    SharedPreferences.setMockInitialValues({});
    final directory = await Directory.systemTemp.createTemp('ev-update-');
    addTearDown(() => directory.delete(recursive: true));
    // Dateiname und Datenformat aus 18ecf6c bewusst unabhängig vom aktuellen
    // Serializer festhalten. So fällt auch ein unbeabsichtigter Pfadwechsel auf.
    final original = File('${directory.path}/elliott_vision_data_v3.json');
    await original.writeAsString(jsonEncode(_store050));

    final updated = await DurableLocalStore.open(directory: directory);
    expect(await updated.loadFavorites(), {'abc'});
    await updated.saveFavorites({...await updated.loadFavorites(), 'xyz'});
    await updated.saveInstruments(await updated.loadInstruments());
    await updated.saveHistory(await updated.loadHistory());
    await updated.saveAlerts(
        ChartAlertBook.fromJson(await updated.loadAlerts()).toJson());

    final reopened = await DurableLocalStore.open(directory: directory);
    expect(await reopened.loadFavorites(), {'abc', 'xyz'});
    final holding = (await reopened.loadHoldings()).single;
    expect(holding.instrumentId, 'abc');
    expect(holding.investedEuro, 225);
    expect(holding.note, 'Sparplan');
    final instrument = (await reopened.loadInstruments()).single;
    expect(instrument.historyEuro, [100, 103]);
    expect(instrument.candlesEuro.single.low, 98);
    final snapshot = (await reopened.loadHistory()).single;
    expect(snapshot.primaryScenario.targetEuro, 110);
    expect(snapshot.instrumentSnapshot!.candlesEuro.single.high, 105);
    final alerts = ChartAlertBook.fromJson(await reopened.loadAlerts());
    expect(alerts.settingsFor('abc').types, {AlertType.target});
    expect(alerts.settingsFor('abc').deviceNotifications, isTrue);
    expect(alerts.history.single.id, 'alert-1003');
    expect(alerts.history.single.timeframe, ChartTimeframe.oneMonth);
  });
}

const _time = '2026-12-10T12:00:00Z';
const _instrument = {
  'id': 'abc',
  'name': 'ABC',
  'ticker': 'ABC',
  'defaultVenue': 'Xetra',
  'venues': ['Xetra'],
  'timeframe': 'oneMonth',
  'originalCurrency': 'EUR',
  'originalPrice': 103,
  'euroPrice': 103,
  'fxRate': 1,
  'athEuro': 105,
  'atlEuro': 98,
  'dataTimestamp': _time,
  'historyEuro': [100, 103],
  'candlesEuro': [
    {'timestamp': _time, 'open': 100, 'high': 105, 'low': 98, 'close': 103},
  ],
};

const _store050 = {
  'schemaVersion': 3,
  'favorites': ['abc'],
  'instruments': [_instrument],
  'holdings': [
    {
      'id': 'position-1',
      'instrumentId': 'abc',
      'purchaseDate': '2026-11-02T00:00:00Z',
      'purchasePriceEuro': 90,
      'quantity': 2.5,
      'note': 'Sparplan',
    },
  ],
  'history': [
    {
      'id': 'analysis-1',
      'instrumentId': 'abc',
      'instrumentSnapshot': _instrument,
      'timeframe': 'oneMonth',
      'createdAt': _time,
      'dataTimestamp': _time,
      'overallScore': 71,
      'primaryScenarioId': 'up',
      'scenarios': [
        {
          'id': 'up',
          'title': 'Aufwärts',
          'kind': 'bullish',
          'probability': 100,
          'score': 71,
          'targetEuro': 110,
          'invalidationEuro': 97,
          'projectionEuro': [103, 110],
          'thesis': 'Test',
        },
      ],
      'engineVersion': 'test',
      'explanationModel': 'test',
      'promptVersion': 'test',
    },
  ],
  'chartAlerts': {
    'settings': {
      'abc': {
        'types': ['target'],
        'deviceNotifications': true,
      },
    },
    'history': [
      {
        'id': 'alert-1003',
        'instrumentId': 'abc',
        'instrumentName': 'ABC',
        'venue': 'Xetra',
        'timeframe': 'oneMonth',
        'type': 'target',
        'message': 'Kursziel erreicht',
        'priceEuro': 103,
        'quoteTime': _time,
        'createdAt': _time,
        'qualityLabel': 'Test',
      },
    ],
  },
};
