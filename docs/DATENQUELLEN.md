# Elliott Vision – Datenquellen und Qualität

Stand 12. Dezember 2026 · App-Version 0.5.0 · EV-017

Im Chart zeigt **Daten & Nachvollziehbarkeit** die Bewertung, ihre Begründung
und die Eignung des Kurses für Chart-Hinweise. Die App berechnet das Alter aus
der Differenz zwischen Geräteuhr und Kurszeitpunkt. Der separate Abrufzeitpunkt
zeigt, wann die Antwort eingetroffen ist. Die Anzeige aktualisiert sich
minütlich. Bei jedem Vergleich gilt der Zeitpunkt der Auswertung.

## Entscheidungsregeln für Chart-Hinweise

| Datenlage | Bewertung und Auswirkung |
| --- | --- |
| Kraken-Trade in EUR | Der Preis stammt direkt vom ausgewählten Handelsplatz. Bis einschließlich fünf Minuten Kursalter ist ein Vergleich möglich. Andere Börsen können abweichen. |
| Krypto über Yahoo Finance | Die gleiche Fünf-Minuten-Grenze gilt für das jeweilige Yahoo-Symbol. Die Quelle bleibt sichtbar und die FX-Prüfung gilt bei Fremdwährung. |
| Aktien und ETFs | Der reguläre Kurs darf höchstens 20 Minuten alt sein. Kurs und Auswertung müssen in der gemeldeten Sitzung liegen. Der Beginn zählt dazu, das Ende ist ausgeschlossen. |
| Fehlende oder beendete Handelssitzung | Hinweise pausieren bis zum nächsten gültigen Kurs in einer bestätigten Sitzung. Das zuletzt gelieferte Zeitfenster erscheint in der lokalen Gerätezeit. |
| Fremdwährung | Der zusätzliche Devisenkurs muss einen eigenen gültigen Kurszeitpunkt der letzten 30 Minuten besitzen. Der FX-Cache behält diesen Zeitpunkt bei. |
| Ersatzwert, lokaler Stand oder Demo | Ein datierter Schlusskurs kann fehlende aktuelle Daten für die Anzeige ersetzen. Erst ein neuer, geeigneter Anbieterabruf erlaubt wieder Hinweise. Das gilt auch für alte Installationen ohne Quellenmetadaten. |
| Unplausible Daten | Zukünftige oder widersprüchliche Zeitstempel, ungültige Preise, unzureichende Historie und veraltete Kurse sperren den Vergleich. Fehlende Währung oder ein abweichendes Symbol führen bereits beim Abruf zur Ablehnung. |

Die Zeitgrenzen sind Schwellenwerte der App. Sie beziehen sich auch bei
Wochen- und Monatscharts auf den letzten gemeldeten Kurs. Ein länger
zurückliegender Trade kann sowohl auf geringe Liquidität als auch auf einen
verzögerten Datenfluss zurückgehen. Eine exakte Übertragungsdauer lässt sich
daraus allein nicht ableiten. Die App vergleicht weder verschiedene Börsen
noch unabhängige Preisfeeds in Echtzeit.

