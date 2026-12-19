import 'dart:async';

import 'package:flutter/foundation.dart';

import 'analysis_engine.dart';
import 'background_checks.dart';
import 'chart_alerts.dart';
import 'demo_data.dart';
import 'device_alerts.dart';
import 'local_store.dart';
import 'models.dart';
import 'quote_quality.dart';
import 'stock_news.dart';

class AppState extends ChangeNotifier {
  AppState({
    required this.marketData,
    required this.analysisGateway,
    required this.store,
    this.backgroundChecks,
    DeviceAlerts? deviceAlerts,
  }) : deviceAlerts = deviceAlerts ?? DeviceAlerts();

  final MarketDataRepository marketData;
  final AnalysisGateway analysisGateway;
  final LocalStore store;
  final DeviceAlerts deviceAlerts;
  final BackgroundChecks? backgroundChecks;
  final _newsRequests = <String, DateTime>{};
  bool _backgroundUnavailable = false;
  bool get backgroundUnavailable => _backgroundUnavailable;
  ChartAlertBook _alerts = ChartAlertBook();
  Future<void> _alertQueue = Future<void>.value();
  final _newAlerts = StreamController<List<ChartAlert>>();
  Stream<List<ChartAlert>> get newAlerts => _newAlerts.stream;
  List<ChartAlert> get alertHistory => _alerts.history;
  AlertSettings alertSettings(String id) => _alerts.settingsFor(id);
  List<Instrument> get watchedInstruments => _alerts.instrumentIds
      .map(marketData.findById)
      .whereType<Instrument>()
      .toList();
  String? _alertError;
  String? _watchError;
  String? get alertError => _alertError ?? _watchError;
  static const maxHistoryEntries = 100;

  Set<String> _favoriteIds = {};
  List<Holding> _holdings = [];
  List<AnalysisResult> _history = [];
  List<Instrument> _searchResults = [];
  bool _initialized = false;
  bool _isSearching = false;
  bool _isRefreshingPortfolio = false;
  String? _searchError;
  String? _portfolioError;
  DateTime? _lastPortfolioRefresh;
  int _searchRequest = 0;

  bool get initialized => _initialized;
  Set<String> get favoriteIds => Set.unmodifiable(_favoriteIds);
  List<Holding> get holdings => List.unmodifiable(_holdings);
  List<AnalysisResult> get history => List.unmodifiable(_history);
  List<Instrument> get searchResults => List.unmodifiable(_searchResults);
  bool get isSearching => _isSearching;
  bool get isRefreshingPortfolio => _isRefreshingPortfolio;
  bool get hasMonitoredQuotes =>
      _holdings.isNotEmpty ||
      _favoriteIds.isNotEmpty ||
      _alerts.instrumentIds.isNotEmpty;
  String? get searchError => _searchError;
  String? get portfolioError => _portfolioError;
  DateTime? get lastPortfolioRefresh => _lastPortfolioRefresh;

  List<Instrument> get favoriteInstruments =>
      _favoriteIds.map(marketData.findById).whereType<Instrument>().toList();

  Future<void> initialize() async {
    marketData.restore(await store.loadInstruments());
    _favoriteIds = await store.loadFavorites();
    _holdings = await store.loadHoldings();
    _history = await store.loadHistory();
    _alerts = ChartAlertBook.fromJson(await store.loadAlerts());
    await receiveBackgroundChecks();
    await _scheduleBackground();
    _history.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    if (_history.length > maxHistoryEntries) {
      _history = _history.take(maxHistoryEntries).toList();
    }
    _initialized = true;
    notifyListeners();
    if (hasMonitoredQuotes) {
      unawaited(refreshPortfolio());
    }
  }

  Instrument? instrumentById(String id) => marketData.findById(id);

  Future<void> receiveBackgroundChecks() async {
    try {
      await backgroundChecks?.importPending((changes) => _updateAlerts((book) {
            book.mergeChecks(changes);
            return [];
          }));
    } on Object {
      _alertError = 'Die Hintergrundhinweise konnten nicht übernommen werden.';
    }
  }

  Future<void> _scheduleBackground() async {
    final service = backgroundChecks;
    if (service == null) return;
    final enabled = _alerts.backgroundEnabled;
    final ok = await service.schedule(enabled);
    _backgroundUnavailable = enabled && !ok;
  }

