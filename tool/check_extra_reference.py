"""Public observations only. Report comparisons, never save raw data."""
import json
import time
from datetime import datetime, timezone
from decimal import Decimal

from check_us_reference import DATES, FIELDS, chart_exchange, fetch, summary, yahoo

START = 1797670800  # 2026-12-19 09:00 UTC
STEP = 300
COUNT = 12
ETF_LISTINGS = {"nyse": "SPY DIA IVV EFA GLD VTI", "nasdaq": "QQQ TLT"}
PERIOD_START, PERIOD_END = 1796083200, 1797552000  # Dec 1–17 UTC, end exclusive
PERIOD = f"?interval=1d&period1={PERIOD_START}&period2={PERIOD_END}"
CHART = "https://query1.finance.yahoo.com/v8/finance/chart/"
KRAKEN = "https://api.kraken.com/0/public/"


def check_etf(symbol, venue):
    data = fetch(CHART + symbol + PERIOD + "&events=splits,div")
    meta = json.loads(data)["chart"]["result"][0]["meta"]
    if (meta["instrumentType"] != "ETF" or
            (venue == "nyse" and meta["fullExchangeName"] != "NYSEArca")):
        raise ValueError("Unexpected fund type or listing")
    page = fetch(f"https://chartexchange.com/symbol/{venue}-{symbol.lower()}/historical/")
    if f'title="Listed Exchange">{venue.upper()}<' not in page:
        raise ValueError("Unexpected ChartExchange exchange group")
    return summary(yahoo(data, symbol, venue), chart_exchange(page, symbol))


def kraken_data(path, key):
    raw = json.loads(fetch(KRAKEN + path), parse_float=Decimal)
    if raw["error"] or set(raw["result"]) != {key, "last"}:
        raise ValueError("Unexpected Kraken pair or error")
    return raw["result"][key]


def intraday(trades, candles, start=START, count=COUNT):
    """Use a strict UTC grid and require evidence of complete trade coverage."""
    stop = start + count * STEP
    if not trades or not candles or start % STEP or count < 1:
        raise ValueError("Missing or off-grid data")
    if trades[0][2] >= start or trades[-1][2] < stop or candles[-1][0] < stop:
        raise ValueError("Missing edge trades or unfinished candle")
    buckets = {t: [] for t in range(start, stop, STEP)}
    previous = None
    for trade in trades:
        stamp, identifier = trade[2], trade[6]
        if previous is not None and (identifier != previous[6] + 1 or stamp < previous[2]):
            raise ValueError("Discontinuous trade IDs or times")
        previous = trade
        if start <= stamp < stop:
            price = Decimal(trade[0])
            if not price.is_finite() or price <= 0:
                raise ValueError("Invalid trade price")
            buckets[int(stamp) // STEP * STEP].append(price)
    expected = {}
    for candle in candles[:-1]:  # never compare the running interval
        if start <= candle[0] < stop:
            if candle[0] not in buckets or candle[0] in expected:
                raise ValueError("Duplicate or off-grid OHLC candle")
            expected[candle[0]] = candle
    if buckets.keys() != expected.keys():
        raise ValueError("Missing OHLC interval")
    diffs = [0] * len(FIELDS)
    for t, prices in buckets.items():
        candle = expected[t]
        if not prices or len(prices) != candle[7]:
            raise ValueError(f"{t}: empty interval or different trade count")
        for i, p in enumerate((prices[0], max(prices), min(prices), prices[-1])):
            diffs[i] += p != Decimal(candle[i + 1])
    return sum(map(len, buckets.values())), diffs


def fx_rates(data, symbol, currency):
    result = json.loads(data, parse_float=Decimal)["chart"]["result"][0]
    meta = result["meta"]
    accepted = {"USDEUR=X", "EUR=X"} if symbol == "USDEUR=X" else {symbol}
    if meta["symbol"] not in accepted or (
            meta["fullExchangeName"], meta["currency"], meta["instrumentType"],
            meta["dataGranularity"]) != ("CCY", currency, "CURRENCY", "1d"):
        raise ValueError("Unexpected FX pair or interval")
    rows = {}
    closes = result["indicators"]["quote"][0]["close"]
    for timestamp, price in zip(result["timestamp"], closes, strict=True):
        # Some responses include later days and the current, unfinished quote.
        if not PERIOD_START <= timestamp < PERIOD_END:
            continue
        day = datetime.fromtimestamp(timestamp, timezone.utc).date().isoformat()
        if day in rows or timestamp % 86400:
            raise ValueError(f"{day}: duplicate FX day or unexpected UTC time")
        if price is None or not Decimal(price).is_finite() or price <= 0:
            raise ValueError(f"{day}: missing or invalid FX close")
        rows[day] = Decimal(price)
    if rows.keys() != DATES:
        raise ValueError(f"Unexpected or missing FX dates: {sorted(rows.keys() ^ DATES)}")
    return rows


def fx_check(currency):
    symbol = currency + "EUR=X"
    direct = fx_rates(fetch(CHART + symbol + PERIOD), symbol, "EUR")
    reverse = "EUR" + currency + "=X"
    inverse = fx_rates(fetch(CHART + reverse + PERIOD), reverse, currency)
    # Product of indicative rates. Different bid/ask sides can produce a spread.
    return max(abs(direct[d] * inverse[d] - 1) * 10000 for d in DATES)


def main():
    failed = False
    for venue, funds in ETF_LISTINGS.items():
        for symbol in funds.split():
            try:
                diffs, maximum, misses = check_etf(symbol, venue)
                print(symbol, "differences O H L C", diffs, "max USD", maximum,
                      "> 0.01", misses, flush=True)
                failed |= misses != 0
            except (OSError, ValueError, ArithmeticError, IndexError, KeyError, TypeError) as e:
                print(symbol, "ERROR", e, flush=True)
                failed = True
            time.sleep(.5)
    for pair, key in (("XBTEUR", "XXBTZEUR"), ("ETHEUR", "XETHZEUR")):
        try:
            trades = kraken_data(f"Trades?pair={pair}&since={(START - 180)*10**9}&count=1000", key)
            time.sleep(1)
            candles = kraken_data(f"OHLC?pair={pair}&interval=5", key)
            size, diffs = intraday(trades, candles)
            print(pair, size, "trades, differences O H L C", diffs, flush=True)
            failed |= any(diffs)
        except (OSError, ValueError, ArithmeticError, IndexError, KeyError, TypeError) as e:
            print(pair, "ERROR", e, flush=True)
            failed = True
        time.sleep(1)
    for currency in ("USD", "GBP"):
        try:
            print(currency, "max FX reciprocal gap (bps)", round(fx_check(currency), 3))
        except (OSError, ValueError, ArithmeticError, IndexError, KeyError, TypeError) as e:
            print(currency, "ERROR", e)
            failed = True
    return int(failed)


if __name__ == "__main__":
    raise SystemExit(main())
