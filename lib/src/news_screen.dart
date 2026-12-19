import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app.dart';
import 'formatters.dart';
import 'models.dart';
import 'news_models.dart';
import 'news_translation.dart';
import 'stock_news.dart';

/// The depot is mounted even while another tab is open. Do not query providers
/// until the user actually opens the news page.
class DepotNewsEntry extends StatelessWidget {
  const DepotNewsEntry({required this.instruments, super.key});
  final List<Instrument?> instruments;

  @override
  Widget build(BuildContext context) {
    final unique = <String, Instrument>{};
    for (final stock in instruments.whereType<Instrument>()) {
      if (stock.assetType != AssetType.stock) continue;
      final isin = stock.isin.trim().toUpperCase();
      final key =
          RegExp(r'^[A-Z]{2}[A-Z0-9]{9}\d$').hasMatch(isin) ? isin : stock.id;
      unique.putIfAbsent(key, () => stock);
    }
    final stocks = unique.values.toList();
    return Material(
      color: AppPalette.surface,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: AppPalette.line)),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        leading: const Icon(Icons.newspaper_rounded, color: AppPalette.lime),
        title: const Text('Depotnachrichten',
            style: TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(
            stocks.isEmpty
                ? 'Verfügbar für Aktien im Depot'
                : '${stocks.length == 1 ? "1 Aktie" : "${stocks.length} Aktien"} · Abruf über Google News und Yahoo Finance',
            style: const TextStyle(fontSize: 12, color: AppPalette.muted)),
        trailing:
            stocks.isEmpty ? null : const Icon(Icons.chevron_right_rounded),
        onTap: stocks.isEmpty
            ? null
            : () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => NewsScreen(
                      stocks: stocks, hasMissing: instruments.contains(null)),
                )),
      ),
    );
  }
}

class NewsScreen extends StatefulWidget {
  const NewsScreen(
      {required this.stocks, this.hasMissing = false, this.source, super.key});
  final List<Instrument> stocks;
  final bool hasMissing;
  final StockNews? source;

  @override
  State<NewsScreen> createState() => _NewsScreenState();
}

class _NewsScreenState extends State<NewsScreen> {
  late final StockNews _source = widget.source ?? StockNews();
  final _scroll = ScrollController();
  final _reports = <String, NewsReport>{};
  bool _loading = false;
  DateTime? _checked;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _scroll.dispose();
    _source.close();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_loading) return;
    // A refresh may reorder stocks or replace a long article with an error.
    // Keep the new status in view even after scrolling to the last source.
    if (_scroll.hasClients && _scroll.offset > 0) _scroll.jumpTo(0);
    setState(() {
      _loading = true;
      _checked = null;
      _reports.clear();
    });
    final next = widget.stocks.iterator;
    Future<void> worker() async {
      while (mounted && next.moveNext()) {
        final stock = next.current;
        final report = await _source.load(stock);
        if (!mounted) return;
        setState(() => _reports[stock.id] = report);
      }
    }

    await Future.wait([worker(), worker()]);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _checked = DateTime.now();
    });
  }

  @override
  Widget build(BuildContext context) {
    final stocks = widget.stocks.toList();
    int priority(Instrument stock) => _reports[stock.id]?.level?.index ?? 3;
    if (!_loading) {
      stocks.sort((a, b) {
        final order = priority(a).compareTo(priority(b));
        return order == 0 ? a.name.compareTo(b.name) : order;
      });
    }
    final count =
        _reports.values.where((r) => r.level == NewsLevel.review).length;
    final gaps = _reports.values.where((r) => r.unavailable.isNotEmpty).length;
    final title = stocks.length == 1 ? '1 Aktie' : '${stocks.length} Aktien';
    final unavailable = _reports.values.every((r) => r.level == null);
    return Scaffold(
      appBar: AppBar(
        title: const FittedBox(child: Text('Depotnachrichten')),
        actions: [
          IconButton(
            tooltip: 'Nachrichten aktualisieren',
            onPressed: _loading ? null : _refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            controller: _scroll,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
            children: [
              Text(
                  _loading
                      ? 'Abruf · ${_reports.length} von ${stocks.length}'
                      : unavailable
                          ? '$title · Abruf unvollständig'
                          : '$title · $count genauer prüfen',
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 19)),
              const SizedBox(height: 6),
              if (_loading)
                const LinearProgressIndicator()
              else
                Text('Letzter Abruf · ${dateTimeText(_checked!)}',
                    style: _small),
              const SizedBox(height: 10),
              const Text(
                  'Letzte 7 Tage · Bis zu drei Meldungen je Aktie. Die Einordnung beruht auf Überschriften und ist keine Anlageempfehlung.',
                  style: _small),
              if (widget.hasMissing)
                const Text('Für einzelne Positionen fehlen Stammdaten.',
                    style: _warning),
              if (gaps > 0)
                Text('Abruf bei $gaps von ${stocks.length} unvollständig.',
                    style: _warning),
              const SizedBox(height: 16),
              for (final stock in stocks)
                _StockCard(
                    key: ValueKey(stock.id),
                    stock: stock,
                    report: _reports[stock.id]),
              const SizedBox(height: 8),
              const Text(
                  'Auswahl aus deutsch- und englischsprachigen Medien. Die Suche kann Ereignisse übersehen. Aussagen der Herausgeber werden nicht unabhängig geprüft.',
                  style: _small),
              const SizedBox(height: 8),
              const Text(
                  'Google News erhält den Firmennamen und Yahoo Finance das Börsensymbol. Stückzahl und Kaufpreis bleiben auf dem Gerät. Links öffnen sich extern.',
                  style: _small),
              const SizedBox(height: 8),
              const Text(
                  'Google Translate übersetzt englische Überschriften auf dem Gerät. Das Sprachmodell wird bei Bedarf über WLAN geladen (ca. 30 MB). Die verlinkten Artikel bleiben im Original.',
                  style: _small),
            ],
          ),
        ),
      ),
    );
  }
}

