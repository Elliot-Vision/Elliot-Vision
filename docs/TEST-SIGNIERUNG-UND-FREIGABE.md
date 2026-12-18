# Test-Signierung und noch benötigte externe Schritte

## Updatefähige Test-APKs

Der Codemagic-Workflow `android-test-signed` verwendet ausschließlich die
Code-Signing-Identität `elliott_vision_test_keystore`. Sie ist eingerichtet.
Keystore und Passwörter nicht ins Repository oder in den Chat schreiben.

Nach Einrichtung immer diesen Workflow und denselben Keystore verwenden.
Debug-APKs werden damit ebenfalls fest signiert; Versionscodes steigen mit der
Codemagic-Buildnummer (1000 + BUILD_NUMBER). Die bisherige `android-check`-APK
bleibt ein Build ohne feste Update-Identität und ist kein Ersatz dafür.

Referenz für Folgeupdates ist die signierte Version 0.5.0, Build 1003.
Das Paket muss `de.elliottvision.elliott_vision` und der SHA-256-Fingerabdruck
des Zertifikats
`b28250769be6f96ec8fcc93f9c11fba65c29ada512cfe384340d95a19f97f097`
bleiben. Die neue Buildnummer muss höher sein. Bei einem Konflikt die
Installation abbrechen und die vorhandene App behalten. Details stehen in
der [Android-Abnahme](ANDROID-ABNAHME.md).

Quelle: https://docs.codemagic.io/yaml-code-signing/signing-android/

## Unabhängige Datenprüfung (EV-017)

`python tool/validate_reference_data.py export.csv referenz.csv --tolerance 0.01`
vergleicht Zeitpunkte und Währungen, Schlusskurse und optional OHLC-Werte.
CSV-Spalten: `symbol,timestamp,currency,close`, optional `open,high,low`.
Zeitstempel müssen eine Zeitzone enthalten. Quelle, Handelsplatz, Intervall,
FX-Bezug und Split-/Dividendenbereinigung müssen vor einem Vergleich passen.

Die [erste breitere US-Stichprobe](REFERENZPRUEFUNG.md) prüft 30 Aktien
über 13 Handelstage. Ein Abgleich mit unabhängig bestätigten Primärdaten,
anderen Handelsplätzen sowie Intraday- und Devisenkursen steht aus.

## Entscheidungen vor öffentlicher Veröffentlichung

- Marktdatenanbieter mit kommerziellen Nutzungsrechten auswählen und Vertrag klären.
- Referenzquelle und Golden Dataset bereitstellen und den Datenvergleich durchführen.
- Release-Keystore dauerhaft sichern und einen signierten Release-Build prüfen.
- Betreiberangaben für Impressum, Datenschutz und Store-Einreichung bereitstellen;
  tatsächliche Datenflüsse und Risikohinweise prüfen und freigeben.
- Aktuelle App auf Android abnehmen und Produktionsversion gesondert prüfen.
- Die [Signierschlüssel](https://developer.android.com/studio/publish/app-signing)
  und [Versionscodes](https://developer.android.com/studio/publish/versioning)
  für die spätere Verteilung festlegen. Bei abweichendem Signierschlüssel
  ist ein Übergang von der Test-APK zu planen.
- Bei Google Play die [Angaben zur Datensicherheit](https://support.google.com/googleplay/android-developer/answer/10787469?hl=de)
  anhand der tatsächlichen Datenflüsse einschließlich Nachrichtensuche erstellen.

Diese Entscheidungen, Verträge, Zugangsdaten und Geräteprüfungen sind nicht durch
Code allein erledigt und bleiben ausdrücklich offen.
