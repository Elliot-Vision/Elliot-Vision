import json
import unittest
from decimal import Decimal

from check_us_reference import DATES, add_day, chart_exchange, summary, yahoo


class UsReferenceTest(unittest.TestCase):
    def test_raw_close_and_expected_december_session(self):
        response = {
            "meta": {"currency": "USD", "symbol": "TEST", "fullExchangeName": "NasdaqGS",
                     "exchangeTimezoneName": "America/New_York", "dataGranularity": "1d"},
            "timestamp": [1796135400],
            "indicators": {
                "quote": [{"open": [10], "high": [11], "low": [9], "close": [10.125]}],
                "adjclose": [{"adjclose": [8]}],
            },
        }

        def parse():
            return yahoo(json.dumps({"chart": {"result": [response]}}), "TEST", "nasdaq")

        self.assertEqual(parse()["2026-12-01"]["close"], Decimal("10.13"))
        response["meta"]["currency"] = "EUR"
        with self.assertRaises(ValueError):
            parse()
        response["meta"]["currency"] = "USD"
        response["timestamp"][0] += 3600
        with self.assertRaises(ValueError):
            parse()

    def test_reference_columns_and_duplicate_dates(self):
        row = ('<tr id="2026-12-01"><td>2026-12-01</td>'
               '<td>10</td><td>12</td><td>8</td><td>11</td></tr>')
        page = ('<title>TEST Historical Prices - Test</title><span title="Currency">USD</span>'
                '<table class="data hist-table"><thead><span>Open</span><span>High</span>'
                '<span>Low</span><span>Close</span></thead>' + row + '</table>')
        self.assertEqual(chart_exchange(page, "TEST")["2026-12-01"]["low"], Decimal(8))
        for invalid in [page.replace("High", "Low"), page.replace(row, row * 2)]:
            with self.assertRaises(ValueError):
                chart_exchange(invalid, "TEST")

    def test_no_silent_omissions_and_one_cent_tolerance(self):
        reference = {}
        actual = {}
        for day in DATES:
            add_day(reference, day, [10, 11, 9, 10])
            add_day(actual, day, ["10.01", 11, 9, "10.02"])
        self.assertEqual(summary(actual, reference), ([13, 0, 0, 13], Decimal("0.02"), 13))
        actual.pop("2026-12-02")
        with self.assertRaises(ValueError):
            summary(actual, reference)
