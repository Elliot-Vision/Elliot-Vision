part of 'screens.dart';

String _purchaseNumber(double value) {
  // Avoid introducing binary rounding digits in the edit form for large
  // numbers. Very small quantities need a decimal rather than an exponent.
  final plain = value.toString();
  final decimal = plain.contains('e') || plain.split('.').last.length > 12
      ? value.toStringAsFixed(12)
      : plain;
  return decimal.replaceFirst(RegExp(r'\.?0+$'), '').replaceAll('.', ',');
}

String _purchasePrice(double price) =>
    double.parse(price.toStringAsFixed(2)) == price
        ? euro(price)
        : '${_purchaseNumber(price)} €';

String _unitPrice(double price) => price.abs() < .01 && price != 0
    ? '${_purchaseNumber(price)} €'
    : euro(price);

class _PositionCard extends StatelessWidget {
  const _PositionCard({required this.position});

  final PortfolioPosition position;

  @override
  Widget build(BuildContext context) {
    final instrument = position.instruments.firstOrNull;
    final count = position.purchases.length;
    return _SurfaceCard(
      key: ValueKey('position-${position.key}'),
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => _PositionDetails(initial: position),
      )),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          if (instrument != null) ...[
            _TickerBadge(ticker: instrument.ticker),
            const SizedBox(width: 12),
          ],
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(
                    instrument?.name ??
                        position.isin ??
                        position.purchases.first.instrumentId,
                    style: const TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 3),
                Text(
                    '${_purchaseNumber(position.quantity)} Stück · ${count == 1 ? "1 Kauf" : "$count Käufe"}',
                    style:
                        const TextStyle(color: AppPalette.muted, fontSize: 12)),
              ])),
          const Icon(Icons.chevron_right_rounded, color: AppPalette.muted),
        ]),
        const Divider(height: 28),
        _PositionMetrics(position: position),
        const SizedBox(height: 12),
        Text(
            instrument == null || position.currentValueEuro == null
                ? 'Aktueller Kurs fehlt'
                : position.instruments.length == 1
                    ? 'Kursstand ${dateTimeText(instrument.dataTimestamp)} · ${instrument.dataSource}'
                    : 'Bewertung je Handelsplatz · Kurse in den Details',
            style: const TextStyle(color: AppPalette.muted, fontSize: 11)),
      ]),
    );
  }
}

class _PositionMetrics extends StatelessWidget {
  const _PositionMetrics({required this.position});

  final PortfolioPosition position;
  @override
  Widget build(BuildContext context) {
    final gain = position.resultEuro;
    final percent = position.resultPercent;
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(
          child: _DarkMetric(
              label: 'Ø EINSTAND',
              value: _unitPrice(position.averageEntryEuro))),
      Expanded(
          child: _DarkMetric(
              label: 'WERT',
              value: position.currentValueEuro == null
                  ? '–'
                  : euro(position.currentValueEuro!))),
      Expanded(
          child: _DarkMetric(
        label: 'ERGEBNIS',
        value: gain == null || percent == null
            ? '–'
            : '${gain >= 0 ? "+" : ""}${euro(gain)} · ${percentage(percent, signed: true)}',
        valueColor: gain == null
            ? AppPalette.muted
            : gain >= 0
                ? AppPalette.lime
                : AppPalette.red,
      )),
    ]);
  }
}

class _PositionDetails extends StatelessWidget {
  const _PositionDetails({required this.initial});

