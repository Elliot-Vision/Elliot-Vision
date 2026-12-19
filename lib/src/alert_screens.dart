import 'dart:async';

import 'package:flutter/material.dart';

import 'app.dart';
import 'app_state.dart';
import 'background_checks.dart';
import 'chart_alerts.dart';
import 'formatters.dart';
import 'models.dart';
import 'news_screen.dart';
import 'quote_quality.dart';
import 'screens.dart';

const _disclaimer =
    'Analytischer Hinweis · Keine automatische Handelsentscheidung oder Anlageberatung.';

String _quoteLine(ChartAlert alert) => alertQuoteLine(alert);

void _openChart(BuildContext context, ChartAlert alert) {
  if (alert.type == AlertType.company) {
    final stock = AppScope.of(context).instrumentById(alert.instrumentId);
    if (stock != null) {
      Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => NewsScreen(stocks: [stock])));
      return;
    }
  }
  Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => _AlertChart(alert: alert),
  ));
}

/// The UI timer and the opt-in Android job are active at different times.
class AlertHost extends StatefulWidget {
  const AlertHost({required this.child, super.key});
  final Widget child;

  @override
  State<AlertHost> createState() => _AlertHostState();
}

class _AlertHostState extends State<AlertHost> with WidgetsBindingObserver {
  static const _interval = Duration(minutes: 5);
  AppState? _state;
  Timer? _timer;
  StreamSubscription<List<ChartAlert>>? _subscription;
  DateTime? _lastCheck;

  bool get _inForeground {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    return lifecycle == null || lifecycle == AppLifecycleState.resumed;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppScope.of(context);
    if (_state != state) {
      _timer?.cancel();
      _timer = null;
      _lastCheck = null;
      _subscription?.cancel();
      _state?.deviceAlerts.dispose();
      _state = state;
      _subscription = state.newAlerts.listen(_announce);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _state == state) {
          unawaited(state.deviceAlerts.initialize(_openFromDevice));
        }
      });
    }
    _scheduleChecks();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _state?.backgroundChecks != null) {
      unawaited(_resume());
      return;
    }
    _scheduleChecks();
  }

  Future<void> _resume() async {
    await _state?.receiveBackgroundChecks();
    if (mounted) _scheduleChecks();
  }

  void _scheduleChecks() {
    if (!_inForeground || !_state!.hasMonitoredQuotes) {
      _timer?.cancel();
      _timer = null;
      if (!_state!.hasMonitoredQuotes) _lastCheck = null;
      return;
    }
    if (_timer != null) return;
    final now = DateTime.now();
    _lastCheck ??= now;
    final elapsed = now.difference(_lastCheck!);
    if (elapsed >= _interval) {
      _lastCheck = now;
      // Resume after a longer pause. Avoid notifying during a widget build.
      scheduleMicrotask(_check);
    }
    _timer = Timer(elapsed >= _interval ? _interval : _interval - elapsed, () {
      _timer = null;
      _check();
      _scheduleChecks();
    });
  }

  void _check() {
    if (!mounted || !_inForeground || !_state!.hasMonitoredQuotes) return;
    _lastCheck = DateTime.now();
    unawaited(_state!.refreshPortfolio());
  }

  Future<void> _openFromDevice(String alertId) async {
    if (_state?.backgroundChecks != null) {
      await _state!.receiveBackgroundChecks();
    }
    if (!mounted) return;
    final alert =
        _state!.alertHistory.where((item) => item.id == alertId).firstOrNull;
    if (alert != null) {
      _openChart(context, alert);
    } else {
      _openHistory(context);
    }
  }

  void _announce(List<ChartAlert> events) {
    if (!mounted) return;
    final state = _state!;
    events = events
        .where(
            (e) => !state.alertSettings(e.instrumentId).mutedAt(DateTime.now()))
        .toList();
    if (events.isEmpty) return;
    for (final event in events) {
      if (state.alertSettings(event.instrumentId).deviceNotifications) {
        unawaited(state.deviceAlerts.show(
          alertId: event.id,
          title: '${event.instrumentName} · ${event.type.label}',
          body: '${event.message}\n${_quoteLine(event)}\n$_disclaimer',
        ));
      }
    }
    if (!_inForeground) return;
    final alert = events.first;
    final extra = events.length > 1 ? ' · +${events.length - 1} weitere' : '';
    final messenger = ScaffoldMessenger.of(context);
    void open() {
      if (!mounted) return;
      messenger.hideCurrentSnackBar();
      _openChart(context, alert);
    }

    messenger.clearSnackBars();
    messenger.showSnackBar(SnackBar(
      duration: const Duration(seconds: 8),
      content: InkWell(
        onTap: open,
        child: Text('${alert.instrumentName} · ${alert.type.label}$extra\n'
            '${alert.message}\n${_quoteLine(alert)}\n$_disclaimer'),
      ),
      action: SnackBarAction(
        label: alert.type == AlertType.company ? 'Nachrichten' : 'Chart',
        onPressed: open,
      ),
    ));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _subscription?.cancel();
    _state?.deviceAlerts.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _AlertChart extends StatefulWidget {
  const _AlertChart({required this.alert});
  final ChartAlert alert;

  @override
  State<_AlertChart> createState() => _AlertChartState();
}

class _AlertChartState extends State<_AlertChart> {
  Future<Instrument>? _chart;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _chart ??= AppScope.of(context).chartForAlert(widget.alert);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Instrument>(
      future: _chart,
      builder: (context, result) {
        if (result.hasData) {
          return AnalysisScreen(instrument: result.requireData);
        }
        return Scaffold(
          appBar: AppBar(title: Text(widget.alert.instrumentName)),
          body: Center(
            child: result.hasError
                ? Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(
                          '${widget.alert.venue} · ${widget.alert.timeframe.label} '
                          'konnte nicht geladen werden.'),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: () {
                          final state = AppScope.of(context);
                          setState(
                              () => _chart = state.chartForAlert(widget.alert));
                        },
                        child: const Text('Erneut versuchen'),
                      ),
                    ]),
                  )
                : const CircularProgressIndicator(),
          ),
        );
      },
    );
  }
}

