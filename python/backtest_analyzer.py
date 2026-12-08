#!/usr/bin/env python3
"""Backtest metric calculator, walk-forward slice validator & grid search helper."""

from __future__ import annotations

import argparse
import csv
import json
import math
from dataclasses import dataclass
from pathlib import Path


@dataclass
class TradeRecord:
    pnl: float
    rr: float = 2.0
    grade: str = "A"


def compute_metrics(trades: list[TradeRecord], initial_balance: float = 1000.0) -> dict[str, float]:
    if not trades:
        return {
            "trades": 0,
            "win_rate_pct": 0.0,
            "net_pnl": 0.0,
            "profit_factor": 0.0,
            "max_drawdown_pct": 0.0,
            "expectancy_usd": 0.0,
            "avg_rr": 0.0,
        }

    wins = [t.pnl for t in trades if t.pnl > 0]
    losses = [t.pnl for t in trades if t.pnl < 0]
    gross_profit = sum(wins)
    gross_loss = abs(sum(losses))
    net_pnl = sum(t.pnl for t in trades)

    equity = initial_balance
    peak = initial_balance
    max_dd = 0.0
    for t in trades:
        equity += t.pnl
        if equity > peak:
            peak = equity
        if peak > 0:
            dd_pct = ((peak - equity) / peak) * 100.0
            if dd_pct > max_dd:
                max_dd = dd_pct

    win_rate = (len(wins) / len(trades)) * 100.0
    profit_factor = (gross_profit / gross_loss) if gross_loss > 0 else (999.0 if gross_profit > 0 else 0.0)
    expectancy = net_pnl / len(trades)
    avg_rr = sum(t.rr for t in trades) / len(trades)

    return {
        "trades": float(len(trades)),
        "win_rate_pct": round(win_rate, 2),
        "net_pnl": round(net_pnl, 2),
        "profit_factor": round(profit_factor, 2),
        "max_drawdown_pct": round(max_dd, 2),
        "expectancy_usd": round(expectancy, 2),
        "avg_rr": round(avg_rr, 2),
    }


def walk_forward_splits(trades: list[TradeRecord], train_ratio: float = 0.7, windows: int = 3) -> list[dict]:
    n = len(trades)
    if n < windows * 2:
        return []
    win_size = max(2, n // windows)
    results = []
    for w in range(windows):
        start = w * win_size
        end = min(n, (w + 1) * win_size)
        chunk = trades[start:end]
        split_idx = max(1, int(len(chunk) * train_ratio))
        is_metrics = compute_metrics(chunk[:split_idx])
        oos_metrics = compute_metrics(chunk[split_idx:])
        results.append(
            {
                "window": w + 1,
                "in_sample": is_metrics,
                "out_of_sample": oos_metrics,
            }
        )
    return results


def load_pnls_from_csv(path: Path) -> list[TradeRecord]:
    records: list[TradeRecord] = []
    with path.open("r", encoding="utf-8", errors="replace") as fh:
        reader = csv.DictReader(fh)
        for row in reader:
            raw_pnl = row.get("pnl") or row.get("profit") or ""
            try:
                pnl_val = float(raw_pnl)
            except ValueError:
                continue
            rr_raw = row.get("rr") or "2.0"
            try:
                rr_val = float(rr_raw)
            except ValueError:
                rr_val = 2.0
            records.append(TradeRecord(pnl=pnl_val, rr=rr_val, grade=row.get("grade", "A")))
    return records


def main() -> int:
    parser = argparse.ArgumentParser(description="Analyze backtest CSV/JSON trade series and run walk-forward checks.")
    parser.add_argument("--input", required=True, help="CSV file containing pnl column")
    parser.add_argument("--initial-balance", type=float, default=1000.0)
    parser.add_argument("--windows", type=int, default=3)
    args = parser.parse_args()

    trades = load_pnls_from_csv(Path(args.input))
    summary = {
        "overall": compute_metrics(trades, initial_balance=args.initial_balance),
        "walk_forward": walk_forward_splits(trades, windows=args.windows),
    }
    print(json.dumps(summary, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