  final PortfolioPosition initial;
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final position = portfolioPositions(state.holdings, state.instrumentById)
        .where((p) => p.key == initial.key)
        .firstOrNull;
    final instrument = position?.instruments.firstOrNull;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Positionsdetails'),
        actions: [
          if (instrument != null)
            IconButton(
              tooltip: 'Weiteren Kauf hinzufügen',
              onPressed: () => _showAddHoldingSheet(context, state,
                  forInstrument: instrument),
              icon: const Icon(Icons.add_rounded),
            ),
        ],
      ),
      body: position == null
          ? const SizedBox.shrink()
          : SafeArea(
              child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
              children: [
                Text(instrument?.name ?? position.purchases.first.instrumentId,
                    style: Theme.of(context)
                        .textTheme
                        .headlineSmall
                        ?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 5),
                Text(
                    [
                      if (instrument != null) instrument.assetType.label,
                      if (position.isin != null) 'ISIN ${position.isin}',
                      if (position.isin == null &&
                          instrument?.assetType == AssetType.stock)
                        'ISIN nicht verfügbar',
                    ].join(' · '),
                    style: const TextStyle(color: AppPalette.muted)),
                const SizedBox(height: 20),
                const _SectionTitle(title: 'Gesamtposition'),
                const SizedBox(height: 10),
                _SurfaceCard(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text('${_purchaseNumber(position.quantity)} Stück',
                          style: Theme.of(context).textTheme.titleLarge),
                      const SizedBox(height: 4),
                      Text(
                          'Investiert ${euro(position.investedEuro)} · davon ${euro(position.feesEuro)} Kaufgebühren',
                          style: const TextStyle(
                              fontSize: 13, color: AppPalette.muted)),
                      const Divider(height: 28),
                      _PositionMetrics(position: position),
                      const SizedBox(height: 10),
                      const Text(
                          'Einstand und Ergebnis enthalten die Kaufgebühren.',
                          style:
                              TextStyle(fontSize: 12, color: AppPalette.muted)),
                    ])),
                if (position.currentValueEuro == null)
                  const _StatusNotice(
                      icon: Icons.info_outline,
                      text:
                          'Der Kurs ist unvollständig. Wert und Ergebnis sind derzeit nicht verfügbar.'),
                for (final quote in position.instruments) ...[
                  const SizedBox(height: 14),
                  _SurfaceCard(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text('${quote.selectedSymbol} · ${quote.defaultVenue}',
                            style:
                                const TextStyle(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 4),
                        Text(
                            '${_unitPrice(quote.euroPrice)} · ${dateTimeText(quote.dataTimestamp)}'),
                        Text(quote.dataSource,
                            style: const TextStyle(
                                fontSize: 12, color: AppPalette.muted)),
                        const SizedBox(height: 10),
                        FilledButton.tonalIcon(
                          onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                  builder: (_) =>
                                      AnalysisScreen(instrument: quote))),
                          icon: const Icon(Icons.show_chart_rounded),
                          label: const Text('Analyse öffnen'),
                        ),
                      ])),
                ],
                const SizedBox(height: 22),
                _SectionTitle(
                    title: 'Einzelkäufe',
                    trailing: '${position.purchases.length}'),
                for (final purchase in position.purchases) ...[
                  const SizedBox(height: 10),
                  _SurfaceCard(
                      key: ValueKey(purchase.id),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(children: [
                              Expanded(
                                  child: Text(shortDate(purchase.purchaseDate),
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w800))),
                              IconButton(
                                  tooltip: 'Kauf bearbeiten',
                                  icon: const Icon(Icons.edit_outlined),
                                  onPressed: () => _showAddHoldingSheet(
                                      context, state,
                                      editing: purchase)),
                              IconButton(
                                  tooltip: 'Kauf löschen',
                                  icon:
                                      const Icon(Icons.delete_outline_rounded),
                                  onPressed: () =>
                                      _delete(context, state, purchase)),
                            ]),
                            if (position.instruments.length > 1)
                              Text(state
                                      .instrumentById(purchase.instrumentId)
                                      ?.defaultVenue ??
                                  purchase.instrumentId),
                            Text(
                                '${_purchaseNumber(purchase.quantity)} Stück × ${_purchasePrice(purchase.purchasePriceEuro)}'),
                            Text(
                                'Kaufgebühren ${euro(purchase.purchaseFeeEuro)}',
                                style:
                                    const TextStyle(color: AppPalette.muted)),
                            const SizedBox(height: 6),
                            Text('Gesamt ${euro(purchase.investedEuro)}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold)),
                            if (purchase.note.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Text(purchase.note,
                                  style:
                                      const TextStyle(color: AppPalette.muted)),
                            ]
                          ])),
                ],
              ],
            )),
    );
  }

  Future<void> _delete(
      BuildContext context, AppState state, Holding purchase) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Kauf löschen?'),
        content: Text(
            'Eintrag vom ${shortDate(purchase.purchaseDate)} über ${euro(purchase.investedEuro)} aus dem Depot entfernen?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Abbrechen')),
          TextButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Löschen')),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await state.removeHolding(purchase.id);
    } on Object {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Löschen fehlgeschlagen. Bitte erneut versuchen.')));
      }
      return;
    }
    if (!context.mounted || ModalRoute.of(context)?.isCurrent != true) return;
    if (!portfolioPositions(state.holdings, state.instrumentById)
        .any((p) => p.key == initial.key)) {
      Navigator.of(context).pop();
    }
  }
}
