# Elliott Vision 0.7.0 für Android

Die Android-Beta verwendet das native Crashlytics-SDK im Projekt `elliott-vision`.
Der Paketname bleibt `de.elliottvision.elliott_vision`. Es gibt keine neuen
Benutzerkonten, keine Analytics-Integration und keine Cloud-Kopie des Depots.

## Update von 0.6.1 (1006)

In Codemagic **4 - Updatefaehige Test-APK (fester Test-Key)** verwenden.
Der Workflow verwendet den vorhandenen Testschlüssel. Er erwartet die
Android-Konfiguration als kompaktes JSON in der geschützten App-Variable
`EV_GOOGLE_SERVICES_JSON` der Gruppe `ev_firebase_android`. Die Datei
`google-services.json` gehört nicht ins Repository. Der Build kontrolliert
Projekt, Android-App und Paket vor der Kompilierung. Danach prüft
`tool/verify_update.py` die APK auf das Zertifikat von 1004, eine höhere
Buildnummer als 1006, die Firebase-App-ID und das Crashlytics-SDK.

Nur die APK eines erfolgreichen Update-Workflows über die vorhandene App
installieren. Bei einer Signaturwarnung abbrechen und die vorhandene App
behalten. Bisherige Daten bleiben lesbar. Neue Felder für Gebühren und
Hintergrundprüfungen sind optional. Der separate Prüfworkflow
ohne festen Schlüssel dient nur der Entwicklung.

## Funktionsprüfung

Unter **Wissen → Daten und Risiken** stehen die Hinweise zur Datenverarbeitung.
Die Kursabfragen für Depot, Favoriten und Chart-Hinweise teilen sich im
Vordergrund einen Fünf-Minuten-Timer. Bei längerer Pause prüft die App beim
Zurückkehren erneut. Es gibt keinen Serverdienst für geschlossene Apps.

Android-Abstürze erfasst Crashlytics direkt. Die Dart-Schnittstelle meldet
unbehandelte Fehler als nicht schwerwiegende Ereignisse. Sie übergibt die
Quelle, den Fehlertyp und maximal 32 Stackframes aus dem App-Paket. Sie
verwirft Freitext, Eingaben und externe Dateipfade. Das native SDK erfasst
zusätzlich technische Diagnosedaten.

Für einen separaten Emulator kann eine lokale Kopie mit einer passenden
`google-services.json` neben `pubspec.yaml` verwendet werden. Dazu wie in
`codemagic.yaml` die Android-Vorlage mit Flutter 3.44.0 erzeugen, anschließend
`python3 tool/configure_android_ci.py` und `flutter pub get --enforce-lockfile`
ausführen. Nur für diesen Test `flutter build apk --debug --dart-define=EV_CRASH_TEST=true`
verwenden. Zweimal starten und in der Firebase-Konsole das nicht schwerwiegende
Ereignis „Test / StateError“ prüfen. Im normalen Update ist der Testschalter aus.
