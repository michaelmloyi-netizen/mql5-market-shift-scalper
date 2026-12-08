# Strategy Fidelity Mapping (5-Step Market Shift Scalping Model)

This document maps the 5-step methodology from **Brad Goh (The Trading Geek)** (*"I Finally Revealed My Most Effective Scalping Strategy (For FREE)"*) into deterministic rules implemented across `StructureEngine.mqh`, `ZoneEngine.mqh`, `EntrySignalEngine.mqh`, `RiskGuardEngine.mqh`, and `python/fidelity_validator.py`.

## 1. Timeframes & Execution Roles
- **1H (`PERIOD_H1`):** Determines macro vs. micro market control via **swing structure** and **internal structure**, requiring candle body closes rather than wick-only pierces (`InpRequireBodyClose=true`).
- **15M (`PERIOD_M15`):** Determines **where** to trade—computing the **50% equilibrium** (`0.5 * (high + low)`), classifying **discount** (`price < equilibrium` for buys) vs. **premium** (`price > equilibrium` for sells), marking **supply/demand origin zones**, and detecting **liquidity sweeps** beyond swing/internal highs/lows.
- **5M (`PERIOD_M5`):** Execution timeframe—scans only when price taps a valid 15M zone (`InpRequireZoneTap=true`), requires a **liquidity sweep** plus a **body-close break of structure / market shift**, and enforces a minimum **1:2 reward-to-risk (`InpMinRR=2.0`)**.

## 2. Structural & Risk Guardrail Fidelity
- **No Trade on Chop / Ambiguity:** When structure is unclear or unconfirmed by close (`choppy_no_trade=true`), no entry is permitted.
- **Setup Grading (`A+` / `A` / `B` / `C`):** Higher-confluence setups (HTF alignment, discount/premium location, liquidity sweep, body-close BOS, and strong R:R) receive higher grading and optional `A+` risk allocation (`InpAPlusRiskPct`), while weak `C` setups are filtered out.
- **Session, News & Daily Caps:** Enforces the **London session window** (`07:00–16:00 UTC` by default), **+/-15 minute high-impact USD news lock**, **0.5%–1.0% per-trade risk**, **2% max daily loss**, **5% max daily profit lock**, and **max 3 trades/day**.
