//+------------------------------------------------------------------+
//|                                                        Types.mqh |
//|                    Core Data Structures & Enums for Market Shift |
//+------------------------------------------------------------------+
#property copyright "Market Shift Scalper Engineering"
#property strict

enum ENUM_TREND_BIAS
  {
   BIAS_NONE    = 0,
   BIAS_BULLISH = 1,
   BIAS_BEARISH = -1
  };

enum ENUM_ZONE_TYPE
  {
   ZONE_NONE   = 0,
   ZONE_DEMAND = 1,
   ZONE_SUPPLY = -1
  };

enum ENUM_TRADE_GRADE
  {
   GRADE_C  = 0,
   GRADE_B  = 1,
   GRADE_A  = 2,
   GRADE_A_PLUS = 3
  };

struct SStructureState
  {
   ENUM_TREND_BIAS swing_bias;
   ENUM_TREND_BIAS internal_bias;
   ENUM_TREND_BIAS active_bias;
   double          swing_high;
   double          swing_low;
   double          internal_high;
   double          internal_low;
   datetime        last_bos_time;
   bool            bos_confirmed_by_close;
   bool            choppy_no_trade;
  };

struct SZoneLevel
  {
   ENUM_ZONE_TYPE  type;
   double          low;
   double          high;
   double          equilibrium;
   bool            in_discount;
   bool            in_premium;
   bool            liquidity_swept;
   double          swept_level;
   datetime        formed_time;
   bool            mitigated_or_broken;
  };

struct SSignalCandidate
  {
   bool            valid;
   ENUM_ORDER_TYPE order_type;
   ENUM_TRADE_GRADE grade;
   double          entry_price;
   double          stop_loss;
   double          take_profit;
   double          rr_ratio;
   string          reason;
   datetime        signal_time;
  };

struct SFailsafeState
  {
   bool            trading_halted;
   string          halt_reason;
   double          day_start_equity;
   double          day_realized_pnl;
   double          day_peak_pnl;
   int             trades_opened_today;
   int             consecutive_errors;
   datetime        last_reset_day;
   datetime        news_lock_until;
  };
