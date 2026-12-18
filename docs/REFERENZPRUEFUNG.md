# Referenzprüfung für US-Aktien am 18. Dezember 2026

Für 30 Aktien an Nasdaq und NYSE stimmten **alle 390 Schlusskurse** von
Yahoo Finance und ChartExchange auf den Cent überein. Der Vergleich umfasst
alle 13 abgeschlossenen US-Handelstage vom 1. bis 17. Dezember 2026.

| USD-Tageswert | Auf den Cent gleich | Differenz 0,01 USD | Größere Differenz |
| --- | ---: | ---: | ---: |
| Eröffnung | 367 | 23 | 0 |
| Hoch | 369 | 21 | 0 |
| Tief | 372 | 18 | 0 |
| Schluss | 390 | 0 | 0 |
| Gesamt | 1.498 | 62 | 0 |

Die Stichprobe umfasst AAPL, AMD, AMZN, AVGO, COST, CSCO, GOOGL, INTC,
META, MSFT, NFLX, NVDA, TSLA, QCOM und SBUX an der Nasdaq sowie AXP, BAC,
C, CAT, CVX, DIS, GS, IBM, JPM, JNJ, KO, MCD, NKE, V und XOM an der NYSE.

## Methode und Grenzen

Das Skript ordnet [Yahoo Finance](https://query1.finance.yahoo.com/v8/finance/chart/AAPL?interval=1d&period1=1796083200&period2=1797552000&events=splits,div)
über den regulären Sitzungsbeginn um 14:30 UTC dem Tagesdatum der
[ChartExchange-Historie](https://chartexchange.com/symbol/nasdaq-aapl/historical/)
zu. Verglichen werden die vier Werte aus `indicators.quote[0]` mit den
Spalten Open, High, Low und Close, jeweils kaufmännisch auf US-Cent gerundet.
Der Vergleich verwendet weder Dividendenanpassung noch Euro-Umrechnung.
Ein von Yahoo gemeldeter Split im Zeitraum führt zum Abbruch für diesen Titel.

ChartExchange ist ein separat abgerufener Dienst. Die Unabhängigkeit der
vorgelagerten Lieferanten ist ungeklärt. Zwei direkte Abrufe der
[Nasdaq-Historie](https://www.nasdaq.com/market-activity/stocks/aapl/historical)
über die Kurs-API liefen ins Zeitlimit. Ein Abgleich mit der Primärbörse
steht daher aus. Die Ergebnisse gelten nur für diese historischen Tageswerte.
Echtzeitdaten, andere Handelsplätze, ETFs, Krypto und die angepassten
Chartreihen der App sind damit nicht geprüft.

## Wiederholung

Ab Python 3.10 aus dem Projektverzeichnis, ohne Schlüssel oder Zusatzpakete.
Die erste Zeile prüft die Auswertung offline. Die zweite ruft die beiden
Dienste live ab und schreibt nur die Ergebnisstatistik auf die Konsole.

```sh
python -m unittest discover -s tool -p "test_*reference*.py"
python tool/check_us_reference.py
```

Fehlende Handelstage, unlesbare Antworten und Abweichungen über 0,01 USD
ergeben einen Fehlerstatus. Die öffentlich sichtbare Historientabelle hat
ein begrenztes Zeitfenster. Sobald die Stichprobe daraus herausfällt, meldet
die Prüfung fehlende Tage. Es werden keine Rohdaten im Projekt gespeichert.
