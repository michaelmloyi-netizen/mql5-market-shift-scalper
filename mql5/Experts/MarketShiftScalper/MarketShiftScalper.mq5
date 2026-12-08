//+------------------------------------------------------------------+
//|                                         MarketShiftScalper.mq5 |
//|    1H Structure + 15M Zone/Liquidity + 5M MSS Scalping Expert    |
//+------------------------------------------------------------------+
#property copyright "Market Shift Scalper Engineering"
#property version   "1.00"
#property strict

#include <Trade/Trade.mqh>
#include "../../Include/MarketShiftScalper/Types.mqh"
#include "../../Include/MarketShiftScalper/StructureEngine.mqh"
#include "../../Include/MarketShiftScalper/ZoneEngine.mqh"
#include "../../Include/MarketShiftScalper/EntrySignalEngine.mqh"
#include "../../Include/MarketShiftScalper/RiskGuardEngine.mqh"
#include "../../Include/MarketShiftScalper/TelemetryLogger.mqh"

//--- Strategy Inputs
input group "=== Strategy & Timeframes ==="
input ENUM_TIMEFRAMES InpStructureTF       = PERIOD_H1;    // 1H Structure Bias Timeframe
input ENUM_TIMEFRAMES InpZoneTF            = PERIOD_M15;   // 15M Zone & Liquidity Timeframe
input ENUM_TIMEFRAMES InpEntryTF           = PERIOD_M5;    // 5M Entry Execution Timeframe
input int             InpSwingLookback     = 24;           // 1H Swing Structure Lookback Bars
input int             InpInternalLookback  = 8;            // 1H Internal Structure Lookback Bars
input int             InpZoneRangeLookback = 20;           // 15M Premium/Discount & Liquidity Lookback
input double          InpZoneBufferPts     = 30.0;         // 15M Zone Padding (Points)
input int             InpSweepLookback     = 8;            // 5M Liquidity Sweep Lookback Bars
input double          InpMinRR             = 2.0;          // Minimum Reward-to-Risk Ratio (>= 2.0R)
input bool            InpRequireBodyClose  = true;         // Require Candle Body Close for BOS/MSS
input bool            InpRequireZoneTap    = true;         // Require Price Tapping 15M Supply/Demand Zone

//--- Risk & Guardrail Inputs
input group "=== Risk & Guardrails ==="
input ulong           InpMagicNumber       = 20261208;     // Expert Magic Number
input double          InpBaseRiskPct       = 0.75;         // Base Risk Per Trade (% Equity, 0.5-1.0%)
input double          InpAPlusRiskPct      = 1.00;         // A+ Setup Risk Per Trade (% Equity)
input double          InpMaxDailyLossPct   = 2.00;         // Max Daily Loss Circuit Breaker (% Equity)
input double          InpMaxDailyProfitPct = 5.00;         // Max Daily Profit Lock (% Equity)
input int             InpMaxTradesPerDay   = 3;            // Max New Trades Per Day
input int             InpMaxConcurrent     = 1;            // Max Concurrent Open Positions on Symbol
input double          InpMaxSpreadPts      = 60.0;         // Max Allowed Spread (Points)
input int             InpMaxSlippagePts    = 20;           // Max Allowed Execution Slippage (Points)
input int             InpMaxConsecErrors   = 5;            // Halt After N Consecutive Order/Bridge Errors

//--- Session & News Inputs
input group "=== Session & News Filters ==="
input bool            InpLondonOnly        = true;         // Trade Exclusively During London Session
input int             InpLondonStartUTC    = 7;            // London Session Start Hour (UTC)
input int             InpLondonEndUTC      = 16;           // London Session End Hour (UTC)
input int             InpNewsBufferMins    = 15;           // High-Impact USD News Buffer (+/- Minutes)

//--- Trade Management & Telemetry
input group "=== Management & Telemetry ==="
input bool            InpUseBreakEven      = true;         // Move SL to Break-Even
input double          InpBeTriggerR        = 1.0;          // Break-Even Trigger Multiple (R)
input bool            InpUseTrailing       = true;         // Enable Trailing Stop After Trigger
input double          InpTrailStartR       = 1.5;          // Trailing Start Multiple (R)
input double          InpTrailStepR        = 0.5;          // Trailing Step Multiple (R)
input string          InpSymbolOverride    = "";           // Optional Explicit Symbol (Blank = Chart Symbol)
input string          InpSuffixCandidates  = ",_i,.raw,.ecn,.pro,m,-n"; // Suffixes Tested if Exact Symbol Missing
input string          InpLogPrefix         = "market_shift_scalper_telemetry"; // Common File Prefix
input bool            InpEnableTelemetry   = true;         // Write CSV & JSONL Telemetry Logs

