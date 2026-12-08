//+------------------------------------------------------------------+
//|                                              TelemetryLogger.mqh |
//|          Structured JSONL & CSV Telemetry Writer for Operations  |
//+------------------------------------------------------------------+
#property copyright "Market Shift Scalper Engineering"
#property strict

class CTelemetryLogger
  {
private:
   string          m_file_prefix;
   bool            m_enabled;

   string EscapeJson(const string s) const
     {
      string out = s;
      StringReplace(out, "\", "\\");
      StringReplace(out, """, "\"");
      return out;
     }

public:
   void Init(const string file_prefix, const bool enabled)
     {
      m_file_prefix = file_prefix;
      m_enabled = enabled;
      if(!m_enabled)
         return;

      string csv_name = m_file_prefix + ".csv";
      if(!FileIsExist(csv_name))
        {
         int h = FileOpen(csv_name, FILE_WRITE | FILE_CSV | FILE_ANSI | FILE_COMMON, ',');
         if(h != INVALID_HANDLE)
           {
            FileWrite(h, "timestamp_utc", "event", "symbol", "detail", "equity", "balance", "retcode");
            FileClose(h);
           }
        }
     }

   void LogEvent(const string event_name, const string symbol, const string detail, const uint retcode = 0) const
     {
      if(!m_enabled)
         return;

      string ts = TimeToString(TimeCurrent(), TIME_DATE | TIME_SECONDS);
      double eq = AccountInfoDouble(ACCOUNT_EQUITY);
      double bal = AccountInfoDouble(ACCOUNT_BALANCE);

      int h_csv = FileOpen(m_file_prefix + ".csv", FILE_WRITE | FILE_READ | FILE_CSV | FILE_ANSI | FILE_COMMON, ',');
      if(h_csv != INVALID_HANDLE)
        {
         FileSeek(h_csv, 0, SEEK_END);
         FileWrite(h_csv, ts, event_name, symbol, detail, DoubleToString(eq, 2), DoubleToString(bal, 2), IntegerToString(retcode));
         FileClose(h_csv);
        }

      int h_jsonl = FileOpen(m_file_prefix + ".jsonl", FILE_WRITE | FILE_READ | FILE_TXT | FILE_ANSI | FILE_COMMON);
      if(h_jsonl != INVALID_HANDLE)
        {
         FileSeek(h_jsonl, 0, SEEK_END);
         string line = StringFormat(
            "{"ts":"%s","event":"%s","symbol":"%s","detail":"%s","equity":%.2f,"balance":%.2f,"retcode":%u}
",
            EscapeJson(ts), EscapeJson(event_name), EscapeJson(symbol), EscapeJson(detail), eq, bal, retcode
         );
         FileWriteString(h_jsonl, line);
         FileClose(h_jsonl);
        }
     }
  };
