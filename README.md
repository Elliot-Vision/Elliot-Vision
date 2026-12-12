# Elliott Vision – Android Beta 0.5.0

Elliott Vision ist eine Flutter-App zum transparenten Vergleichen mehrerer
Elliott-Wellen-Szenarien. Version 0.5.0+8 baut auf dem Entwicklungsstand
`914d95d` mit Price Action, Testbereich und Kraken-Kursen auf.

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
enthält keinen API-Schlüssel.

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

Die vollständige Schritt-für-Schritt-Anleitung steht in
[`GITHUB-CODEMAGIC-ANLEITUNG.md`](GITHUB-CODEMAGIC-ANLEITUNG.md). Zuerst läuft
der Workflow **1 - Code prüfen**, danach wird einmalig ein fester privater
Signierschlüssel eingerichtet und künftig **3 - Signiertes Android-Release**
verwendet.

## Sicherheit und Updates

- Die App benötigt keine `.env`-Datei und keine eingebetteten API-Schlüssel.
- Niemals einen API-Schlüssel in Flutter-Code, APK oder GitHub speichern.
- Der private Android-Keystore wird nur in Codemagic hinterlegt und zusätzlich
  offline gesichert; er gehört niemals in das Repository.

Persönliche Android-Beta · Version `0.5.0+8` · 12. Dezember 2026
