import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'forecast_review.dart';
import 'formatters.dart';
import 'models.dart';

class ForecastReviewButton extends StatelessWidget {
  const ForecastReviewButton({
    required this.instrument,
    this.history = const [],
    super.key,
  });

  final Instrument instrument;
  final List<AnalysisResult> history;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
        onPressed: () {
          final relevant = history
              .where((entry) =>
                  entry.instrumentId == instrument.id &&
                  entry.timeframe == instrument.timeframe)
              .toList();
          final result = compute(_review, (instrument, relevant));
          Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => Scaffold(
              appBar: AppBar(title: const Text('Rücktest')),
              body: SafeArea(
                child: FutureBuilder<ForecastReview>(
                  future: result,
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return const Center(
                          child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                            'Der Rücktest ist für diese Reihe nicht möglich. '
                            'Bitte lade den Chart neu.'),
                      ));
                    }
                    if (!snapshot.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    return ForecastReport(
                        instrument: instrument, review: snapshot.data!);
                  },
                ),
              ),
            ),
          ));
        },
        icon: const Icon(Icons.history_rounded),
        label: const Text('Szenarien im Rücktest'),
      );
}

ForecastReview _review((Instrument, List<AnalysisResult>) input) =>
    ForecastReview.run(input.$1, history: input.$2);

class ForecastReport extends StatelessWidget {
  const ForecastReport(
      {required this.instrument, required this.review, super.key});

  final Instrument instrument;
  final ForecastReview review;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final interval = switch (instrument.candleInterval) {
      '5m' => '5 Minuten',
      '30m' => '30 Minuten',
      '1d' => '1 Tag',
      '1wk' => '1 Woche',
      '1mo' => '1 Monat',
      '3mo' => '3 Monate',
      final value => value,
    };
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 36),
      children: [
        Text(instrument.name,
            style: theme.textTheme.headlineSmall
                ?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Text(
            '${instrument.selectedSymbol} · ${instrument.defaultVenue} · ${instrument.timeframe.label}'),
        Text('Kerze · $interval', style: theme.textTheme.bodySmall),
        const SizedBox(height: 24),
        if (review.problem != null)
          Text(review.problem!)
        else ...[
          Text('Kam das Ziel zuerst?', style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          const Text('Der Test prüft beide Richtungen getrennt. Ein Treffer '
              'zählt, wenn der Kurs innerhalb der nächsten fünf Kerzen das Ziel '
              'vor der Ungültigkeitsmarke erreicht.'),
          const SizedBox(height: 12),
          for (final kind in [ScenarioKind.bullish, ScenarioKind.bearish])
            _DirectionCard(kind: kind, review: review),
          Text(
              '${review.trials.length ~/ 2} Testfenster · '
              '${shortDate(review.trials.first.origin)} bis '
              '${shortDate(review.trials.last.origin)}',
              style: theme.textTheme.bodySmall),
          const SizedBox(height: 18),
          Text('Gespeicherte Analysen', style: theme.textTheme.titleMedium),
          const SizedBox(height: 6),
          if (review.saved.isEmpty &&
              review.pending == 0 &&
              review.incompatible == 0)
            const Text('Noch keine passende Analyse für diesen Wert, '
                'Handelsplatz und Zeitraum gespeichert.')
          else ...[
            const Text('Hier gelten die ursprünglich gespeicherten Marken. '
                'Gezählt wird ab der ersten vollständigen Kerze nach der Analyse.'),
            if (review.pending > 0)
              Text('Warten auf fünf Folgekerzen · ${review.pending}'),
            if (review.incompatible > 0)
              Text('Datenbasis nicht vergleichbar · ${review.incompatible}'),
            for (final trial in review.saved.take(10)) _TrialRow(trial: trial),
            if (review.saved.length > 10)
              const Text(
                  'Angezeigt werden die zehn jüngsten geprüften Szenarien.'),
          ],
          const SizedBox(height: 16),
          const Divider(),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Wie wird geprüft?'),
            children: [
              const Text('Nach den ersten 20 Kerzen berechnet die App alle '
                  'fünf Kerzen neue Szenarien. Dafür kennt das Modell nur die bis '
                  'dahin vorliegenden Kurse. Die jüngste Kerze bleibt außen vor, '
                  'weil sie noch laufen kann. Die Testzeiträume überschneiden sich nicht.'),
              const SizedBox(height: 10),
              const Text('Offen heißt, dass die fünf Kerzen keine der Marken '
                  'erreicht haben. Bei unklarer Reihenfolge berührte dieselbe '
                  'Kerze beide Marken, ohne dass bereits die Eröffnung entschied. '
                  'Beide Fälle zählen mit. Lag die Ungültigkeitsmarke schon beim '
                  'Start auf der falschen Seite des Kurses oder genau auf ihm, '
                  'weist die App das Szenario getrennt aus.'),
              const SizedBox(height: 10),
              Text('Daten · ${instrument.dataSource}. Rückwirkende '
                  'Kursbereinigungen und Datenlücken können das Ergebnis beeinflussen. '
                  'Der Test misst Kursbewegungen auf einheitlicher Währungsbasis. '
                  'Wechselkursverläufe und Handelskosten bleiben unberücksichtigt.'),
              const SizedBox(height: 12),
            ],
          ),
          const SizedBox(height: 8),
          const Text('Die Ergebnisse beschreiben diesen Kursausschnitt. '
              'Die Modellgewichte sind relative Bewertungen. Aus ihnen '
              'lässt sich keine gesicherte Trefferwahrscheinlichkeit ableiten.'),
        ],
      ],
    );
  }
}

