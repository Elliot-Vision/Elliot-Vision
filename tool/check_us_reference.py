"""Repeat the fixed December 2026 US price check. No quotes are saved."""
from __future__ import annotations

import json
import re
import time
from datetime import datetime, timezone
from decimal import Decimal, ROUND_HALF_UP
from urllib.request import Request, urlopen

from validate_reference_data import compare


LISTINGS = {
    "nasdaq": "AAPL AMD AMZN AVGO COST CSCO GOOGL INTC META MSFT NFLX NVDA TSLA QCOM SBUX",
    "nyse": "AXP BAC C CAT CVX DIS GS IBM JPM JNJ KO MCD NKE V XOM",
}
# All regular sessions between Dec 1 and Dec 17. Both feeds must cover each.
DATES = {f"2026-12-{day:02}" for day in (1, 2, 3, 4, 7, 8, 9, 10, 11, 14, 15, 16, 17)}
FIELDS = ("open", "high", "low", "close")
CENT = Decimal("0.01")


def fetch(url):
    request = Request(url, headers={"User-Agent": "Mozilla/5.0 (compatible; PrivateStockCheck/1.0)"})
    with urlopen(request, timeout=12) as response:
        if response.url != url:
            raise ValueError("Unexpected redirect")
        return response.read().decode("utf-8")


def add_day(rows, day, prices):
    if day in rows or len(prices) != 4 or None in prices:
        raise ValueError(f"{day}: duplicate or incomplete candle")
    values = [Decimal(p).quantize(CENT, rounding=ROUND_HALF_UP) for p in prices]
    opening, high, low, close = values
    if not (0 < low <= min(opening, close) <= max(opening, close) <= high):
        raise ValueError(f"{day}: invalid candle")
    rows[day] = dict(zip(FIELDS, values))


def yahoo(data, symbol, venue):
    result = json.loads(data, parse_float=Decimal)["chart"]["result"][0]
    meta = result["meta"]
    if (meta["symbol"] != symbol or meta["currency"] != "USD"
            or meta["exchangeTimezoneName"] != "America/New_York"
            or not meta["fullExchangeName"].lower().startswith(venue)
            or meta["dataGranularity"] != "1d" or result.get("events", {}).get("splits")):
        raise ValueError("Unexpected Yahoo metadata or split")
    rows = {}
    quote = result["indicators"]["quote"][0]
    for stamp, *prices in zip(result["timestamp"], *(quote[k] for k in FIELDS), strict=True):
        opening = datetime.fromtimestamp(stamp, timezone.utc)
        if opening.strftime("%H:%M:%S") != "14:30:00":
            raise ValueError("Unexpected December US session")
        add_day(rows, opening.date().isoformat(), prices)
    return rows


def chart_exchange(page, symbol):
    if f"<title>{symbol} Historical Prices " not in page or 'title="Currency">USD<' not in page:
        raise ValueError("Unexpected ChartExchange listing")
    table = page.split('<table class="data hist-table">', 1)[1].split("</table>", 1)[0]
    headings = re.findall(r"<span>(\w+)</span>", table.split("</thead>", 1)[0])
    if tuple(k.lower() for k in headings[:4]) != FIELDS:
        raise ValueError("Unexpected ChartExchange columns")
    rows = {}
    for day, row in re.findall(r'<tr id="([\d-]+)">(.*?)</tr>', table, re.S):
        if day in DATES:
            cells = re.findall(r"<td>([^<]+)</td>", row)
            if not cells or cells[0] != day:
                raise ValueError("Unexpected ChartExchange date")
            add_day(rows, day, [p.replace(",", "") for p in cells[1:5]])
    return rows


def summary(actual, reference):
    if actual.keys() != DATES or reference.keys() != DATES:
        raise ValueError("Incomplete or unexpected dates")
    diffs = {k: [abs(actual[d][k] - reference[d][k]) for d in DATES] for k in FIELDS}
    return ([sum(v != 0 for v in column) for column in diffs.values()],
            max(max(column) for column in diffs.values()), len(compare(actual, reference, CENT)))


def main():
    failed = False
    totals = [0] * len(FIELDS)
    checked = 0
    print("Symbol  Differences (O H L C)   Max USD   Above 0.01")
    for venue, symbols in LISTINGS.items():
        for symbol in symbols.split():
            try:
                data = fetch(f"https://query1.finance.yahoo.com/v8/finance/chart/{symbol}"
                             "?interval=1d&period1=1796083200&period2=1797552000&events=splits,div")
                actual = yahoo(data, symbol, venue)
                page = fetch(f"https://chartexchange.com/symbol/{venue}-{symbol.lower()}/historical/")
                counts, maximum, misses = summary(actual, chart_exchange(page, symbol))
                print(symbol, counts, maximum, misses, flush=True)
                totals = [a + b for a, b in zip(totals, counts)]
                checked += 1
                failed |= misses > 0
            except (OSError, ValueError, ArithmeticError, IndexError, KeyError, TypeError) as error:
                print(symbol, "ERROR", error, flush=True)
                failed = True
            time.sleep(0.5)
    size = checked * len(DATES) * len(FIELDS)
    print(f"{checked} listings, {size - sum(totals)}/{size} exact, differences (O H L C): {totals}")
    return int(failed)


if __name__ == "__main__":
    raise SystemExit(main())