string           g_symbol;
CTrade           g_trade;
CStructureEngine g_structure;
CZoneEngine      g_zone;
CEntrySignalEngine g_entry;
CRiskGuardEngine g_risk;
CTelemetryLogger g_logger;
SFailsafeState   g_fs;
datetime         g_last_m5_bar_time = 0;

string ResolveActiveSymbol()
  {
   string cand = (StringLen(InpSymbolOverride) > 0) ? InpSymbolOverride : _Symbol;
   if(SymbolSelect(cand, true))
      return cand;

   string base = cand;
   int sep = StringFind(base, "_");
   if(sep > 0)
      base = StringSubstr(base, 0, sep);

   string parts[];
   int n = StringSplit(InpSuffixCandidates, ',', parts);
   for(int i = 0; i < n; i++)
     {
      string sfx = parts[i];
      StringTrimLeft(sfx);
      StringTrimRight(sfx);
      string test_sym = base + sfx;
      if(SymbolSelect(test_sym, true))
         return test_sym;
     }
   return cand;
  }

void ConfigureOrderFilling(const string sym)
  {
   uint filling = (uint)SymbolInfoInteger(sym, SYMBOL_FILLING_MODE);
   if((filling & SYMBOL_FILLING_FOK) == SYMBOL_FILLING_FOK)
      g_trade.SetTypeFilling(ORDER_FILLING_FOK);
   else if((filling & SYMBOL_FILLING_IOC) == SYMBOL_FILLING_IOC)
      g_trade.SetTypeFilling(ORDER_FILLING_IOC);
   else
      g_trade.SetTypeFilling(ORDER_FILLING_RETURN);
  }

int OnInit()
  {
   g_symbol = ResolveActiveSymbol();
   if(!SymbolSelect(g_symbol, true))
     {
      PrintFormat("MarketShiftScalper: failed to select symbol %s", g_symbol);
      return INIT_FAILED;
     }

   g_trade.SetExpertMagicNumber(InpMagicNumber);
   g_trade.SetDeviationInPoints(InpMaxSlippagePts);
   ConfigureOrderFilling(g_symbol);

   g_structure.Init(g_symbol, InpStructureTF, InpSwingLookback, InpInternalLookback, InpRequireBodyClose);
   g_zone.Init(g_symbol, InpZoneTF, InpZoneRangeLookback, InpZoneBufferPts);
   g_entry.Init(g_symbol, InpEntryTF, InpSweepLookback, InpMinRR, InpRequireBodyClose, InpRequireZoneTap);
   g_risk.Init(
      g_symbol,
      InpMagicNumber,
      InpBaseRiskPct,
      InpAPlusRiskPct,
      InpMaxDailyLossPct,
      InpMaxDailyProfitPct,
      InpMaxTradesPerDay,
      InpMaxConcurrent,
      InpMaxSpreadPts,
      InpMaxSlippagePts,
      InpLondonOnly,
      InpLondonStartUTC,
      InpLondonEndUTC,
      InpNewsBufferMins,
      InpUseBreakEven,
      InpBeTriggerR,
      InpUseTrailing,
      InpTrailStartR,
      InpTrailStepR
   );
   g_logger.Init(InpLogPrefix, InpEnableTelemetry);

   ZeroMemory(g_fs);
   g_fs.day_start_equity = AccountInfoDouble(ACCOUNT_EQUITY);
   g_fs.last_reset_day = TimeCurrent();

   g_logger.LogEvent("INIT", g_symbol, StringFormat("magic=%I64u tf=%s", InpMagicNumber, EnumToString(InpEntryTF)), 0);
   return INIT_SUCCEEDED;
  }

