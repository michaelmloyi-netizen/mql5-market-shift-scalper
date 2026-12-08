# Deployment Guide: MetaTrader 5 (Demo & Live), Suffixes, CI & Composio

## 1. Installing on MetaTrader 5 (Demo & Live)
1. Open MetaTrader 5 and click **File -> Open Data Folder**.
2. Copy `mql5/Include/MarketShiftScalper/*.mqh` into `<MT5_DATA_FOLDER>\MQL5\Include\MarketShiftScalper\`.
3. Copy `mql5/Experts/MarketShiftScalper/MarketShiftScalper.mq5` into `<MT5_DATA_FOLDER>\MQL5\Experts\MarketShiftScalper\MarketShiftScalper.mq5`.
4. Open `MarketShiftScalper.mq5` in **MetaEditor** and press **F7** (Compile) to generate `MarketShiftScalper.ex5` with zero errors.
5. In MT5:
   - Enable **Algo Trading** on the top toolbar.
   - Open a **5-minute (`M5`)** chart for your target symbol (e.g., `XAUUSD_i`, `XAUUSD`, `EURUSD`).
   - Drag `MarketShiftScalper` from **Navigator -> Expert Advisors** onto the chart, allow algorithmic trading in the EA properties, and load a preset from `config/`.

## 2. Broker Compatibility & Symbol Suffix Handling
Brokers frequently append suffixes or prefixes to symbols (for example `XAUUSD_i`, `XAUUSD.raw`, `EURUSD.ecn`, `GBPUSDm`).
- **Automatic Resolution (`ResolveActiveSymbol()`):** If `InpSymbolOverride` is blank, the EA starts with `_Symbol`, strips trailing `_suffix` if needed, and iterates through `InpSuffixCandidates` (`",_i,.raw,.ecn,.pro,m,-n"`), selecting the first valid symbol into Market Watch via `SymbolSelect(..., true)`.
- **Explicit Override:** Set `InpSymbolOverride="XAUUSD_i"` when attaching to a chart or running tests where an exact symbol name is required.
- **Filling Mode Auto-Detection:** `ConfigureOrderFilling()` inspects `SYMBOL_FILLING_MODE` and selects `ORDER_FILLING_FOK`, `ORDER_FILLING_IOC`, or `ORDER_FILLING_RETURN` automatically.

## 3. GitHub Actions Secrets & Composio Integration
Configure these GitHub Actions repository secrets (`Settings -> Secrets and variables -> Actions`):
- `COMPOSIO_API_KEY`: API key for Composio workflow/action triggers.
- `COMPOSIO_ENTITY_ID`: Composio entity/user ID (defaults to `default`).
- `COMPOSIO_BASE_URL`: Composio REST endpoint (defaults to `https://backend.composio.dev/api/v2`).
- `MT5_TERMINAL_PATH`: Optional Windows/VPS runner path to `terminal64.exe` if running a self-hosted MT5 test/deploy runner.

Run local or automated checks using `python/composio_orchestrator.py`:
```bash
python python/composio_orchestrator.py --status --tail 20
python python/composio_orchestrator.py --trigger-kill-switch --composio-action SLACK_SEND_MESSAGE --composio-payload '{"channel":"#alerts","text":"Halt requested"}'
```
