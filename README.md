# Elliott Vision – private Android-Beta 0.7.0

[Firebase, Fehlerberichte und Update-Prüfung](FIREBASE.md) · Basis 0.6.1 (1006).

Elliott Vision ist eine Flutter-App zum transparenten Vergleichen mehrerer
Elliott-Wellen-Szenarien. Version 0.7.0 baut auf dem Entwicklungsstand
`a09109d` auf und liest bisherige Käufe und Alarme weiter ein.
Unter **Wissen → Daten und Risiken** erklärt
die App die lokalen Daten, externen Abrufe und Grenzen der Auswertung.

## Depot und Einzelkäufe

Ein Tipp auf eine Position öffnet eine eigene Seite. Sie zeigt die Gesamtsumme
und die einzelnen Käufe. Käufe lassen sich hinzufügen, bearbeiten oder löschen.
Zurück führt wieder ins Depot. Die App gruppiert nach gültiger ISIN, sonst nach
der bisherigen Instrument-ID. Die Bewertung nutzt den Kurs des jeweiligen
Handelsplatzes. Fehlt ein Kurs, bleibt die Bewertung als unvollständig erkennbar.

Die optionale Kaufgebühr fällt einmal pro Kauf an. Zwei Aktien zu je 100 € mit
3 € Gebühr ergeben 203 € Einsatz und einen Einstand von 101,50 € pro Stück.
Die Gebühr verringert auch das angezeigte Ergebnis. Alte Käufe starten mit 0 € Gebühr.

## Szenarien im Rücktest

In der Analyse vergleicht **Szenarien im Rücktest** bullische und bärische
Verläufe getrennt. Ab 20 Kerzen berechnet die App alle fünf Kerzen mit den
bis dahin verfügbaren Daten neue Szenarien. Sie prüft, welche Marke in den
folgenden fünf Kerzen zuerst erreicht wurde. Die jüngste, möglicherweise
laufende Kerze bleibt außen vor. Die Zeitfenster überschneiden sich nicht.

Offene und mehrdeutige Fälle sind keine Treffer. Bereits beim Start ungültige
Szenarien stehen separat. Erst ab zehn gültigen Fällen erscheint eine Quote.
Die App stellt auch die Modellgewichte und passende gespeicherte Analysen mit
den damaligen Marken dar. Rückwirkende Kursbereinigungen und Datenlücken können
die Ergebnisse beeinflussen. Die Auswertung misst weder Rendite noch künftige
Treffsicherheit. Öffentliche Stichprobe mit `dart tool/check_forecast_review.dart`.

## Depotnachrichten

Unter **Depot → Depotnachrichten** fragt die App für jede Aktie den
Firmennamen bei Google News und das gewählte Börsensymbol bei Yahoo Finance ab.
Beim Öffnen und bei manueller Aktualisierung werden jeweils zwei Aktien
gleichzeitig geprüft. Mehrere Käufe derselben Aktie werden zusammengefasst.
ETFs und Kryptowährungen bleiben außen vor.

Der Filter berücksichtigt nur Meldungen der letzten sieben Tage aus einer
festen Auswahl von Herausgebern. Er prüft Quelle, HTTPS-Link, Firmenbezug und
Ereignis. Je Aktie erscheinen höchstens drei Meldungen. Gleiche Links,
sehr ähnliche Überschriften und mehrfache Berichte zu ausgewählten
Finanzereignissen innerhalb von 48 Stunden werden zusammengefasst.

- **Genauer prüfen** weist z. B. auf Geschäftszahlen oder eine Gewinnwarnung hin.
- **Weiter beobachten** kennzeichnet u. a. strategische oder unsichere Meldungen.
- **Aktuell keine wesentlichen Neuigkeiten** erscheint nur, wenn beide Abfragen
  funktioniert haben und die Auswahl leer bleibt. Abruffehler sind sichtbar.

Die Einordnung nutzt Überschriften und Metadaten. Sie kann Ereignisse
übersehen oder falsch einordnen. Der Quellenlink öffnet den Artikel extern,
bei Google News über dessen Weiterleitung. Veröffentlichungszeit und letzter
Abruf sind getrennt. Es werden keine Artikel, Depotmengen oder Kaufpreise an
einen eigenen Analysedienst geschickt. Bei aktivierten Unternehmensmeldungen
speichert der lokale Verlauf die Einordnung, Quelle und Zeit der Meldung.