void _openHistory(BuildContext context) {
  Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => const _AlertHistory(),
  ));
}

class AlertHistoryButton extends StatelessWidget {
  const AlertHistoryButton({super.key});

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: 'Chart-Hinweise öffnen',
        onPressed: () => _openHistory(context),
        icon: const Icon(Icons.notifications_outlined),
      );
}

void openAlertSettings(BuildContext context, Instrument instrument) {
  final initial = AppScope.of(context).alertSettings(instrument.id);
  Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) =>
        _AlertSettingsScreen(instrument: instrument, initial: initial),
  ));
}

class _AlertHistory extends StatelessWidget {
  const _AlertHistory();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final watched = state.watchedInstruments;
    final history = state.alertHistory;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Chart-Hinweise'),
          actions: [
            IconButton(
              tooltip: 'Kurse prüfen',
              onPressed: watched.isEmpty || state.isRefreshingPortfolio
                  ? null
                  : () => state.refreshPortfolio(watchedOnly: true),
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
          bottom: TabBar(tabs: [
            const Tab(text: 'Verlauf'),
            Tab(text: 'Aktiv (${watched.length})'),
          ]),
        ),
        body: SafeArea(
          child: Column(children: [
            if (state.isRefreshingPortfolio) const LinearProgressIndicator(),
            if (state.alertError != null)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(state.alertError!),
              ),
            Expanded(
                child: TabBarView(children: [
              if (history.isEmpty)
                _EmptyAlerts(watching: watched.isNotEmpty)
              else
                ListView.separated(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  itemCount: history.length,
                  separatorBuilder: (_, __) =>
                      const Divider(indent: 20, endIndent: 20),
                  itemBuilder: (context, index) {
                    final item = history[index];
                    return ListTile(
                      key: ValueKey('alert-${item.id}'),
                      title: Text('${item.instrumentName} · ${item.type.label}',
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                            '${item.message}\n${_quoteLine(item)}\n'
                            'Erkannt am ${dateTimeText(item.createdAt)}\n$_disclaimer',
                            style: const TextStyle(height: 1.45)),
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => _openChart(context, item),
                    );
                  },
                ),
              if (watched.isEmpty)
                const _EmptyAlerts(watching: false)
              else
                ListView.builder(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  itemCount: watched.length,
                  itemBuilder: (context, index) {
                    final instrument = watched[index];
                    final settings = state.alertSettings(instrument.id);
                    final quality = assessQuote(instrument, DateTime.now());
                    return ListTile(
                      title: Text(instrument.name),
                      subtitle: Text(
                          '${instrument.defaultVenue} · ${instrument.timeframe.label}'
                          ' · ${settings.types.length} Ereignisarten\n'
                          '${quality.label} · ${quality.reason}'),
                      trailing: const Icon(Icons.tune_rounded),
                      onTap: () => openAlertSettings(context, instrument),
                    );
                  },
                ),
            ])),
          ]),
        ),
      ),
    );
  }
}