void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
  {
   if(trans.type == TRADE_TRANSACTION_DEAL_ADD)
     {
      ulong deal_ticket = trans.deal;
      if(deal_ticket > 0 && HistoryDealSelect(deal_ticket))
        {
         string deal_sym = HistoryDealGetString(deal_ticket, DEAL_SYMBOL);
         long deal_magic = HistoryDealGetInteger(deal_ticket, DEAL_MAGIC);
         long entry_type = HistoryDealGetInteger(deal_ticket, DEAL_ENTRY);
         if(deal_sym == g_symbol && (ulong)deal_magic == InpMagicNumber)
           {
            if(entry_type == DEAL_ENTRY_OUT || entry_type == DEAL_ENTRY_INOUT)
              {
               double profit = HistoryDealGetDouble(deal_ticket, DEAL_PROFIT)
                             + HistoryDealGetDouble(deal_ticket, DEAL_SWAP)
                             + HistoryDealGetDouble(deal_ticket, DEAL_COMMISSION);
               g_fs.day_realized_pnl += profit;
               g_logger.LogEvent("DEAL_CLOSE", g_symbol, StringFormat("ticket=%I64u pnl=%.2f", deal_ticket, profit), result.retcode);
              }
           }
        }
     }
  }

void OnTick()
  {
   datetime now_t = TimeCurrent();
   g_risk.RefreshDayState(g_fs, now_t);

   datetime lock_until = 0;
   if(g_risk.IsHighImpactUsdNewsWindow(now_t, lock_until))
     {
      g_fs.news_lock_until = lock_until;
     }

   g_risk.ManageOpenPositions(g_trade);

   if(g_fs.trading_halted)
      return;

   // Evaluate new closed 5M candle for entries
   datetime m5_times[];
   ArraySetAsSeries(m5_times, true);
   if(CopyTime(g_symbol, InpEntryTF, 0, 2, m5_times) < 2)
      return;

   datetime closed_bar_time = m5_times[1];
   if(closed_bar_time == g_last_m5_bar_time)
      return;
   g_last_m5_bar_time = closed_bar_time;

   SStructureState st = g_structure.Evaluate();
   SZoneLevel z = g_zone.Evaluate(st);
   SSignalCandidate sig = g_entry.Evaluate(st, z, g_zone);

   string reject_reason = "";
   if(!g_risk.CanOpenTrade(g_fs, sig, reject_reason))
     {
      g_logger.LogEvent("SKIP", g_symbol, StringFormat("reason=%s swing=%d internal=%d", reject_reason, st.swing_bias, st.internal_bias), 0);
      return;
     }

   double lots = g_risk.CalculateLotSize(sig);
   if(lots <= 0.0)
     {
      g_logger.LogEvent("SKIP", g_symbol, "reason=invalid_lot_size", 0);
      return;
     }

   bool sent = false;
   if(sig.order_type == ORDER_TYPE_BUY)
      sent = g_trade.Buy(lots, g_symbol, sig.entry_price, sig.stop_loss, sig.take_profit, "MSS_SCALP_BUY");
   else if(sig.order_type == ORDER_TYPE_SELL)
      sent = g_trade.Sell(lots, g_symbol, sig.entry_price, sig.stop_loss, sig.take_profit, "MSS_SCALP_SELL");

   uint ret = g_trade.ResultRetcode();
   if(sent && (ret == TRADE_RETCODE_DONE || ret == TRADE_RETCODE_PLACED || ret == TRADE_RETCODE_DONE_PARTIAL))
     {
      g_fs.trades_opened_today++;
      g_fs.consecutive_errors = 0;
      g_logger.LogEvent(
         "ORDER_OPEN",
         g_symbol,
         StringFormat("type=%d lots=%.2f entry=%.5f sl=%.5f tp=%.5f rr=%.2f grade=%d", sig.order_type, lots, sig.entry_price, sig.stop_loss, sig.take_profit, sig.rr_ratio, sig.grade),
         ret
      );
     }
   else
     {
      g_fs.consecutive_errors++;
      g_logger.LogEvent(
         "ORDER_FAIL",
         g_symbol,
         StringFormat("type=%d lots=%.2f err=%s consec=%d", sig.order_type, lots, g_trade.ResultRetcodeDescription(), g_fs.consecutive_errors),
         ret
      );
      if(g_fs.consecutive_errors >= InpMaxConsecErrors)
        {
         g_fs.trading_halted = true;
         g_fs.halt_reason = "consecutive_order_errors";
         g_logger.LogEvent("HALT", g_symbol, "reason=consecutive_order_errors", ret);
        }
     }
  }
