//+------------------------------------------------------------------+
//|                                                StructureEngine.mqh |
//|    1H Swing & Internal Market Structure with Body-Close BOS Rule |
//+------------------------------------------------------------------+
#property copyright "Market Shift Scalper Engineering"
#property strict

#include "Types.mqh"

class CStructureEngine
  {
private:
   string          m_symbol;
   ENUM_TIMEFRAMES m_htf_structure;
   int             m_swing_lookback;
   int             m_internal_lookback;
   bool            m_require_body_close;

   bool FindSwingExtremes(const int bars_count, const int lookback, double &out_high, double &out_low, int &out_high_idx, int &out_low_idx)
     {
      MqlRates rates[];
      ArraySetAsSeries(rates, true);
      int copied = CopyRates(m_symbol, m_htf_structure, 1, bars_count, rates);
      if(copied < lookback + 2)
         return false;

      out_high = rates[1].high;
      out_low  = rates[1].low;
      out_high_idx = 1;
      out_low_idx  = 1;

      int limit = MathMin(copied - 1, lookback);
      for(int i = 1; i <= limit; i++)
        {
         if(rates[i].high > out_high)
           {
            out_high = rates[i].high;
            out_high_idx = i;
           }
         if(rates[i].low < out_low)
           {
            out_low = rates[i].low;
            out_low_idx = i;
           }
        }
      return true;
     }

   ENUM_TREND_BIAS DetectCloseBreakBias(const int lookback, double &out_ref_high, double &out_ref_low, datetime &out_bos_time, bool &out_close_ok)
     {
      MqlRates rates[];
      ArraySetAsSeries(rates, true);
      int need = lookback + 4;
      int copied = CopyRates(m_symbol, m_htf_structure, 1, need, rates);
      if(copied < 5)
        {
         out_close_ok = false;
         return BIAS_NONE;
        }

      // Closed bar 1 is the most recently completed HTF bar; bar 2 is prior bar
      double prev_high = rates[2].high;
      double prev_low  = rates[2].low;
      for(int i = 2; i <= MathMin(copied - 1, lookback); i++)
        {
         if(rates[i].high > prev_high)
            prev_high = rates[i].high;
         if(rates[i].low < prev_low)
            prev_low = rates[i].low;
        }

      out_ref_high = prev_high;
      out_ref_low  = prev_low;
      out_bos_time = rates[1].time;

      double c1 = m_require_body_close ? rates[1].close : rates[1].high;
      double c1_low = m_require_body_close ? rates[1].close : rates[1].low;

      bool bull_break = (c1 > prev_high);
      bool bear_break = (c1_low < prev_low);

      if(bull_break && !bear_break)
        {
         out_close_ok = true;
         return BIAS_BULLISH;
        }
      if(bear_break && !bull_break)
        {
         out_close_ok = true;
         return BIAS_BEARISH;
        }

      // Fallback to directional candle sequence if no fresh breakout on bar 1
      if(rates[1].close > rates[2].close && rates[2].close > rates[3].close)
        {
         out_close_ok = true;
         return BIAS_BULLISH;
        }
      if(rates[1].close < rates[2].close && rates[2].close < rates[3].close)
        {
         out_close_ok = true;
         return BIAS_BEARISH;
        }

      out_close_ok = false;
      return BIAS_NONE;
     }

public:
   void Init(const string symbol, const ENUM_TIMEFRAMES htf_structure, const int swing_lookback, const int internal_lookback, const bool require_body_close)
     {
      m_symbol = symbol;
      m_htf_structure = htf_structure;
      m_swing_lookback = MathMax(5, swing_lookback);
      m_internal_lookback = MathMax(3, internal_lookback);
      m_require_body_close = require_body_close;
     }

   SStructureState Evaluate()
     {
      SStructureState st;
      ZeroMemory(st);
      st.swing_bias = BIAS_NONE;
      st.internal_bias = BIAS_NONE;
      st.active_bias = BIAS_NONE;

      double sw_h = 0.0, sw_l = 0.0;
      int sw_hi = 1, sw_li = 1;
      if(!FindSwingExtremes(m_swing_lookback + 6, m_swing_lookback, sw_h, sw_l, sw_hi, sw_li))
        {
         st.choppy_no_trade = true;
         return st;
        }

      st.swing_high = sw_h;
      st.swing_low  = sw_l;

      double ref_sh = 0.0, ref_sl = 0.0;
      datetime bos_t = 0;
      bool close_ok = false;
      st.swing_bias = DetectCloseBreakBias(m_swing_lookback, ref_sh, ref_sl, bos_t, close_ok);

      double in_h = 0.0, in_l = 0.0;
      int in_hi = 1, in_li = 1;
      FindSwingExtremes(m_internal_lookback + 4, m_internal_lookback, in_h, in_l, in_hi, in_li);
      st.internal_high = in_h;
      st.internal_low  = in_l;

      double ref_ih = 0.0, ref_il = 0.0;
      datetime ibos_t = 0;
      bool iclose_ok = false;
      st.internal_bias = DetectCloseBreakBias(m_internal_lookback, ref_ih, ref_il, ibos_t, iclose_ok);

      st.last_bos_time = (ibos_t > bos_t) ? ibos_t : bos_t;
      st.bos_confirmed_by_close = (close_ok || iclose_ok);

      // Video rule: prioritize internal orderflow when clear, while respecting macro/chop guardrails.
      if(st.internal_bias != BIAS_NONE)
         st.active_bias = st.internal_bias;
      else if(st.swing_bias != BIAS_NONE)
         st.active_bias = st.swing_bias;
      else
         st.active_bias = BIAS_NONE;

      // Stay out when structure is completely ambiguous/choppy
      if(st.active_bias == BIAS_NONE || !st.bos_confirmed_by_close)
         st.choppy_no_trade = true;
      else
         st.choppy_no_trade = false;

      return st;
     }
  };