class _EmptyAlerts extends StatelessWidget {
  const _EmptyAlerts({required this.watching});
  final bool watching;

  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.notifications_none_rounded,
                size: 44, color: AppPalette.lime),
            const SizedBox(height: 16),
            Text(watching ? 'Noch keine Hinweise' : 'Hinweise einrichten',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 10),
            Text(
                watching
                    ? 'Neue Hinweise erscheinen hier, sobald eine gewählte Bedingung '
                        'bei einer Kursaktualisierung eintritt.'
                    : 'Öffne die Analyse eines Instruments und tippe auf die Glocke. '
                        'Dort wählst du die gewünschten Ereignisse aus.',
                style: const TextStyle(color: AppPalette.muted, height: 1.5),
                textAlign: TextAlign.center),
          ]),
        ),
      );
}

class _AlertSettingsScreen extends StatefulWidget {
  const _AlertSettingsScreen({required this.instrument, required this.initial});

  final Instrument instrument;
  final AlertSettings initial;

  @override
  State<_AlertSettingsScreen> createState() => _AlertSettingsScreenState();
}

class _AlertSettingsScreenState extends State<_AlertSettingsScreen> {
  late final _types = {...widget.initial.types};
  late double _zone = widget.initial.zoneChangePercent;
  late int _points = widget.initial.probabilityPoints;
  late int _minutes = widget.initial.cooldownMinutes;
  late bool _device = widget.initial.deviceNotifications;
  late bool _background = widget.initial.background;
  late bool _quiet = widget.initial.quiet;
  late int _from = widget.initial.quietFrom;
  late int _until = widget.initial.quietUntil;
  Iterable<AlertType> get _available => AlertType.values.where((t) =>
      t != AlertType.company || widget.instrument.assetType == AssetType.stock);
  bool _saving = false;
  String? _error;

