# MQL5 Market Shift Scalper (`mql5-market-shift-scalper`)

Production-grade **MQL5 Expert Advisor**, **Python/Composio orchestration & telemetry toolkit**, **Strategy Tester & backtest/walk-forward harness**, and **GitHub Actions CI/CD pipeline** implementing the multi-timeframe **Market Shift Scalping Strategy** (`1H` swing & internal structure -> `15M` equilibrium/premium-discount, supply/demand zones & liquidity levels -> `5M` liquidity sweep + body-close break-of-structure + pullback entry with `>= 2.0R` reward-to-risk, London session filter, news buffer, daily loss/profit circuit breakers, max trades/day, break-even, and trailing stop).

> **Risk Disclaimer:** Algorithmic trading and scalping volatile instruments such as gold (`XAUUSD` / `XAUUSD_i`) carry substantial financial risk. Always validate thoroughly in MT5 Strategy Tester and on a demo account before enabling live trading.

## Repository Layout

```text
.
├── .github/workflows/
│   └── ci-cd.yml                  # MQL5 compile/syntax check, Python unit/integration tests, release artifact & Composio deploy
├── mql5/
│   ├── Include/MarketShiftScalper/
│   │   ├── Types.mqh              # Enums, structs (Zones, Structure, Signal, GuardState)
│   │   ├── StructureEngine.mqh    # 1H swing/internal BOS & candle body-close validation
│   │   ├── ZoneEngine.mqh         # 15M premium/discount (0.5 eq), supply/demand zones, liquidity levels
│   │   ├── EntrySignalEngine.mqh  # 5M liquidity sweep + body-close MSS/BOS + zone retest + >= 2.0R check
│   │   ├── RiskGuardEngine.mqh    # Dynamic lot sizing, spread/slippage, London window, news lock, daily caps, BE/trailing
│   │   └── TelemetryLogger.mqh    # Structured CSV/JSONL telemetry & failsafe circuit breakers
│   └── Experts/MarketShiftScalper/
│       └── MarketShiftScalper.mq5 # Main EA entrypoint, symbol suffix resolver, order execution & state recovery
├── python/
│   ├── composio_orchestrator.py   # Composio/MCP bridge, remote status/telemetry & kill-switch orchestration
│   ├── backtest_analyzer.py       # MT5 CSV/JSONL report parser, Monte Carlo & walk-forward window evaluator
│   └── fidelity_validator.py      # Strategy fidelity validator comparing trade logs against 1H/15M/5M rules
├── tests/
│   ├── test_strategy_fidelity.py  # Unit & integration tests for structure, zones, sweep/MSS, R:R & risk guards
│   └── sample_5m_bars.csv         # Deterministic fixture data for CI & fidelity verification
├── docs/
│   ├── STRATEGY_FIDELITY.md       # Rule-by-rule mapping from the 5-step video methodology to code
│   ├── DEPLOYMENT_MT5_COMPOSIO.md # MT5 installation (demo/live), broker suffixes, Composio & CI secrets guide
│   └── BACKTEST_AND_WALKFORWARD.md  # Backtest methodology, optimization grid, walk-forward protocol & default presets
└── config/
    ├── default_xauusd_live.set    # Recommended conservative live preset (XAUUSD / XAUUSD_i)
    ├── forex_majors_live.set      # Recommended preset for EURUSD / GBPUSD / AUDUSD
    └── demo_validation.set        # Demo testing preset with relaxed diagnostic logging
```

## Quick Start

1. **Copy MQL5 Sources to MT5 Data Folder:**
   - Copy `mql5/Include/MarketShiftScalper/*.mqh` -> `<MT5_DATA_FOLDER>\MQL5\Include\MarketShiftScalper\`
   - Copy `mql5/Experts/MarketShiftScalper/MarketShiftScalper.mq5` -> `<MT5_DATA_FOLDER>\MQL5\Experts\MarketShiftScalper\MarketShiftScalper.mq5`
2. **Compile in MetaEditor (`F7`):** Verify `0 errors, 0 warnings` before attaching to a `5m` chart (`XAUUSD_i` or `XAUUSD`).
3. **Run Python Tests & Fidelity Check:**
   ```bash
   pytest -v
   python python/fidelity_validator.py --bars tests/sample_5m_bars.csv
   ```
4. **Orchestrate & Monitor via Python / Composio:**
   ```bash
   python python/composio_orchestrator.py --status
   ```
