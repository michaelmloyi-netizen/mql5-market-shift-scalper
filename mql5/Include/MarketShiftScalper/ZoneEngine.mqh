//+------------------------------------------------------------------+
//|                                                   ZoneEngine.mqh |
//|    15M Equilibrium (0.5), Premium/Discount, Supply/Demand & Liq  |
//+------------------------------------------------------------------+
#property copyright "Market Shift Scalper Engineering"
#property strict

#include "Types.mqh"

class CZoneEngine
  {
private:
   string          m_symbol;
   ENUM_TIMEFRAMES m_zone_tf;
   int             m_range_lookback;
   double          m_zone_buffer_pts;

public:
   void Init(const string symbol, const ENUM_TIMEFRAMES zone_tf, const int range_lookback, const double zone_buffer_pts)
     {
      m_symbol = symbol;
      m_zone_tf = zone_tf;
      m_range_lookback = MathMax(6, range_lookback);
      m_zone_buffer_pts = MathMax(0.0, zone_buffer_pts);
     }

   SZoneLevel Evaluate(const SStructureState &st)
     {
      SZoneLevel z;
      ZeroMemory(z);
      z.type = ZONE_NONE;

      MqlRates rates[];
      ArraySetAsSeries(rates, true);
      int copied = CopyRates(m_symbol, m_zone_tf, 1, m_range_lookback + 2, rates);
      if(copied < 5)
         return z;

      double range_high = rates[1].high;
      double range_low  = rates[1].low;
      for(int i = 1; i <= MathMin(copied - 1, m_range_lookback); i++)
        {
         if(rates[i].high > range_high)
            range_high = rates[i].high;
         if(rates[i].low < range_low)
            range_low = rates[i].low;
        }

      double eq = 0.5 * (range_high + range_low);
      z.equilibrium = eq;

      double point = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      if(point <= 0.0)
         point = 0.01;
      double buf = m_zone_buffer_pts * point;

      double px = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      if(px <= 0.0)
         px = rates[1].close;

      z.in_discount = (px < eq);
      z.in_premium  = (px > eq);

      // Origin candle approximation for 15M demand (bullish impulse origin) or supply (bearish impulse origin)
      int origin_idx = MathMin(copied - 1, 3);
      for(int i = 1; i <= MathMin(copied - 2, m_range_lookback - 1); i++)
        {
         if(st.active_bias == BIAS_BULLISH && rates[i].close > rates[i].open && rates[i + 1].close < rates[i + 1].open)
           {
            origin_idx = i + 1;
            break;
           }
         if(st.active_bias == BIAS_BEARISH && rates[i].close < rates[i].open && rates[i + 1].close > rates[i + 1].open)
           {
            origin_idx = i + 1;
            break;
           }
        }

      z.formed_time = rates[origin_idx].time;

      if(st.active_bias == BIAS_BULLISH)
        {
         z.type = ZONE_DEMAND;
         z.low  = rates[origin_idx].low - buf;
         z.high = rates[origin_idx].high + buf;
         z.swept_level = range_low;
         // Check liquidity sweep below prior swing/internal low on recent closed 15M bars
         for(int i = 1; i <= MathMin(copied - 1, 4); i++)
           {
            if(rates[i].low < range_low && rates[i].close > rates[i].low)
              {
               z.liquidity_swept = true;
               break;
              }
           }
         // Invalidated if price blasts cleanly below the demand zone
         z.mitigated_or_broken = (rates[1].close < z.low);
        }
      else if(st.active_bias == BIAS_BEARISH)
        {
         z.type = ZONE_SUPPLY;
         z.low  = rates[origin_idx].low - buf;
         z.high = rates[origin_idx].high + buf;
         z.swept_level = range_high;
         // Check liquidity sweep above prior swing/internal high on recent closed 15M bars
         for(int i = 1; i <= MathMin(copied - 1, 4); i++)
           {
            if(rates[i].high > range_high && rates[i].close < rates[i].high)
              {
               z.liquidity_swept = true;
               break;
              }
           }
         // Invalidated if price blasts cleanly above the supply zone
         z.mitigated_or_broken = (rates[1].close > z.high);
        }

      return z;
     }

   bool PriceTappingZone(const SZoneLevel &z, const double price) const
     {
      if(z.type == ZONE_NONE || z.mitigated_or_broken)
         return false;
      return (price >= z.low && price <= z.high);
     }
  };