  Future<void> _save() async {
    if (_saving) return;
    if (_types.isNotEmpty && _quiet && _from == _until) {
      setState(() => _error = 'Bitte wähle unterschiedliche Uhrzeiten.');
      return;
    }
    final state = AppScope.of(context);
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final wantsDevice = _device && _types.isNotEmpty;
      final allowed =
          wantsDevice && await state.deviceAlerts.requestPermission();
      if (!mounted) return;
      await state.configureAlerts(
          widget.instrument,
          AlertSettings(
            types: _types,
            deviceNotifications: allowed,
            background: allowed && _background,
            quiet: _quiet,
            quietFrom: _from,
            quietUntil: _until,
            zoneChangePercent: _zone,
            probabilityPoints: _points,
            cooldownMinutes: _minutes,
          ));
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(SnackBar(
          content: Text(
        wantsDevice && !allowed
            ? 'Gerätemeldungen sind gesperrt oder nicht verfügbar. '
                'Die Hinweise erscheinen in der App.'
            : state.backgroundUnavailable
                ? 'Android konnte die Hintergrundprüfung nicht einplanen.'
                : _types.isEmpty
                    ? 'Chart-Hinweise deaktiviert.'
                    : 'Chart-Hinweise für ${widget.instrument.ticker} gespeichert.',
      )));
    } on Object {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Speichern fehlgeschlagen. Bitte versuche es erneut.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final instrument = widget.instrument;
    final quality = assessQuote(instrument, DateTime.now());
    final minutes = {5, 15, 30, 60, 120, 240, _minutes}.toList()..sort();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Chart-Hinweise'),
        actions: const [AlertHistoryButton()],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(20, 10, 20, 16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (_error != null)
            Text(_error!, style: const TextStyle(color: AppPalette.red)),
          FilledButton(
            key: const ValueKey('save-alerts'),
            onPressed: _saving ? null : _save,
            child: Text(
              _types.isEmpty && widget.initial.types.isNotEmpty
                  ? 'Hinweise deaktivieren'
                  : 'Speichern',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: AppPalette.onAccent,
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ),
        ]),
      ),
      body: SafeArea(
        child: AbsorbPointer(
          absorbing: _saving,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            children: [
              Text(instrument.name,
                  style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 8),
              Text(
                  '${instrument.defaultVenue} · ${instrument.timeframe.label} · ${quality.label}',
                  style: TextStyle(
                      color: quality.allowsAlerts
                          ? AppPalette.lime
                          : AppPalette.muted)),
              if (!quality.allowsAlerts) ...[
                const SizedBox(height: 6),
                Text('Kurshinweise pausiert. ${quality.reason}'),
              ],
              const SizedBox(height: 16),
              const Text(
                  'Bei geöffneter App werden Depot, Favoriten und überwachte '
                  'Charts alle fünf Minuten aktualisiert. Hinweise gelten nur '
                  'für die ausgewählten Ereignisse im jeweiligen Zeitraum.',
                  style: TextStyle(color: AppPalette.muted, height: 1.4)),
              const SizedBox(height: 16),
              Row(children: [
                Expanded(
                    child: Text('Ereignisse',
                        style: Theme.of(context).textTheme.titleMedium)),
                TextButton(
                  onPressed: () => setState(() {
                    if (_types.isEmpty) {
                      _types.addAll(_available);
                    } else {
                      _types.clear();
                    }
                  }),
                  child: Text(_types.isEmpty ? 'Alle wählen' : 'Alle abwählen'),
                ),
              ]),
              for (final type in _available)
                CheckboxListTile(
                  key: ValueKey('alert-type-${type.name}'),
                  subtitle: type == AlertType.company
                      ? const Text(
                          'Neue wesentliche Meldungen seit Aktivierung. Die Suche sendet Firmennamen an Google News und Symbole an Yahoo Finance.')
                      : null,
                  contentPadding: EdgeInsets.zero,
                  value: _types.contains(type),
                  title: Text(type.label),
                  onChanged: (value) => setState(() {
                    if (value == true) {
                      _types.add(type);
                    } else {
                      _types.remove(type);
                    }
                  }),
                ),
              if (_types.isNotEmpty) ...[
                const Divider(height: 28),
                if (_types.contains(AlertType.entry) ||
                    _types.contains(AlertType.wave)) ...[
                  Text(
                      'Verschiebung von Zonen oder Wellenpunkten ab ${number(_zone, digits: 1)} %'),
                  Slider(
                    value: _zone,
                    min: 0.5,
                    max: 10,
                    divisions: 19,
                    label: '${number(_zone, digits: 1)} %',
                    onChanged: (value) => setState(() => _zone = value),
                  ),
                ],
                if (_types.contains(AlertType.probability)) ...[
                  Text('Änderung der Gewichtung ab $_points Prozentpunkten'),
                  Slider(
                    value: _points.toDouble(),
                    min: 1,
                    max: 30,
                    divisions: 29,
                    label: '$_points',
                    onChanged: (value) =>
                        setState(() => _points = value.round()),
                  ),
                ],
                DropdownButtonFormField<int>(
                  initialValue: _minutes,
                  decoration: const InputDecoration(
                      labelText: 'Mindestabstand je Ereignis und Chart'),
                  items: [
                    for (final duration in minutes)
                      DropdownMenuItem(
                          value: duration, child: Text('$duration Minuten')),
                  ],
                  onChanged: (value) => setState(() => _minutes = value!),
                ),
                const SizedBox(height: 12),
                SwitchListTile(
                  key: const ValueKey('alert-device'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Auch auf dem Gerät anzeigen'),
                  subtitle: const Text(
                      'Ab Android 13 kann beim Speichern eine Berechtigungsabfrage erscheinen.'),
                  value: _device,
                  onChanged: (value) => setState(() => _device = value),
                ),
                if (_device)
                  SwitchListTile(
                    key: const ValueKey('alert-background'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Auch im Hintergrund prüfen'),
                    subtitle: const Text(
                        'Android prüft diesen Wert bei Internetzugang ungefähr alle 15 Minuten oder später. Auch bei geschlossener App können mobile Daten anfallen. Energiesparen und erzwungenes Beenden können Prüfungen verhindern.'),
                    value: _background,
                    onChanged: (value) => setState(() => _background = value),
                  ),
                SwitchListTile(
                  key: const ValueKey('alert-quiet'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Ruhezeit'),
                  subtitle: const Text(
                      'In dieser Zeit erscheinen neue Hinweise nur im Verlauf.'),
                  value: _quiet,
                  onChanged: (value) => setState(() => _quiet = value),
                ),
                if (_quiet)
                  Row(children: [
                    for (final start in [true, false])
                      Expanded(
                          child: DropdownButton<int>(
                        isExpanded: true,
                        value: start ? _from : _until,
                        items: [
                          for (var hour = 0; hour < 24; hour++)
                            DropdownMenuItem(
                                value: hour,
                                child: Text(
                                    '${start ? "Von" : "Bis"} ${hour.toString().padLeft(2, "0")}:00'))
                        ],
                        onChanged: (v) => setState(() {
                          if (start) {
                            _from = v!;
                          } else {
                            _until = v!;
                          }
                          _error = null;
                        }),
                      )),
                  ]),
              ],
              const SizedBox(height: 12),
              const Text(_disclaimer,
                  style: TextStyle(color: AppPalette.muted)),
            ],
          ),
        ),
      ),
    );
  }
}