  // Serialize configuration and observations so concurrent refreshes always
  // compare with the last committed sample, including after a failed write.
  Future<void> _updateAlerts(
    List<ChartAlert> Function(ChartAlertBook) update,
  ) {
    final operation = _alertQueue.then((_) async {
      final next = ChartAlertBook.fromJson(_alerts.toJson());
      final events = update(next);
      await store.saveAlerts(next.toJson());
      _alerts = next;
      _alertError = null;
      if (events.isNotEmpty) _newAlerts.add(events);
      notifyListeners();
    });
    _alertQueue = operation.catchError((Object _) {
      _alertError = 'Die Chart-Hinweise konnten nicht gespeichert werden.';
      notifyListeners();
    });
    return operation;
  }

  Future<void> configureAlerts(
      Instrument instrument, AlertSettings settings) async {
    await store.saveInstruments(marketData.instruments);
    await _updateAlerts((book) {
      book.configure(instrument.id, settings);
      final now = DateTime.now();
      if (settings.types.isNotEmpty &&
          assessQuote(instrument, now).allowsAlerts) {
        book.observe(instrument, analyze(instrument, now: now), now,
            silent: true);
      }
      return [];
    });
    await _scheduleBackground();
  }

  Future<void> _checkCompanyNews(Instrument stock) async {
    if (stock.assetType != AssetType.stock ||
        !alertSettings(stock.id).types.contains(AlertType.company)) {
      return;
    }
    final now = DateTime.now();
    final previous = _newsRequests[stock.id];
    if (previous != null &&
        now.difference(previous) < const Duration(minutes: 15)) {
      return;
    }
    _newsRequests[stock.id] = now;
    final news = StockNews();
    try {
      final report = await news.load(stock);
      if (report.unavailable.isNotEmpty) {
        _watchError = 'Einige Nachrichtenquellen sind nicht verfügbar.';
      }
      if (report.items.isNotEmpty) {
        await _updateAlerts(
            (book) => book.observeNews(stock, report.items, DateTime.now()));
      }
    } on Object {
      _watchError = 'Unternehmensmeldungen konnten nicht abgerufen werden.';
    } finally {
      news.close();
    }
  }

  Future<void> _observe(Instrument instrument) async {
    if (alertSettings(instrument.id).types.isEmpty) return;
    try {
      await _updateAlerts((book) {
        final now = DateTime.now();
        if (book.settingsFor(instrument.id).types.isEmpty ||
            !assessQuote(instrument, now).allowsAlerts) {
          return [];
        }
        return book.observe(instrument, analyze(instrument, now: now), now);
      });
    } on Object {
      // The queue records the failure. A quote can still be displayed.
    }
  }

  Future<Instrument> chartForAlert(ChartAlert alert) async {
    var instrument = instrumentById(alert.instrumentId);
    if (instrument == null || !instrument.venues.contains(alert.venue)) {
      throw StateError('Instrument oder Handelsplatz nicht verfügbar.');
    }
    if (instrument.defaultVenue != alert.venue) {
      instrument = await loadVenue(
        instrument.copyWith(timeframe: alert.timeframe),
        alert.venue,
      );
    }
    if (instrument.timeframe != alert.timeframe) {
      instrument = await loadSeries(instrument, alert.timeframe);
    }
    return instrument;
  }

  Future<List<Instrument>> searchInstruments(String query) async {
    final normalized = query.trim();
    if (normalized.isEmpty) {
      return const [];
    }
    final results = await marketData.search(normalized);
    await store.saveInstruments(marketData.instruments);
    for (final instrument in results) {
      await _observe(instrument);
    }
    return results;
  }

  Future<void> search(String query) async {
    final normalized = query.trim();
    final request = ++_searchRequest;
    if (normalized.isEmpty) {
      clearSearch();
      return;
    }

    _isSearching = true;
    _searchError = null;
    notifyListeners();
    try {
      final results = await searchInstruments(normalized);
      if (request != _searchRequest) {
        return;
      }
      _searchResults = results;
    } on Object catch (error) {
      if (request != _searchRequest) {
        return;
      }
      _searchResults = [];
      _searchError = error.toString().trim().isEmpty
          ? 'Die Online-Suche ist gerade nicht erreichbar. Prüfe die Internetverbindung und versuche es erneut.'
          : error.toString();
    } finally {
      if (request == _searchRequest) {
        _isSearching = false;
        notifyListeners();
      }
    }
  }

  void clearSearch() {
    _searchRequest++;
    _searchResults = [];
    _searchError = null;
    _isSearching = false;
    notifyListeners();
  }

  bool isFavorite(String instrumentId) => _favoriteIds.contains(instrumentId);

  AnalysisResult analyze(Instrument instrument, {DateTime? now}) =>
      analysisGateway.analyze(instrument, now: now);

  Future<Instrument> loadSeries(
    Instrument instrument,
    ChartTimeframe timeframe,
  ) async {
    final updated = await marketData.loadSeries(instrument, timeframe);
    return _acceptQuote(updated);
  }

