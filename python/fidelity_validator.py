#!/usr/bin/env python3
"""Strategy fidelity validator implementing the 5-step Market Shift Scalping rules."""

from __future__ import annotations

import argparse
import csv
import json
from dataclasses import dataclass
from pathlib import Path


@dataclass
class Bar:
    timestamp: str
    open: float
    high: float
    low: float
    close: float
    hour_utc: int = 9


def detect_body_close_bos(bars: list[Bar], lookback: int = 8) -> str:
    if len(bars) < lookback + 2:
        return "NONE"
    recent = bars[-(lookback + 1) : -1]
    curr = bars[-1]
    ref_high = max(b.high for b in recent)
    ref_low = min(b.low for b in recent)
    if curr.close > ref_high:
        return "BULLISH"
    if curr.close < ref_low:
        return "BEARISH"
    return "NONE"


def evaluate_5m_market_shift_signal(
    bars_5m: list[Bar],
    htf_bias: str,
    zone_low: float,
    zone_high: float,
    equilibrium: float,
    min_rr: float = 2.0,
    london_only: bool = True,
    london_start_utc: int = 7,
    london_end_utc: int = 16,
) -> dict:
    if len(bars_5m) < 6:
        return {"valid": False, "reason": "insufficient_bars"}

    curr = bars_5m[-1]
    prev = bars_5m[-2]
    prior_window = bars_5m[-6:-1]
    prior_high = max(b.high for b in prior_window)
    prior_low = min(b.low for b in prior_window)

    if london_only and not (london_start_utc <= curr.hour_utc < london_end_utc):
        return {"valid": False, "reason": "outside_london_session"}

    if htf_bias == "BULLISH":
        in_discount = curr.close <= equilibrium
        in_zone = (zone_low <= curr.low <= zone_high) or (zone_low <= curr.close <= zone_high)
        swept_low = (curr.low < prior_low and curr.close > curr.low) or (prev.low < prior_low and curr.close > curr.open)
        body_close_bos = curr.close > prior_high
        if not (in_discount and in_zone and swept_low and body_close_bos):
            return {
                "valid": False,
                "reason": "bull_conditions_not_met",
                "checks": {
                    "in_discount": in_discount,
                    "in_zone": in_zone,
                    "swept_low": swept_low,
                    "body_close_bos": body_close_bos,
                },
            }
        entry = curr.close
        sl = min(curr.low, zone_low)
        risk = entry - sl
        tp = entry + (risk * min_rr)
        rr = (tp - entry) / risk if risk > 0 else 0.0
        return {
            "valid": rr >= min_rr,
            "side": "BUY",
            "entry": round(entry, 5),
            "sl": round(sl, 5),
            "tp": round(tp, 5),
            "rr": round(rr, 2),
        }

    if htf_bias == "BEARISH":
        in_premium = curr.close >= equilibrium
        in_zone = (zone_low <= curr.high <= zone_high) or (zone_low <= curr.close <= zone_high)
        swept_high = (curr.high > prior_high and curr.close < curr.high) or (prev.high > prior_high and curr.close < curr.open)
        body_close_bos = curr.close < prior_low
        if not (in_premium and in_zone and swept_high and body_close_bos):
            return {
                "valid": False,
                "reason": "bear_conditions_not_met",
                "checks": {
                    "in_premium": in_premium,
                    "in_zone": in_zone,
                    "swept_high": swept_high,
                    "body_close_bos": body_close_bos,
                },
            }
        entry = curr.close
        sl = max(curr.high, zone_high)
        risk = sl - entry
        tp = entry - (risk * min_rr)
        rr = (entry - tp) / risk if risk > 0 else 0.0
        return {
            "valid": rr >= min_rr,
            "side": "SELL",
            "entry": round(entry, 5),
            "sl": round(sl, 5),
            "tp": round(tp, 5),
            "rr": round(rr, 2),
        }

    return {"valid": False, "reason": "no_htf_bias"}


def load_bars_csv(path: Path) -> list[Bar]:
    bars: list[Bar] = []
    with path.open("r", encoding="utf-8") as fh:
        for row in csv.DictReader(fh):
            bars.append(
                Bar(
                    timestamp=row["timestamp"],
                    open=float(row["open"]),
                    high=float(row["high"]),
                    low=float(row["low"]),
                    close=float(row["close"]),
                    hour_utc=int(row.get("hour_utc", 9)),
                )
            )
    return bars


def main() -> int:
    parser = argparse.ArgumentParser(description="Validate strategy rules against 5m candle series.")
    parser.add_argument("--bars", required=True, help="CSV path with timestamp,open,high,low,close,hour_utc")
    parser.add_argument("--bias", default="BULLISH", choices=["BULLISH", "BEARISH"])
    parser.add_argument("--zone-low", type=float, default=2640.0)
    parser.add_argument("--zone-high", type=float, default=2652.0)
    parser.add_argument("--equilibrium", type=float, default=2655.0)
    args = parser.parse_args()

    bars = load_bars_csv(Path(args.bars))
    res = evaluate_5m_market_shift_signal(
        bars_5m=bars,
        htf_bias=args.bias,
        zone_low=args.zone_low,
        zone_high=args.zone_high,
        equilibrium=args.equilibrium,
    )
    print(json.dumps(res, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
