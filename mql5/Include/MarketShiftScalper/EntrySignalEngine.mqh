//+------------------------------------------------------------------+
//|                                              EntrySignalEngine.mqh |
//|   5M Liquidity Sweep + Body-Close BOS/MSS + Retest + >= 2.0R Rule |
//+------------------------------------------------------------------+
#property copyright "Market Shift Scalper Engineering"
#property strict

#include "Types.mqh"
#include "ZoneEngine.mqh"

class CEntrySignalEngine
  {
private:
   string          m_symbol;
   ENUM_TIMEFRAMES m_entry_tf;
   int             m_sweep_lookback;
   double          m_min_rr;
   bool            m_require_body_close;
   bool            m_require_zone_tap;

   ENUM_TRADE_GRADE ScoreGrade(const SStructureState &st, const SZoneLevel &z, const bool swept_5m, const bool bos_5m, const double rr) const
     {
      int score = 0;
      if(st.swing_bias == st.active_bias && st.swing_bias != BIAS_NONE)
         score += 1;
      if(st.bos_confirmed_by_close)
         score += 1;
      if((st.active_bias == BIAS_BULLISH && z.in_discount) || (st.active_bias == BIAS_BEARISH && z.in_premium))
         score += 1;
      if(z.liquidity_swept || swept_5m)
         score += 1;
      if(bos_5m)
         score += 1;
      if(rr >= 2.5)
         score += 1;

      if(score >= 5)
         return GRADE_A_PLUS;
      if(score >= 4)
         return GRADE_A;
      if(score >= 3)
         return GRADE_B;
      return GRADE_C;
     }

public:
   void Init(const string symbol, const ENUM_TIMEFRAMES entry_tf, const int sweep_lookback, const double min_rr, const bool require_body_close, const bool require_zone_tap)
     {
      m_symbol = symbol;
      m_entry_tf = entry_tf;
      m_sweep_lookback = MathMax(4, sweep_lookback);
      m_min_rr = MathMax(1.0, min_rr);
      m_require_body_close = require_body_close;
      m_require_zone_tap = require_zone_tap;
     }

   SSignalCandidate Evaluate(const SStructureState &st, const SZoneLevel &z, CZoneEngine &zone_engine)
     {
      SSignalCandidate sig;
      ZeroMemory(sig);
      sig.valid = false;
      sig.rr_ratio = 0.0;
      sig.grade = GRADE_C;

      if(st.choppy_no_trade || st.active_bias == BIAS_NONE)
        {
         sig.reason = "no_bias_or_chop";
         return sig;
        }

      if(z.type == ZONE_NONE || z.mitigated_or_broken)
        {
         sig.reason = "no_valid_15m_zone";
         return sig;
        }

      double ask = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      double bid = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      if(ask <= 0.0 || bid <= 0.0)
        {
         sig.reason = "invalid_quotes";
         return sig;
        }

      double check_px = (st.active_bias == BIAS_BULLISH) ? ask : bid;
      if(m_require_zone_tap && !zone_engine.PriceTappingZone(z, check_px))
        {
         sig.reason = "price_not_in_15m_zone";
         return sig;
        }

      // Location filter: discount for buys, premium for sells
      if(st.active_bias == BIAS_BULLISH && !z.in_discount)
        {
         sig.reason = "buy_outside_discount";
         return sig;
        }
      if(st.active_bias == BIAS_BEARISH && !z.in_premium)
        {
         sig.reason = "sell_outside_premium";
         return sig;
        }

      MqlRates m5[];
      ArraySetAsSeries(m5, true);
      int copied = CopyRates(m_symbol, m_entry_tf, 1, m_sweep_lookback + 4, m5);
      if(copied < 5)
        {
         sig.reason = "insufficient_5m_bars";
         return sig;
        }

      sig.signal_time = m5[1].time;

      double prior_high = m5[2].high;
      double prior_low  = m5[2].low;
      for(int i = 2; i <= MathMin(copied - 1, m_sweep_lookback); i++)
        {
         if(m5[i].high > prior_high)
            prior_high = m5[i].high;
         if(m5[i].low < prior_low)
            prior_low = m5[i].low;
        }

      int digits = (int)SymbolInfoInteger(m_symbol, SYMBOL_DIGITS);
      double point = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      if(point <= 0.0)
         point = 0.01;

      if(st.active_bias == BIAS_BULLISH)
        {
         // 1) 5M Liquidity sweep below prior low (wick below low, body/close reclaiming)
         bool swept_5m = (m5[1].low < prior_low && m5[1].close > m5[1].low) || (m5[2].low < prior_low && m5[1].close > m5[1].open);
         // 2) 5M Market shift / BOS confirmed by candle body close above prior high
         bool bos_5m = m_require_body_close ? (m5[1].close > prior_high) : (m5[1].high > prior_high);

         if(!swept_5m && !z.liquidity_swept)
           {
            sig.reason = "missing_liquidity_sweep_buy";
            return sig;
           }
         if(!bos_5m)
           {
            sig.reason = "missing_5m_close_bos_buy";
            return sig;
           }

         double entry = NormalizeDouble(ask, digits);
         double sl_raw = MathMin(m5[1].low, z.low) - (5.0 * point);
         double sl = NormalizeDouble(sl_raw, digits);
         if(sl >= entry)
           {
            sig.reason = "invalid_buy_sl";
            return sig;
           }

         double risk = entry - sl;
         double tp_min = entry + (risk * m_min_rr);
         double tp_zone = (z.high > tp_min) ? z.high : tp_min;
         double tp = NormalizeDouble(tp_min, digits);
         if(tp_zone > tp_min)
            tp = NormalizeDouble(tp_zone, digits);

         double reward = tp - entry;
         double rr = (risk > 0.0) ? (reward / risk) : 0.0;
         if(rr < m_min_rr)
           {
            sig.reason = "rr_below_minimum_buy";
            return sig;
           }

         sig.valid = true;
         sig.order_type = ORDER_TYPE_BUY;
         sig.entry_price = entry;
         sig.stop_loss = sl;
         sig.take_profit = tp;
         sig.rr_ratio = rr;
         sig.grade = ScoreGrade(st, z, swept_5m, bos_5m, rr);
         sig.reason = "mss_5m_buy_confirmed";
         return sig;
        }
      else // BIAS_BEARISH
        {
         bool swept_5m = (m5[1].high > prior_high && m5[1].close < m5[1].high) || (m5[2].high > prior_high && m5[1].close < m5[1].open);
         bool bos_5m = m_require_body_close ? (m5[1].close < prior_low) : (m5[1].low < prior_low);

         if(!swept_5m && !z.liquidity_swept)
           {
            sig.reason = "missing_liquidity_sweep_sell";
            return sig;
           }
         if(!bos_5m)
           {
            sig.reason = "missing_5m_close_bos_sell";
            return sig;
           }

         double entry = NormalizeDouble(bid, digits);
         double sl_raw = MathMax(m5[1].high, z.high) + (5.0 * point);
         double sl = NormalizeDouble(sl_raw, digits);
         if(sl <= entry)
           {
            sig.reason = "invalid_sell_sl";
            return sig;
           }

         double risk = sl - entry;
         double tp_min = entry - (risk * m_min_rr);
         double tp = NormalizeDouble(tp_min, digits);

         double reward = entry - tp;
         double rr = (risk > 0.0) ? (reward / risk) : 0.0;
         if(rr < m_min_rr)
           {
            sig.reason = "rr_below_minimum_sell";
            return sig;
           }

         sig.valid = true;
         sig.order_type = ORDER_TYPE_SELL;
         sig.entry_price = entry;
         sig.stop_loss = sl;
         sig.take_profit = tp;
         sig.rr_ratio = rr;
         sig.grade = ScoreGrade(st, z, swept_5m, bos_5m, rr);
         sig.reason = "mss_5m_sell_confirmed";
         return sig;
        }
     }
  };