Englische Überschriften übersetzt Google ML Kit auf dem Gerät ins Deutsche.
Das Sprachmodell wird bei Bedarf über WLAN geladen. Die App erklärt häufige
Fachbegriffe und bietet die Originalüberschrift zum Vergleich an. Bei fehlendem
Modell oder erkannten Widersprüchen etwa bei Beträgen oder Verneinungen zeigt
sie das Original. Verlinkte Artikel verbleiben beim Herausgeber.
Das Google-Translate-Kennzeichen folgt den
[ML-Kit-Hinweisen](https://developers.google.com/ml-kit/language/translation/translation-terms)
und den [Vorgaben zur Kennzeichnung](https://docs.cloud.google.com/translate/attribution).

Ein optionaler Live-Test mit fünf öffentlichen Beispielaktien ist mit
`dart run tool/check_stock_news.dart` möglich. Weitere Prüfungen sind im
[Kursvergleich](docs/REFERENZPRUEFUNG.md) und in der
[Android-Abnahme](docs/ANDROID-ABNAHME.md) beschrieben.

## Chart-Hinweise

In der **Analyse** öffnet die Glocke die Einstellungen für das Instrument.
Wähle die Ereignisse aus und tippe auf **Speichern**. Unter **Entdecken**
und **Historie** öffnet die Glocke den Verlauf und die Liste **Aktiv**.
Dort lassen sich die Kurse manuell prüfen, die Einstellungen ändern und
Hinweise durch Abwählen aller Ereignisse ausschalten.

Die erste geeignete Kursmeldung je Handelsplatz und Zeitraum bildet die
Vergleichsbasis. Weitere Aktualisierungen prüfen Einstieg, Ausstieg, Kursziel,
Stop, Invalidierung, Hauptszenario, Wellenzählung und Szenariogewichte.
Die Voreinstellungen sind 2 % Verschiebung, 10 Prozentpunkte Änderung der
Gewichtung und 30 Minuten Mindestabstand je Ereignis und Chart. Alle
Ereignisse und Android-Gerätemeldungen sind anfangs ausgeschaltet.

Bei geöffneter App wird die zuletzt geladene Ansicht je aktivem Instrument
alle fünf Minuten abgerufen. Auch manuelle Kursabrufe lösen die Prüfung aus.
Während einer Pause können zwischenzeitliche Kursbewegungen unentdeckt bleiben.
Für jede Aktie lässt sich zusätzlich **Wichtige Unternehmensmeldungen** aktivieren.
Nur neue, als wesentlich eingeordnete Meldungen ohne Unsicherheitsmarkierung
lösen Hinweise aus. Antippen öffnet die Nachrichten dieser Aktie.

**Auch auf dem Gerät anzeigen** und **Auch im Hintergrund prüfen** schalten
für diesen Wert einen Android-Auftrag mit Internetzugang ein. Android entscheidet,
wann er abläuft, frühestens im 15-Minuten-Takt. Energiesparen, fehlendes Netz
oder erzwungenes Beenden können ihn verzögern oder verhindern. Mobile Daten können
anfallen. Während der **Ruhezeit** stehen neue Hinweise nur im Verlauf.

Ein Tipp auf eine Meldung öffnet den zugehörigen Chart im ursprünglichen
Zeitraum. Die letzten 100 Meldungen bleiben mit dem damaligen Kursstand lokal
gespeichert. Die Bewertung unter **Daten & Nachvollziehbarkeit** erklärt,
wann die App Hinweise aussetzt. [Prüfregeln und Stichproben](docs/DATENQUELLEN.md)

## Funktionen

- Online-Suche nach Name, Ticker und ISIN sowie Filter für Aktie, ETF und Krypto
- Originalkurs, Euro-Umrechnung, Kurszeitpunkt, Verzögerung und Handelsplatz
- sieben Chart-Zeiträume mit neu geladenen 5-Minuten- bis Monatsdaten
- beschriftete X-/Y-Achsen, ATH/ATL-Abstände und aktueller Kurs
- adaptive ZigZag-Wendepunkterkennung und explizite Elliott-Regelprüfung
- historische Wellenmarker sowie überlagerbare bullische, neutrale und
  bärische Zählungen
- Haupt- und Alternativszenarien mit Prozentwert, Score und Faktoren
- Einstieg, Ausstieg, Ziel, Stop-Loss, Invalidierung und Chance/Risiko
- getrennte Ansichten für Elliott-Wellen und Price Action
- Favoriten und Depot mit eigener Suche, Kaufdatum, Kaufpreis und Stückzahl
- aktueller Depotwert sowie Gewinn/Verlust in Euro und Prozent
- Depotwerte und Favoriten direkt analysierbar
- automatische Aktualisierung beim Start, Aktualisieren-Button und Pull-to-refresh
- vollständige Analyse-Snapshots mit damaligem Instrument- und Kursstand
- durchsuchbare Wissensdatenbank mit mindestens 35 Begriffen
- durchgängiger Dark Mode im minimalistischen Finanz-App-Design
- atomare lokale Datendatei mit Sicherung und Migration der bisherigen Daten
- feste, außerhalb von GitHub verwaltete Android-Release-Signierung
- reproduzierbarer Codemagic-Build mit Flutter 3.44.0 und eingecheckter
  Abhängigkeits-Lockdatei

## Transparenz und Grenzen

Die Prozentwerte sind normalisierte Plausibilitäts-Scores eines lokalen,
deterministischen Regelwerks. Sie sind keine garantierten statistischen
Wahrscheinlichkeiten und keine Anlageberatung. Die App nutzt kein LLM und
benötigt für die Kursabfrage keinen privaten API-Schlüssel.

Die persönliche Beta nutzt öffentlich erreichbare Datenendpunkte. Quelle,
Zeitstempel und Verzögerung bleiben sichtbar; bei Ausfällen greift die App auf
den letzten gespeicherten Stand zurück. Details stehen in
[`docs/DATENQUELLEN.md`](docs/DATENQUELLEN.md). Für einen öffentlichen Release
ist ein lizenzierter Marktdatenanbieter erforderlich.

## Projektstruktur

```text
lib/
  main.dart
  src/
    analysis_engine.dart    Pivot-Erkennung, Elliott-Regeln und Szenarien
    app.dart                Dark-Mode-Theme und App-Scope
    app_state.dart          Suche, Depot, Favoriten und Historie
    alert_screens.dart      Konfiguration, Verlauf und Chart-Navigation
    chart_alerts.dart       Vergleich, Schwellen und Duplikatschutz
    device_alerts.dart      Android-Berechtigung, Zustellung und Antippen
    quote_quality.dart      Kursalter, Handelszeit und Eignung für Hinweise
    chart.dart              Zeit-/Kursachsen und Szenario-Overlays
    demo_data.dart          Repository-Vertrag und Offline-Testdaten
    knowledge_data.dart     durchsuchbare Wissensdatenbank
    live_market_data.dart   Suche, ISIN, Kurse, Zeitreihen und FX
    local_store.dart        atomare Persistenz, Sicherung und Migration
    models.dart             Asset-, Kurs-, Szenario- und Snapshotmodelle
    screens.dart            vollständige Oberfläche
test/                       automatisierte Kern- und Widgettests
docs/                       Architektur, Datenquellen und Umsetzungsstatus
tool/                       reproduzierbare Android-/Signierkonfiguration
codemagic.yaml              Test-, Schlüssel- und Release-Workflows
pubspec.lock                festgeschriebene Paketversionen und Prüfsummen
```

## Android-APK mit Codemagic bauen

Für Updates der persönlichen Beta ab Build 1003 immer den Workflow
**4 – Updatefaehige Test-APK (fester Test-Key)** verwenden. Der
[Signierleitfaden](docs/TEST-SIGNIERUNG-UND-FREIGABE.md) beschreibt den
Unterschied zur späteren öffentlichen Version.

## Sicherheit und Updates

- Codemagic bindet die Firebase-Android-Konfiguration beim Build ein.
- Private Zugangsdaten gehören weder in die App noch ins Repository.
- Der private Android-Keystore wird nur in Codemagic hinterlegt und zusätzlich
  offline gesichert; er gehört niemals in das Repository.

Persönliche Android-Beta · Version `0.7.0` · 19. Dezember 2026