class _DirectionCard extends StatelessWidget {
  const _DirectionCard({required this.kind, required this.review});

  final ScenarioKind kind;
  final ForecastReview review;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final data = review.summary(kind);
    final rows = review.trials.where((trial) => trial.kind == kind).toList();
    final count = data.eligible;
    final share = data.confirmedShare;
    final caption = count == 0
        ? 'Keine gültige Ausgangslage'
        : '${data.hits} von $count · Ziel zuerst';
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: theme.colorScheme.surface,
      shape: RoundedRectangleBorder(
          side: BorderSide(color: theme.dividerColor),
          borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 2),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(kind.label,
              style: theme.textTheme.titleMedium?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(caption,
              style: theme.textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          if (count >= 10 && share != null) ...[
            LinearProgressIndicator(
                value: share,
                minHeight: 6,
                borderRadius: BorderRadius.circular(4)),
            const SizedBox(height: 6),
            Text('${number(share * 100, digits: 1)} % bestätigte Treffer'),
          ] else if (count > 0)
            const Text(
                'Weniger als zehn Fälle. Für eine Quote ist das zu wenig.'),
          const SizedBox(height: 8),
          Text(
              'Zuerst ungültig · ${data.count(ForecastOutcome.invalidatedFirst)}'),
          Text('Offen · ${data.count(ForecastOutcome.neither)}'),
          Text('Reihenfolge unklar · ${data.ambiguous}'),
          if (data.excluded > 0)
            Text('Beim Start ungültig und daher ausgeschlossen · '
                '${data.excluded} von ${rows.length}'),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Gewichte und Beispiele'),
            children: [
              const Text('Bestätigte Treffer je Modellgewicht'),
              for (final (label, lower, upper) in [
                ('unter 25 %', 0, 25),
                ('25 bis 49 %', 25, 50),
                ('ab 50 %', 50, 101),
              ])
                Builder(builder: (context) {
                  final group = ForecastSummary(
                      rows.where((r) => r.weight >= lower && r.weight < upper));
                  return Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                          '$label · ${group.eligible == 0 ? "keine Fälle" : "${group.hits} von ${group.eligible}"}'));
                }),
              const Divider(height: 22),
              const Text('Jüngste Testfälle mit Datum der letzten Modellkerze'),
              for (final trial in rows.reversed.take(3))
                _TrialRow(trial: trial),
              const SizedBox(height: 8),
            ],
          ),
        ]),
      ),
    );
  }
}

class _TrialRow extends StatelessWidget {
  const _TrialRow({required this.trial});
  final ForecastTrial trial;
  @override
  Widget build(BuildContext context) {
    final outcome = switch (trial.outcome) {
      ForecastOutcome.targetFirst => 'Ziel zuerst',
      ForecastOutcome.invalidatedFirst => 'Zuerst ungültig',
      ForecastOutcome.ambiguous => 'Reihenfolge unklar',
      ForecastOutcome.neither => 'Offen',
      ForecastOutcome.invalidAtStart => 'Am Start ungültig',
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('${trial.kind.label} · ${dateTimeText(trial.origin)}'),
        Text('$outcome · Gewicht ${trial.weight} %',
            style: const TextStyle(fontWeight: FontWeight.bold)),
        if (trial.outcome != ForecastOutcome.invalidAtStart)
          Text('Ziel ${percentage(trial.targetChange, signed: true)} · '
              'Ungültig ab ${percentage(trial.invalidationChange, signed: true)}'),
      ]),
    );
  }
}
