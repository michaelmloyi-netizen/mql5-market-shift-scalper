# Backtesting, Optimization, Walk-Forward & Recommended Live Defaults

## 1. MT5 Strategy Tester Setup
- **Modeling:** *Every tick based on real ticks* (or *1 minute OHLC* for rapid initial sweeps).
- **Period:** `M5` chart timeframe with `M15` and `H1` history synchronized for the test window.
- **Deposit & Leverage:** Match your target account currency and leverage (e.g., USD account with `1:200` or `1:500` leverage).

## 2. Parameter Optimization Grid
Optimize structural & execution parameters over in-sample windows while holding risk guardrails conservative:
- `InpSwingLookback`: `[16, 24, 36]`
- `InpInternalLookback`: `[6, 8, 12]`
- `InpZoneRangeLookback`: `[16, 20, 28]`
- `InpSweepLookback`: `[6, 8, 12]`
- `InpMinRR`: `[2.0, 2.5, 3.0]`
- `InpBeTriggerR`: `[0.8, 1.0, 1.2]`
- `InpTrailStartR`: `[1.2, 1.5, 2.0]`

## 3. Walk-Forward Protocol
1. Split historical data into sequential rolling or anchored windows (e.g., **70% In-Sample / 30% Out-of-Sample** across 3–5 windows covering trending and range-bound gold/FX regimes).
2. Select parameter sets that perform consistently **out-of-sample** (`Profit Factor >= 1.3`, controlled drawdown, and positive expectancy) rather than peak in-sample curve fits.
3. Validate exported trade CSVs with:
   ```bash
   python python/backtest_analyzer.py --input path/to/backtest_trades.csv --initial-balance 1000 --windows 3
   ```

## 4. Recommended Default Parameters for Live Trading
- **Gold (`XAUUSD` / `XAUUSD_i`):** `InpBaseRiskPct=0.75`, `InpAPlusRiskPct=1.00`, `InpMaxDailyLossPct=2.00`, `InpMaxDailyProfitPct=5.00`, `InpMaxTradesPerDay=3`, `InpMaxConcurrent=1`, `InpMinRR=2.0`, `InpLondonOnly=true` (`07:00–16:00 UTC`), `InpNewsBufferMins=15`, `InpMaxSpreadPts=60.0`.
- **Forex Majors (`EURUSD`, `GBPUSD`, `AUDUSD`):** Same structure & session rules with tighter spread cap (`InpMaxSpreadPts=25.0`) and smaller zone point padding (`InpZoneBufferPts=10.0`).