  Future<Instrument> refreshInstrument(Instrument instrument) async {
    final updated = await marketData.refresh(instrument);
    return _acceptQuote(updated);
  }

  Future<Instrument> loadVenue(
    Instrument instrument,
    String venue,
  ) async {
    final updated = await marketData.loadVenue(instrument, venue);
    return _acceptQuote(updated);
  }

  Future<Instrument> _acceptQuote(Instrument updated) async {
    await store.saveInstruments(marketData.instruments);
    await _observe(updated);
    notifyListeners();
    return updated;
  }

  Future<void> toggleFavorite(String instrumentId) async {
    if (!_favoriteIds.add(instrumentId)) {
      _favoriteIds.remove(instrumentId);
    }
    notifyListeners();
    await store.saveFavorites(_favoriteIds);
    await store.saveInstruments(marketData.instruments);
  }

  Future<void> _holdingQueue = Future<void>.value();

  // Apply edits in order, and publish the new list only after persistence.
  Future<void> _savePurchases(List<Holding> Function() change,
      {bool includeInstruments = false}) {
    final operation = _holdingQueue.then((_) async {
      final next = change();
      if (includeInstruments) {
        await store.saveInstruments(marketData.instruments);
      }
      await store.saveHoldings(next);
      _holdings = next;
      notifyListeners();
    });
    _holdingQueue = operation.catchError((Object _) {});
    return operation;
  }

  Future<void> addHolding(Holding holding) async {
    await _savePurchases(() => [holding, ..._holdings],
        includeInstruments: true);
    unawaited(refreshPortfolio());
  }

  Future<void> updateHolding(Holding holding) => _savePurchases(() {
        final index = _holdings.indexWhere((item) => item.id == holding.id);
        if (index < 0 ||
            _holdings[index].instrumentId != holding.instrumentId) {
          throw StateError('Dieser Kauf ist nicht mehr verfügbar.');
        }
        return [..._holdings]..[index] = holding;
      });

  Future<void> removeHolding(String holdingId) => _savePurchases(
      () => _holdings.where((holding) => holding.id != holdingId).toList());

  Future<void> saveAnalysis(AnalysisResult result) async {
    _history = <AnalysisResult>[
      result,
      ..._history.where((item) => item.id != result.id),
    ].take(maxHistoryEntries).toList();
    notifyListeners();
    await store.saveHistory(_history);
    await store.saveInstruments(marketData.instruments);
  }

  Future<void> refreshPortfolio({bool watchedOnly = false}) async {
    final ids = <String>{
      ..._alerts.instrumentIds,
      if (!watchedOnly) ..._holdings.map((holding) => holding.instrumentId),
      if (!watchedOnly) ..._favoriteIds,
    };
    if (_isRefreshingPortfolio || ids.isEmpty) return;
    _isRefreshingPortfolio = true;
    if (!watchedOnly) _portfolioError = null;
    _watchError = null;
    notifyListeners();

    try {
      final refreshed = <String>{};
      for (final id in ids) {
        final instrument = marketData.findById(id);
        if (instrument == null) {
          continue;
        }
        try {
          final updated = await marketData.refresh(instrument);
          await _observe(updated);
          refreshed.add(id);
        } on Object {
          // Der zuletzt gespeicherte Kurs bleibt sichtbar, wenn ein einzelner
          // Handelsplatz voruebergehend nicht erreichbar ist.
        }
        await _checkCompanyNews(instrument);
      }

      final missing = ids.difference(refreshed);
      if (missing.any(_alerts.instrumentIds.contains)) {
        _watchError =
            'Einige überwachte Kurse konnten nicht aktualisiert werden. '
            'Für sie pausieren die Hinweise bis zum nächsten Abruf.';
      }
      if (!watchedOnly) {
        final portfolioIds = {
          ..._holdings.map((item) => item.instrumentId),
          ..._favoriteIds
        };
        if (missing.any(portfolioIds.contains)) {
          _portfolioError =
              'Ein Teil der Kurse konnte nicht aktualisiert werden. '
              'Bei diesen Werten siehst du den letzten gespeicherten Stand.';
        } else if (portfolioIds.isNotEmpty) {
          _lastPortfolioRefresh = DateTime.now();
        }
      }
      if (refreshed.isNotEmpty) {
        await store.saveInstruments(marketData.instruments);
      }
    } on Object {
      const message = 'Der neue Kursstand konnte nicht gespeichert werden.';
      if (!watchedOnly) _portfolioError = message;
      if (_alerts.instrumentIds.isNotEmpty) _watchError = message;
    } finally {
      _isRefreshingPortfolio = false;
      notifyListeners();
    }
  }
}