Yahoo unterscheidet nach Handelsplatz und Datenlieferant. Bei einem positiven
Wert in `exchangeDataDelayedBy` zeigt die App die Verzögerung ausdrücklich an.
Ohne verifizierte Einheit unterbleibt eine Umrechnung in Minuten. Fehlt das
Feld, bleibt die Verzögerung unbekannt. Auch eine Null ist keine Garantie für
Echtzeit. Ein solcher Kurs kann innerhalb der obigen Altersgrenzen Hinweise
auslösen. Die reguläre Börsensitzung stammt aus
`currentTradingPeriod.regular`. Ein eigener Feiertagskalender oder eine
Erkennung einzelner Handelsaussetzungen ist nicht integriert.
[Yahoo Finance zu Handelsplätzen und Verzögerungen](https://help.yahoo.com/kb/finance/article-exchanges-data-delays-sln2310.html)

## In der persönlichen Beta verwendete Quellen

| Zweck | Quelle / Endpunkt | Verwendung |
| --- | --- | --- |
| Kryptowährungen in EUR | Kraken Spot `/0/public/Trades` und `/0/public/OHLC` | Letzter Trade mit Zeitstempel sowie offene und abgeschlossene Kerzen |
| Suche nach Name und Ticker | Yahoo-Finance-Suche `/v1/finance/search` | Kandidaten für Aktien, ETFs und Kryptowährungen |
| Kurs, Historie und Kapitalmaßnahmen | Yahoo-Finance-Chart `/v8/finance/chart/{symbol}` | Originalkurs, Zeitstempel, angepasste Schlusskurse sowie Hochs/Tiefs, Splits und Dividendenereignisse |
| ISIN-Zuordnung | OpenFIGI `/v3/mapping` | ISIN wird auf handelbares Symbol und Börsenplatz abgebildet |
| Namens-Fallback | OpenFIGI `/v3/search` | Fallback, wenn die primäre Namenssuche keinen Treffer liefert |
| Devisenkurs | Yahoo-Finance-Chart für `{Währung}EUR=X` | Umrechnung von Originalwährung in Euro |

OpenFIGI dient der Kennungs- und Symbolsuche. Die Zuordnung zu einem Yahoo-Symbol
nutzt Börsensuffixe und kann mehrdeutig sein. Beim Vergleich sind der in der
App genannte Handelsplatz, das Symbol und die Originalwährung maßgeblich.
[OpenFIGI zu Mapping, Suche und Abfragelimits](https://www.openfigi.com/api/documentation)

Für BTC, ETH, SOL, XRP, ADA, LTC, DOGE und DOT probiert die Suche zuerst das
direkte Kraken-Euro-Paar. Schlägt die Suche dort fehl, kann Yahoo eigene
Treffer liefern. Bei einer laufenden Kraken-Beobachtung bleibt das Paar an
Kraken gebunden. Die letzte Kerze ist vorläufig. Kraken dokumentiert bis zu
720 abgeschlossene Kerzen sowie die laufende Kerze. Extremwerte beruhen auf
der verfügbaren Wochenhistorie dieses Paars. [Kraken-Trades](https://docs.kraken.com/api-reference/market-data/get-recent-trades) · [Kraken-Kerzen](https://docs.kraken.com/api-reference/market-data/get-ohlc-data)

## Stichproben vom 12. Dezember 2026

| Abruf | Beobachtung |
| --- | --- |
| Kraken BTC/EUR und ETH/EUR mit `dart tool/check_public_market_data.dart` | Beide Abrufe lieferten jeweils 30 Tageskerzen und einen datierten Trade. Die Kurszeiten waren 09:49:29 UTC und 09:49:20 UTC. |
| Yahoo-Chart für AAPL und EXS1.DE mit `interval=1d` und `range=1mo` | Beide Antworten enthielten Währung, reguläre Kurszeit und Grenzen der regulären Sitzung. Der Wert für die Verzögerung fehlte. |
| Yahoo-Chart für USDEUR=X | Die Antwort enthielt einen eigenen Kurszeitpunkt und das Alias-Symbol EUR=X. Die App akzeptiert dieses Alias für die USD-Umrechnung. |

Die Stichproben belegen die Erreichbarkeit und die beobachteten Felder zum
Prüfzeitpunkt. Die automatisierten Tests prüfen zusätzlich Grenzwerte,
Fehlersituationen und die Wiederherstellung gespeicherter Kurse mit
reproduzierbaren Antworten.

### Historischer Abgleich mit einer zweiten Quelle

Für AAPL an der Nasdaq wurden die unbereinigten USD-Tageskerzen vom 10. bis
14. November 2025 und vom 6. bis 10. Juli 2026 mit ChartExchange verglichen.
Je Handelstag wurden Eröffnung, Hoch, Tief und Schluss aus
`indicators.quote[0]` auf Cent gerundet und dem gleichen US-Handelstag
zugeordnet. Gemeinsamer Zeitstempel war der reguläre Sitzungsbeginn um
14:30 UTC im November und 13:30 UTC im Juli.
[Yahoo November](https://query1.finance.yahoo.com/v8/finance/chart/AAPL?interval=1d&period1=1762732800&period2=1763164800) ·
[Yahoo Juli](https://query1.finance.yahoo.com/v8/finance/chart/AAPL?interval=1d&period1=1783296000&period2=1783728000) ·
[ChartExchange](https://chartexchange.com/symbol/nasdaq-aapl/historical/)

39 von 40 Werten und alle zehn Schlusskurse stimmten auf den Cent überein.
Beim Tagestief vom 10. November 2025 lieferte Yahoo 267,46 USD und ChartExchange
267,45 USD. Der Vergleich mit `tool/validate_reference_data.py` fand bei
0,01 USD Toleranz keine größere Abweichung. Die Stichprobe gilt nur für diese
historischen Rohwerte. Die Unabhängigkeit der vorgelagerten Lieferanten ist
offen. Sie lässt keine Rückschlüsse auf Echtzeitkurse, andere Instrumente,
Kapitalmaßnahmen oder die Euro-Umrechnung zu.

## Abdeckung

- Aktien und ETFs: Suche nach Name, Ticker und – nach Prüfzifferkontrolle exakt
  über OpenFIGI – ISIN. Ein unscharfer Yahoo-Treffer wird nicht als
  ISIN-Bestätigung verwendet.
- Kryptowährungen: Suche nach Name oder Ticker; eine ISIN existiert gewöhnlich
  nicht. Der 24/7-Handel wird sichtbar gekennzeichnet.
- Handelsplätze: Es werden nur Plätze angeboten, für die beim Abruf ein
  konkretes Kurssymbol bestätigt wurde. Beim Wechsel werden Kurs, Währung,
  Zeitreihe, Zeitstempel, ATH/ATL und Analyse neu geladen. Extremwerte
  verschiedener Handelsplätze werden nicht zusammengeführt.
- Historie: 1 Tag, 5 Tage, 1 Monat, 3 Monate, 1 Jahr, 5 Jahre und maximal
  verfügbar. Die Intervalle reichen von 5 Minuten bis 1 Monat.
- Währungen: Kurse werden mit einem separat abgerufenen Devisenkurs in Euro
  umgerechnet. Erfolgreiche FX-Kurse werden höchstens fünf Minuten verwendet;
  fehlgeschlagene Abfragen werden nicht zwischengespeichert. Eine manuelle
  Kursaktualisierung lädt den FX-Kurs sofort neu. Britische Pence werden vor
  der FX-Umrechnung skaliert. Für die gesamte historische Reihe verwendet die
  App denselben Wechselkurs. Historische Euro-Werte und Extremwerte sind daher
  Näherungen und können sich durch einen neuen Wechselkurs verändern.
- Kapitalmaßnahmen: Nach Möglichkeit wird `adjusted close` genutzt; der Abruf
  fordert zusätzlich Split- und Dividendenereignisse an.

## Plausibilitäts- und Referenzkontrollen

Die Beta prüft vor der Anzeige:

1. Suchtreffer besitzen ein unterstütztes Asset-Segment und ein Symbol.
2. Kursreihe und aktueller Kurs sind positiv und endlich.
3. Zeitstempel und Kurswerte werden indexgleich gekoppelt; fehlende Werte werden
   verworfen.
4. Originalkurs, Zeitreihenende und Euro-Umrechnung werden gemeinsam geladen.
5. Bei Yahoo werden ATH und ATL je Symbol und Handelsplatz aus angepassten
   Periodenhochs und -tiefs des maximal verfügbaren Verlaufs berechnet. Ein
   kurzer Chart-Zeitraum erhält dafür einen getrennten Maximalabruf.
6. Bei einem fehlgeschlagenen Einzelabruf bleibt der letzte erfolgreiche lokale
   Datenstand erhalten. Nur erfolgreich geladene neue Kurse werden verglichen.

Eine unabhängige Zweitquelle ist in der persönlichen Beta nicht eingebettet.
Vor einer öffentlichen Veröffentlichung muss ein lizenzierter Anbieter mit
vertraglich geklärter Echtzeitabdeckung gewählt und gegen ein festes Golden
Dataset sowie stichprobenartig gegen die jeweilige Primärbörse geprüft werden.

## Aktualisierung

- Beim App-Start werden Favoriten, Depotpositionen und Instrumente mit aktiven
  Hinweisen automatisch aktualisiert.
- Im Vordergrund prüft die App Instrumente mit aktiven Hinweisen alle fünf
  Minuten. Bei Rückkehr nach einer längeren Pause holt sie eine Prüfung nach.
- Im Depot gibt es einen Aktualisieren-Button und Pull-to-refresh.
- Favoriten, Suche und Analyseseite unterstützen ebenfalls Pull-to-refresh.
- Intraday- und Historienintervalle werden beim Wechsel des Chart-Zeitraums neu
  abgerufen.
- Der letzte erfolgreiche Kursstand wird lokal gespeichert.

## Fehler- und Fallback-Verhalten

- Fällt eine Suche aus, erscheint eine verständliche Fehlermeldung mit
  Wiederholen-Aktion.
- Fällt ein Kursabruf aus, bleiben gespeicherte Werte sichtbar; Quelle und alter
  Zeitstempel werden nicht überschrieben.
- Schlägt nur ein Depotwert fehl, werden die übrigen Positionen weiter
  aktualisiert.
- Ungültige oder leere Kursreihen werden nicht analysiert.
- HTTP 429 berücksichtigt das von OpenFIGI gemeldete `ratelimit-reset`-Fenster;
  vorübergehende Serverfehler verwenden einen begrenzten exponentiellen
  Backoff. Danach erscheint ein klarer Hinweis auf das Rate-Limit.

## Lizenzstatus

Yahoo Finance, Kraken und OpenFIGI werden hier als technische Übergangslösung für die
persönliche Beta verwendet. Dieses Projekt behauptet keine Lizenz zur
öffentlichen oder kommerziellen Weiterverteilung der Daten. Vor Store-Release
oder Mehrnutzerbetrieb sind Anbieterwahl, Vertrag, Attribution,
Weiterverteilungsrechte, Echtzeitstatus, Rate Limits und Datenschutz verbindlich
zu klären. Der Produktionspfad ist in `ARCHITEKTUR.md` beschrieben.
