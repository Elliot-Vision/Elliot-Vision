# Android-Abnahme auf dem Testgerät

Die folgenden Prüfungen stehen auf einem Android-Gerät aus. Pro Durchlauf
Gerät, Android-Version, neue Buildnummer und Ergebnis festhalten.

- [ ] **Update ab Build 1003.** In der signierten Testversion einen Depotwert
  und eine gespeicherte Analyse vormerken. Die neue signierte APK über die
  vorhandene App installieren. Android muss ein Update anbieten. Bei einem
  Signaturkonflikt abbrechen und die App installiert lassen. Nach dem Start
  Depot, Historie und Einstellungen mit dem vorherigen Stand vergleichen.
- [ ] **Nachrichten (EV-024).** Eine Aktie mit aktuellen Meldungen wählen.
  Quelle und Datum prüfen, einen Artikel öffnen und über „Zurück“ zur App
  wechseln. Bei einem anderen Wert dürfen keine Meldungen des ersten
  Instruments stehen bleiben. Offline erneut laden und den Hinweis prüfen.
- [ ] **Charts.** In Testbereich, Analyse und Historie zoomen, verschieben,
  zurücksetzen und vertikal scrollen. Mit einem Finger länger ablesen und
  die Richtung wechseln. Kurse und Projektionswerte müssen dem Finger folgen.
  Szenarien und Zonen antippen, Details prüfen und den Zeitraum wechseln.
- [ ] **Price Action.** Zwischen Elliott-Wellen und Price Action wechseln.
  Bei Demo- und echten Kursdaten mehrere Zeiträume prüfen. Öffnung, Hoch,
  Tief und Schluss der angezeigten Kerze vergleichen. Bei alten Analysen
  ohne OHLC-Daten den Hinweis und die Möglichkeit zum Neuladen prüfen.
- [ ] **Gerätemeldungen.** In der Analyse über die Glocke ein Ereignis
  aktivieren. Bei verweigerter Android-Berechtigung den lokalen Verlauf
  prüfen. Anschließend die Berechtigung erteilen. Bei geöffneter App erst
  eine Vergleichsbasis und dann passende neue Kursstände laden. Erst ein
  ausgelöstes Ereignis sollte eine Meldung erzeugen.
- [ ] **Warmstart und Kaltstart.** Zwei verschiedene Meldungen erzeugen.
  Die erste bei laufender App antippen, die zweite nach dem Schließen der
  App bei beendetem Prozess. Jeweils Instrument, Zeitraum und gespeicherten
  Kursstand prüfen. Beim erneuten Öffnen über die App-Übersicht darf sich
  derselbe Hinweis nicht nochmals öffnen.