const _small = TextStyle(fontSize: 12, height: 1.45, color: AppPalette.muted);
const _warning =
    TextStyle(fontSize: 13, height: 1.45, color: Color(0xFFFFC078));

class _StockCard extends StatelessWidget {
  const _StockCard({required this.stock, required this.report, super.key});
  final Instrument stock;
  final NewsReport? report;

  @override
  Widget build(BuildContext context) {
    final level = report?.level;
    final accent = switch (level) {
      NewsLevel.review => AppPalette.lime,
      NewsLevel.watch => AppPalette.blue,
      NewsLevel.quiet => AppPalette.muted,
      null => report == null ? AppPalette.muted : _warning.color!,
    };
    return Container(
      padding: const EdgeInsets.all(16),
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: AppPalette.surface,
        border: Border.all(color: AppPalette.line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${stock.name} · ${stock.selectedSymbol}',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        const SizedBox(height: 5),
        Text(
            level?.label ??
                (report == null
                    ? 'Suche läuft …'
                    : 'Keine verlässliche Einordnung'),
            style: TextStyle(color: accent, fontWeight: FontWeight.w600)),
        if (report != null && report!.unavailable.isNotEmpty)
          Text('Nicht verfügbar · ${report!.unavailable.join(", ")}',
              style: _warning),
        if (level == NewsLevel.quiet)
          const Text('Keine passenden Treffer in den abgefragten Quellen.',
              style: _small),
        for (final item in report?.items ?? const <NewsItem>[])
          _Article(item: item),
      ]),
    );
  }
}

// A card can move after loading finishes. Bind the future to the individual
// news item so a late translation can never replace a different headline.
class _Headline extends StatefulWidget {
  const _Headline({required this.item, super.key});
  final NewsItem item;

  @override
  State<_Headline> createState() => _HeadlineState();
}

class _HeadlineState extends State<_Headline> {
  late final _translation = NewsTranslation.forArticle(widget.item);
  bool _originalVisible = false;

  void _explainTranslation() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Automatische Übersetzung'),
        scrollable: true,
        content: const Text(
          'Diese App enthält Übersetzungen von Google. Sie können Fehler enthalten. '
          'Für die Einordnung verwenden wir die ursprüngliche Überschrift. '
          'Prüfe wichtige Angaben immer im Original.\n\n'
          'Google schließt jede ausdrückliche oder stillschweigende Gewährleistung '
          'für die Übersetzungen aus. Das betrifft insbesondere Richtigkeit, '
          'Zuverlässigkeit, Marktgängigkeit, Eignung für einen bestimmten Zweck '
          'und die Wahrung der Rechte Dritter.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Schließen'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<NewsTranslation>(
        future: _translation,
        builder: (context, snapshot) {
          final german = snapshot.data?.german;
          final notice = snapshot.data?.notice;
          return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(german ?? widget.item.title,
                    style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        height: 1.35,
                        fontSize: 16)),
                if (snapshot.connectionState == ConnectionState.waiting)
                  const Text('Sprachprüfung auf dem Gerät …', style: _small),
                if (notice != null) Text(notice, style: _warning),
                if (german != null) ...[
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        padding: const EdgeInsets.all(6),
                        child: Image.asset('assets/google_translate.png',
                            width: 176,
                            semanticLabel: 'Übersetzt mit Google Translate'),
                      ),
                      IconButton(
                        tooltip: 'Über die Übersetzung',
                        onPressed: _explainTranslation,
                        icon: const Icon(Icons.info_outline, size: 18),
                      ),
                    ],
                  ),
                  TextButton(
                    onPressed: () =>
                        setState(() => _originalVisible = !_originalVisible),
                    child: Text(_originalVisible
                        ? 'Original ausblenden'
                        : 'Original anzeigen'),
                  ),
                  if (_originalVisible) Text(widget.item.title, style: _small),
                ],
              ]);
        },
      );
}

class _Article extends StatelessWidget {
  const _Article({required this.item});
  final NewsItem item;

  Future<void> _open(BuildContext context) async {
    const channel = MethodChannel('de.elliottvision/news_links');
    final url = item.url.toString();
    try {
      if (await channel.invokeMethod<bool>('open', url) == true) return;
    } on PlatformException {
      // A browser may be unavailable on this device.
    } on MissingPluginException {
      // Links can still be copied on platforms without the Android bridge.
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: const Text('Quelle konnte nicht geöffnet werden.'),
      action: SnackBarAction(
          label: 'Link kopieren',
          onPressed: () => Clipboard.setData(ClipboardData(text: url))),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Divider(height: 26),
      Text('${item.publisher} · ${dateTimeText(item.publishedAt)}',
          style: _small),
      const SizedBox(height: 6),
      _Headline(key: ObjectKey(item), item: item),
      const SizedBox(height: 10),
      if (item.uncertain)
        const Text('Unsicher · Details offen', style: _warning),
      Text('Einordnung · ${item.topic}',
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
      const SizedBox(height: 3),
      Text(item.reason, style: _small),
      if (explainNewsTerm(item.title) case final String term) ...[
        const SizedBox(height: 6),
        Text(term, style: _small),
      ],
      TextButton.icon(
        onPressed: () => _open(context),
        icon: const Icon(Icons.open_in_new_rounded, size: 17),
        label: Text(item.url.host == 'news.google.com'
            ? 'Quelle über Google News öffnen'
            : 'Quelle öffnen'),
      ),
    ]);
  }
}
