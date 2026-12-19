import json
import unittest
from datetime import datetime, timezone
from decimal import Decimal
from unittest.mock import patch

from check_extra_reference import (
    DATES, PERIOD_END, START, STEP, check_etf, fx_check, fx_rates, intraday,
)


def fx_result(symbol="USDEUR=X", currency="EUR", price=0.8):
    times = [int(datetime.fromisoformat(d).replace(tzinfo=timezone.utc).timestamp())
             for d in sorted(DATES)]
    return {
        "meta": {"fullExchangeName": "CCY", "symbol": symbol, "currency": currency,
                 "instrumentType": "CURRENCY", "dataGranularity": "1d"},
        "timestamp": times,
        "indicators": {"quote": [{"close": [price] * len(times)}]},
    }


def response(result):
    return json.dumps({"chart": {"result": [result]}})


class FxTest(unittest.TestCase):
    def test_exclude_extra_day_and_partial_live_quote(self):
        row = fx_result("EUR=X")
        row["timestamp"].extend([PERIOD_END, PERIOD_END + 97000])
        row["indicators"]["quote"][0]["close"].extend([1, None])
        self.assertEqual(fx_rates(response(row), "USDEUR=X", "EUR"),
                         dict.fromkeys(DATES, Decimal("0.8")))

    def test_invalid_days_prices_and_pair(self):
        for case in ("missing", "duplicate", "time", "null", "zero", "wrong", "length"):
            with self.subTest(case=case):
                row = fx_result()
                stamps = row["timestamp"]
                prices = row["indicators"]["quote"][0]["close"]
                if case == "missing":
                    stamps.pop()
                    prices.pop()
                elif case == "duplicate":
                    stamps[0] = stamps[1]
                elif case == "time":
                    stamps[0] += 1
                elif case == "null":
                    prices[0] = None
                elif case == "zero":
                    prices[0] = 0
                elif case == "wrong":
                    row["meta"]["symbol"] = "GBPEUR=X"
                elif case == "length":
                    prices.pop()
                with self.assertRaises(ValueError):
                    fx_rates(response(row), "USDEUR=X", "EUR")

    @patch("check_extra_reference.fetch")
    def test_largest_reciprocal_gap_in_basis_points(self, fetch):
        inverse = fx_result("EURUSD=X", "USD", 1.25)
        inverse["indicators"]["quote"][0]["close"][3] = 1.2505
        fetch.side_effect = [response(fx_result()), response(inverse)]
        self.assertEqual(fx_check("USD"), Decimal(4))


class IntradayTest(unittest.TestCase):
    def setUp(self):
        def trade(offset, price, sequence):
            return [str(price), "1", START + Decimal(offset), "s", "l", "", sequence]

        self.trades = [trade(-1, 3, 10), trade(0, 7, 11), trade(4, 9, 12),
                       trade(5, 6, 13), trade("299.999", 8, 14),
                       trade(STEP, 5, 15), trade(STEP * 2, 4, 16)]
        self.candles = [[START, "7", "9", "6", "8", "0", "0", 4],
                        [START + STEP, "5", "5", "5", "5", "0", "0", 1],
                        [START + STEP * 2, "4", "4", "4", "4", "0", "0", 1]]

    def test_interval_boundaries_and_field_differences(self):
        self.assertEqual(intraday(self.trades, self.candles, count=2), (5, [0, 0, 0, 0]))
        self.candles[0][2] = "9.01"
        self.assertEqual(intraday(self.trades, self.candles, count=2), (5, [0, 1, 0, 0]))

    def test_missing_edges_gaps_and_unfinished_candle(self):
        for trades, candles in [
            (self.trades[1:], self.candles), (self.trades[:-1], self.candles),
            (self.trades, self.candles[:-1]), (self.trades, self.candles[1:]),
            (self.trades[:2] + self.trades[3:], self.candles),
            (self.trades, self.candles[:1] + self.candles),
        ]:
            with self.assertRaises(ValueError):
                intraday(trades, candles, count=2)
        self.candles[0][7] -= 1
        with self.assertRaises(ValueError):
            intraday(self.trades, self.candles, count=2)


class FundTest(unittest.TestCase):
    @patch("check_extra_reference.fetch")
    def test_wrong_type_and_listing(self, fetch):
        for kind, venue in (("EQUITY", "NYSEArca"), ("ETF", "NYSE")):
            fetch.return_value = response({"meta": {"instrumentType": kind,
                                                    "fullExchangeName": venue}})
            with self.assertRaisesRegex(ValueError, "fund type or listing"):
                check_etf("TEST", "nyse")
