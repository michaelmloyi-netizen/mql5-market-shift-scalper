//+------------------------------------------------------------------+
//|                                               RiskGuardEngine.mqh |
//| Risk Sizing, Session/News/Spread Guards, Circuit Breakers & BE/TS |
//+------------------------------------------------------------------+
#property copyright "Market Shift Scalper Engineering"
#property strict

#include <Trade/Trade.mqh>
#include "Types.mqh"

class CRiskGuardEngine
  {
private:
   string          m_symbol;
   ulong           m_magic;
   double          m_base_risk_pct;
   double          m_a_plus_risk_pct;
   double          m_max_daily_loss_pct;
   double          m_max_daily_profit_pct;
   int             m_max_trades_per_day;
   int             m_max_concurrent_trades;
   double          m_max_spread_points;
   int             m_max_slippage_points;
   bool            m_london_only;
   int             m_london_start_hour_utc;
   int             m_london_end_hour_utc;
   int             m_news_buffer_minutes;
   bool            m_use_break_even;
   double          m_be_trigger_r;
   bool            m_use_trailing;
   double          m_trail_start_r;
   double          m_trail_step_r;

public:
   void Init(
      const string symbol,
      const ulong magic,
      const double base_risk_pct,
      const double a_plus_risk_pct,
      const double max_daily_loss_pct,
      const double max_daily_profit_pct,
      const int max_trades_per_day,
      const int max_concurrent_trades,
      const double max_spread_points,
      const int max_slippage_points,
      const bool london_only,
      const int london_start_hour_utc,
      const int london_end_hour_utc,
      const int news_buffer_minutes,
      const bool use_break_even,
      const double be_trigger_r,
      const bool use_trailing,
      const double trail_start_r,
      const double trail_step_r)
     {
      m_symbol = symbol;
      m_magic = magic;
      m_base_risk_pct = MathMax(0.05, base_risk_pct);
      m_a_plus_risk_pct = MathMax(m_base_risk_pct, a_plus_risk_pct);
      m_max_daily_loss_pct = MathMax(0.1, max_daily_loss_pct);
      m_max_daily_profit_pct = MathMax(0.1, max_daily_profit_pct);
      m_max_trades_per_day = MathMax(1, max_trades_per_day);
      m_max_concurrent_trades = MathMax(1, max_concurrent_trades);
      m_max_spread_points = MathMax(1.0, max_spread_points);
      m_max_slippage_points = MathMax(0, max_slippage_points);
      m_london_only = london_only;
      m_london_start_hour_utc = london_start_hour_utc;
      m_london_end_hour_utc = london_end_hour_utc;
      m_news_buffer_minutes = MathMax(0, news_buffer_minutes);
      m_use_break_even = use_break_even;
      m_be_trigger_r = MathMax(0.2, be_trigger_r);
      m_use_trailing = use_trailing;
      m_trail_start_r = MathMax(0.5, trail_start_r);
      m_trail_step_r = MathMax(0.1, trail_step_r);
     }

   void RefreshDayState(SFailsafeState &fs, const datetime now_time)
     {
      MqlDateTime dt_now, dt_last;
      TimeToStruct(now_time, dt_now);
      TimeToStruct(fs.last_reset_day, dt_last);

      bool new_day = (fs.last_reset_day == 0) ||
                     (dt_now.year != dt_last.year || dt_now.day_of_year != dt_last.day_of_year);

      if(new_day)
        {
         fs.last_reset_day = now_time;
         fs.day_start_equity = AccountInfoDouble(ACCOUNT_EQUITY);
         fs.day_realized_pnl = 0.0;
         fs.day_peak_pnl = 0.0;
         fs.trades_opened_today = 0;
         fs.consecutive_errors = 0;
         // Preserve manual or catastrophic halts across day unless clean reset
         if(fs.halt_reason == "max_daily_loss" || fs.halt_reason == "max_daily_profit" || fs.halt_reason == "max_trades_per_day")
           {
            fs.trading_halted = false;
            fs.halt_reason = "";
           }
        }

      double equity = AccountInfoDouble(ACCOUNT_EQUITY);
      double floating_pnl = equity - AccountInfoDouble(ACCOUNT_BALANCE);
      double total_day_pnl = fs.day_realized_pnl + floating_pnl;
      if(total_day_pnl > fs.day_peak_pnl)
         fs.day_peak_pnl = total_day_pnl;

      double ref_eq = (fs.day_start_equity > 0.0) ? fs.day_start_equity : equity;
      double loss_cap = -MathAbs(ref_eq * (m_max_daily_loss_pct / 100.0));
      double profit_cap = MathAbs(ref_eq * (m_max_daily_profit_pct / 100.0));

      if(total_day_pnl <= loss_cap)
        {
         fs.trading_halted = true;
         fs.halt_reason = "max_daily_loss";
        }
      else if(total_day_pnl >= profit_cap)
        {
         fs.trading_halted = true;
         fs.halt_reason = "max_daily_profit";
        }
      else if(fs.trades_opened_today >= m_max_trades_per_day)
        {
         fs.trading_halted = true;
         fs.halt_reason = "max_trades_per_day";
        }
     }

   bool IsWithinLondonSession(const datetime now_time) const
     {
      if(!m_london_only)
         return true;
      MqlDateTime dt;
      TimeGMT(dt);
      if(dt.hour == 0 && dt.min == 0 && now_time > 0)
         TimeToStruct(now_time, dt);
      if(m_london_start_hour_utc <= m_london_end_hour_utc)
         return (dt.hour >= m_london_start_hour_utc && dt.hour < m_london_end_hour_utc);
      return (dt.hour >= m_london_start_hour_utc || dt.hour < m_london_end_hour_utc);
     }

   bool IsHighImpactUsdNewsWindow(const datetime now_time, datetime &out_lock_until) const
     {
      if(m_news_buffer_minutes <= 0)
         return false;

      // Scan MQL5 economic calendar for high-impact USD events within +/- news_buffer_minutes
      MqlCalendarValue values[];
      datetime from_t = now_time - (m_news_buffer_minutes * 60);
      datetime to_t   = now_time + (m_news_buffer_minutes * 60);
      int count = CalendarValueHistory(values, from_t, to_t, "USD", NULL);
      for(int i = 0; i < count; i++)
        {
         MqlCalendarEvent ev;
         if(CalendarEventById(values[i].event_id, ev))
           {
            if(ev.importance == CALENDAR_IMPORTANCE_HIGH)
              {
               out_lock_until = values[i].time + (m_news_buffer_minutes * 60);
               return true;
              }
           }
        }
      return false;
     }

   int CountOpenPositions() const
     {
      int total = 0;
      for(int i = PositionsTotal() - 1; i >= 0; i--)
        {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0)
            continue;
         if(PositionGetString(POSITION_SYMBOL) == m_symbol && (ulong)PositionGetInteger(POSITION_MAGIC) == m_magic)
            total++;
        }
      return total;
     }

   bool CanOpenTrade(const SFailsafeState &fs, const SSignalCandidate &sig, string &out_reject_reason) const
     {
      if(!sig.valid)
        {
         out_reject_reason = sig.reason;
         return false;
        }
      if(fs.trading_halted)
        {
         out_reject_reason = "halted:" + fs.halt_reason;
         return false;
        }
      if(fs.news_lock_until > 0 && TimeCurrent() < fs.news_lock_until)
        {
         out_reject_reason = "high_impact_usd_news_lock";
         return false;
        }
      if(!IsWithinLondonSession(TimeCurrent()))
        {
         out_reject_reason = "outside_london_session";
         return false;
        }
      if(CountOpenPositions() >= m_max_concurrent_trades)
        {
         out_reject_reason = "max_concurrent_trades_reached";
         return false;
        }

      long spread_pts = SymbolInfoInteger(m_symbol, SYMBOL_SPREAD);
      if((double)spread_pts > m_max_spread_points)
        {
         out_reject_reason = "spread_too_wide";
         return false;
        }

      if(sig.rr_ratio < m_min_rr)
        {
         out_reject_reason = "rr_below_threshold";
         return false;
        }

      // Skip weak C-grade setups when base risk discipline is enforced
      if(sig.grade == GRADE_C)
        {
         out_reject_reason = "grade_c_filtered";
         return false;
        }

      return true;
     }

   double CalculateLotSize(const SSignalCandidate &sig) const
     {
      double equity = AccountInfoDouble(ACCOUNT_EQUITY);
      if(equity <= 0.0)
         equity = AccountInfoDouble(ACCOUNT_BALANCE);

      double risk_pct = (sig.grade == GRADE_A_PLUS) ? m_a_plus_risk_pct : m_base_risk_pct;
      double risk_dollars = equity * (risk_pct / 100.0);

      double stop_dist = MathAbs(sig.entry_price - sig.stop_loss);
      double tick_size = SymbolInfoDouble(m_symbol, SYMBOL_TRADE_TICK_SIZE);
      double tick_val  = SymbolInfoDouble(m_symbol, SYMBOL_TRADE_TICK_VALUE);
      double vol_min   = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MIN);
      double vol_max   = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MAX);
      double vol_step  = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_STEP);

      if(tick_size <= 0.0) tick_size = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      if(vol_step <= 0.0)  vol_step = 0.01;
      if(vol_min <= 0.0)   vol_min = vol_step;
      if(vol_max <= 0.0)   vol_max = 100.0;

      double ticks = (tick_size > 0.0) ? (stop_dist / tick_size) : 0.0;
      double loss_per_lot = ticks * tick_val;
      double raw_lots = (loss_per_lot > 0.0) ? (risk_dollars / loss_per_lot) : vol_min;

      double steps = MathFloor(raw_lots / vol_step);
      double lots = steps * vol_step;
      if(lots < vol_min)
         lots = vol_min;
      if(lots > vol_max)
         lots = vol_max;

      // Clamp volume by free margin safety check
      double margin_needed = 0.0;
      if(OrderCalcMargin(sig.order_type, m_symbol, lots, sig.entry_price, margin_needed))
        {
         double free_margin = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
         while(lots > vol_min && margin_needed > free_margin * 0.80)
           {
            lots = MathMax(vol_min, NormalizeDouble(lots - vol_step, 2));
            if(!OrderCalcMargin(sig.order_type, m_symbol, lots, sig.entry_price, margin_needed))
               break;
           }
        }

      int vol_digits = 2;
      if(vol_step >= 1.0) vol_digits = 0;
      else if(vol_step >= 0.1) vol_digits = 1;
      return NormalizeDouble(lots, vol_digits);
     }

   void ManageOpenPositions(CTrade &trade)
     {
      if(!m_use_break_even && !m_use_trailing)
         return;

      int digits = (int)SymbolInfoInteger(m_symbol, SYMBOL_DIGITS);
      double point = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      if(point <= 0.0)
         point = 0.01;

      for(int i = PositionsTotal() - 1; i >= 0; i--)
        {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0)
            continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol || (ulong)PositionGetInteger(POSITION_MAGIC) != m_magic)
            continue;

         long pos_type = PositionGetInteger(POSITION_TYPE);
         double open_px = PositionGetDouble(POSITION_PRICE_OPEN);
         double sl      = PositionGetDouble(POSITION_SL);
         double tp      = PositionGetDouble(POSITION_TP);
         double bid     = SymbolInfoDouble(m_symbol, SYMBOL_BID);
         double ask     = SymbolInfoDouble(m_symbol, SYMBOL_ASK);

         if(sl <= 0.0)
            continue;

         double init_risk = MathAbs(open_px - sl);
         if(init_risk <= 0.0)
            continue;

         if(pos_type == POSITION_TYPE_BUY)
           {
            double cur_r = (bid - open_px) / init_risk;
            double new_sl = sl;

            if(m_use_break_even && cur_r >= m_be_trigger_r)
              {
               double be_px = NormalizeDouble(open_px + (2.0 * point), digits);
               if(be_px > new_sl)
                  new_sl = be_px;
              }
            if(m_use_trailing && cur_r >= m_trail_start_r)
              {
               double trail_px = NormalizeDouble(bid - (init_risk * m_trail_step_r), digits);
               if(trail_px > new_sl && trail_px < bid - (5.0 * point))
                  new_sl = trail_px;
              }
            if(new_sl > sl + (point * 0.5))
              {
               trade.PositionModify(ticket, new_sl, tp);
              }
           }
         else if(pos_type == POSITION_TYPE_SELL)
           {
            double cur_r = (open_px - ask) / init_risk;
            double new_sl = sl;

            if(m_use_break_even && cur_r >= m_be_trigger_r)
              {
               double be_px = NormalizeDouble(open_px - (2.0 * point), digits);
               if(sl == 0.0 || be_px < new_sl)
                  new_sl = be_px;
              }
            if(m_use_trailing && cur_r >= m_trail_start_r)
              {
               double trail_px = NormalizeDouble(ask + (init_risk * m_trail_step_r), digits);
               if((sl == 0.0 || trail_px < new_sl) && trail_px > ask + (5.0 * point))
                  new_sl = trail_px;
              }
            if(new_sl < sl - (point * 0.5))
              {
               trade.PositionModify(ticket, new_sl, tp);
              }
           }
        }
     }
  };
