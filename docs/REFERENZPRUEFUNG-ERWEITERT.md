# ETF-, Krypto- und Devisenprüfung vom 19. Dezember 2026

Diese Stichproben ergänzen die [Prüfung der 30 US-Aktien](REFERENZPRUEFUNG.md).
Sie gelten für die genannten historischen Werte. Die Aktualität von Livekursen,
eine Euro-Bewertung im Depot und die Güte von Prognosen sind getrennt zu prüfen.

## Acht US-ETFs

Vom 1. bis 17. Dezember 2026 stimmten für SPY, DIA, IVV, EFA, GLD, VTI, QQQ
und TLT alle **104 Schlusskurse** centgenau überein. Verglichen wurden die
USD-Tagesdaten von [Yahoo Finance](https://query1.finance.yahoo.com/v8/finance/chart/SPY?interval=1d&period1=1796083200&period2=1797552000&events=splits,div)
und [ChartExchange](https://chartexchange.com/symbol/nyse-spy/historical/)
nach der Methode der US-Aktienprüfung. Ob beide Dienste unterschiedliche
Vorlieferanten verwenden, ist offen.

| Tageswert | Centgenau gleich | Differenz 0,01 USD | Größere Differenz |
| --- | ---: | ---: | ---: |
| Eröffnung | 95 | 9 | 0 |
| Hoch | 95 | 9 | 0 |
| Tief | 96 | 8 | 0 |
| Schluss | 104 | 0 | 0 |
| Gesamt | 390 | 26 | 0 |

## BTC/EUR und ETH/EUR

Am 19. Dezember von 09:00 bis vor 10:00 UTC ergaben 537 BTC- und 264
ETH-Abschlüsse auf Kraken dieselben 24 Fünf-Minuten-Kerzen wie die
[Kerzenabfrage](https://api.kraken.com/0/public/OHLC?pair=XBTEUR&interval=5).
Alle 96 Einzelwerte stimmten überein. Das Skript gruppiert
[Einzelabschlüsse](https://api.kraken.com/0/public/Trades?pair=XBTEUR&since=1797670620000000000&count=1000)
nach UTC-Zeit und prüft fortlaufende Handelsnummern, Randabdeckung und
Anzahl je Intervall. Dies prüft die Konsistenz zweier Ansichten derselben Börse.

## Wechselkurse

Für die 13 Tage der ETF-Prüfung wurde je Tag der Schlusskurs mit dem
Gegenkurs multipliziert. Die größte absolute Abweichung von 1 betrug für
[USD/EUR](https://query1.finance.yahoo.com/v8/finance/chart/USDEUR=X?interval=1d&period1=1796083200&period2=1797552000)
und [EUR/USD](https://query1.finance.yahoo.com/v8/finance/chart/EURUSD=X?interval=1d&period1=1796083200&period2=1797552000)
0,001 Basispunkte, für
[GBP/EUR](https://query1.finance.yahoo.com/v8/finance/chart/GBPEUR=X?interval=1d&period1=1796083200&period2=1797552000)
und [EUR/GBP](https://query1.finance.yahoo.com/v8/finance/chart/EURGBP=X?interval=1d&period1=1796083200&period2=1797552000)
3,921 Basispunkte. Ein Basispunkt entspricht 0,01 Prozent. Beide Richtungen
stammen jeweils von Yahoo Finance. Die Größe ist ein Plausibilitätsmaß ohne
Abnahmeschwelle. Unterschiedliche Geld- und Briefkurse können dazu beitragen.

Die Antwort enthielt auch spätere Werte, darunter einen laufenden Tageskurs.
Der Vergleich berücksichtigt ausschließlich den angefragten Zeitraum bis
vor dem 18. Dezember um 00:00 UTC. Innerhalb des Fensters führen fehlende,
doppelte oder ungültige Einträge zu einem Fehler.

## Wiederholung

Ab Python 3.10 im Projektverzeichnis prüft der erste Befehl die Auswertung
offline. Der zweite ruft die öffentlichen Dienste ab und gibt nur Statistiken aus.

```sh
python -m unittest discover -s tool -p "test_*reference*.py"
python tool/check_extra_reference.py
```

Die Liveabfragen verwenden endliche Historien. Wenn der feste Zeitraum aus
dem Abfragefenster fällt, insbesondere bei den Kraken-Kerzen, meldet das Skript
eine unvollständige Prüfung. Es speichert keine Rohkurse.
