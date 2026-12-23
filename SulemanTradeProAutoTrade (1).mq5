//+------------------------------------------------------------------+
//| SulemanTradeProAutoTrade.mq5                                     |
//| Suleman Trade Pro — MT5 Auto Trade Expert Advisor                |
//|                                                                  |
//| Signal aane par ye EA aap ke APNE MT5 account mein khud trade    |
//| lagata hai: Entry market price par, SL signal wala, TP sirf TP1. |
//| Ek waqt mein sirf 1 trade; doosri sirf score 9.5/10 par.         |
//| TP aap MT5 mein khud TP3/TP4 tak modify kar sakte hain — EA TP   |
//| ko kabhi nahi chhedta. SL modify / break-even aur trade close    |
//| app ke signal se khud follow hota hai.                           |
//|                                                                  |
//| MT5 password is EA mein kahin nahi manga jata. Sirf license      |
//| code dalna hai jo website ke MT5 panel se milta hai.             |
//|                                                                  |
//| SETUP:                                                           |
//| 1) Ye file MQL5/Experts folder mein rakhein, MT5 restart karein. |
//| 2) Tools > Options > Expert Advisors > "Allow WebRequest for     |
//|    listed URL" ON karein aur ye URL add karein:                  |
//|    https://firestore.googleapis.com                              |
//| 3) Algo Trading button ON karein.                                |
//| 4) Gold chart par EA lagayein, License Code + Lot + symbol naam  |
//|    likhein. PEHLE DEMO account par test karein.                  |
//| 5) EA har 30 second mein website ko heartbeat bhejta hai —       |
//|    MT5 panel mein account/server/balance Connected nazar aayega. |
//| 6) MT5 computer/VPS par khula rehna chahiye. Phone/website band  |
//|    ho sakta hai — admin offline ho to server signal feed se      |
//|    trade khud lag jayegi, sirf MT5 khula hona zaroori hai.       |
//+------------------------------------------------------------------+
#property copyright "Suleman Trade Pro"
#property version   "1.07"
#property strict

input string LicenseCode      = "";        // License Code (website ke MT5 panel se)
input double LotSize          = 0.01;      // Lot Size (apne risk ke mutabiq)
input long   MagicNumber      = 786001;    // Magic Number
input string GoldSymbol       = "XAUUSD";  // Gold symbol (broker par GOLD / XAUUSDm bhi ho sakta hai)
input string SilverSymbol     = "XAGUSD";  // Silver symbol
input string BtcSymbol        = "BTCUSD";  // BTC symbol
input string EthSymbol        = "ETHUSD";  // ETH symbol
input string EurSymbol        = "EURUSD";  // EURUSD symbol
input int    PollSeconds      = 5;         // Kitne second baad signal check kare
input int    MaxSignalAgeMin  = 30;        // Is se purana signal par entry nahi
input double MaxDeviationPct  = 0.15;      // Entry se itni % door price ho to entry nahi
input int    SlippagePoints   = 50;        // Slippage (points)

string BASE_URL = "https://firestore.googleapis.com/v1/projects/"
                  "suleman-trader-pro-d4134/databases/(default)/documents/";
bool   g_licenseValid = false;
long   g_licenseExpiryMs = 0;
datetime g_lastLicenseLog = 0;
long   g_connectedSinceMs = 0;
long   g_connectedAccount = 0;
datetime g_lastHeartbeat = 0;
datetime g_lastHeartbeatLog = 0;
string g_resolvedPair[5];
string g_resolvedSymbol[5];
string g_logKeys[64];
datetime g_logTimes[64];
int g_logCount = 0;

//+------------------------------------------------------------------+
int OnInit()
  {
   if(StringLen(LicenseCode) < 8)
     {
      Print("STP EA: License Code nahi likha — EA settings mein website wala code likhein.");
      return(INIT_PARAMETERS_INCORRECT);
     }
   if(LotSize <= 0)
     {
      Print("STP EA: Lot Size ghalat hai.");
      return(INIT_PARAMETERS_INCORRECT);
     }
   EventSetTimer(MathMax(2, PollSeconds));
   g_connectedSinceMs = (long)TimeGMT() * 1000;
   g_connectedAccount = AccountInfoInteger(ACCOUNT_LOGIN);
   Print("STP EA v1.07: Auto Trade shuru. Chart symbol: ", _Symbol,
         " | Gold ke liye mila symbol: ", ResolveSymbol("XAUUSD"),
         " | Algo Trading: ", (TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) ? "ON" : "OFF — upar wala Algo Trading button ON karein"));
   Print("STP EA: Pehle DEMO par test karein. MT5 khula rakhein.");
   CheckLicense();
   SendHeartbeat(true);
   return(INIT_SUCCEEDED);
  }

void OnDeinit(const int reason) { EventKillTimer(); }

void OnTimer()
  {
   CheckLicense();
   SendHeartbeat(false);
   string feed = HttpGet(BASE_URL + "mt5Feed/current");
   if(feed == "") return;               // net masla — agle cycle mein phir
   string data = JsonStringValue(feed, "data");
   if(data == "") return;
   string lines[];
   int n = StringSplit(data, '\n', lines);
   for(int i = 0; i < n; i++)
      if(StringLen(lines[i]) > 10) ProcessSignal(lines[i]);
  }

//+------------------------------------------------------------------+
//| Connected status heartbeat: har 30 second mein website ko        |
//| account/server/balance/connected time bhejo taake member ko      |
//| MT5 panel mein apna account Connected nazar aaye. Password kabhi |
//| nahi bheja jata.                                                 |
//+------------------------------------------------------------------+
string JsonEscape(string v)
  {
   StringReplace(v, "\\", "\\\\");
   StringReplace(v, "\"", "\\\"");
   return v;
  }

void SendHeartbeat(bool force)
  {
   if(!force && TimeCurrent() - g_lastHeartbeat < 30) return;
   g_lastHeartbeat = TimeCurrent();
   long login = AccountInfoInteger(ACCOUNT_LOGIN);
   if(login != g_connectedAccount)
     {
      g_connectedAccount = login;
      g_connectedSinceMs = (long)TimeGMT() * 1000;
     }
   long nowMs = (long)TimeGMT() * 1000;
   bool algo = (bool)MQLInfoInteger(MQL_TRADE_ALLOWED) &&
               (bool)TerminalInfoInteger(TERMINAL_TRADE_ALLOWED);
   bool tradeAllowed = (bool)AccountInfoInteger(ACCOUNT_TRADE_ALLOWED);
   string fields =
      "\"account\":{\"stringValue\":\"" + IntegerToString(login) + "\"},"
      "\"server\":{\"stringValue\":\"" + JsonEscape(AccountInfoString(ACCOUNT_SERVER)) + "\"},"
      "\"balance\":{\"doubleValue\":" + DoubleToString(AccountInfoDouble(ACCOUNT_BALANCE), 2) + "},"
      "\"equity\":{\"doubleValue\":" + DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY), 2) + "},"
      "\"currency\":{\"stringValue\":\"" + JsonEscape(AccountInfoString(ACCOUNT_CURRENCY)) + "\"},"
      "\"connectedSinceMs\":{\"integerValue\":\"" + IntegerToString(g_connectedSinceMs) + "\"},"
      "\"heartbeatAtMs\":{\"integerValue\":\"" + IntegerToString(nowMs) + "\"},"
      "\"algoTrading\":{\"booleanValue\":" + (algo ? "true" : "false") + "},"
      "\"tradeAllowed\":{\"booleanValue\":" + (tradeAllowed ? "true" : "false") + "},"
      "\"licenseValid\":{\"booleanValue\":" + (g_licenseValid ? "true" : "false") + "},"
      "\"openPositions\":{\"integerValue\":\"" + IntegerToString(CountEaPositions()) + "\"},"
      "\"eaVersion\":{\"stringValue\":\"1.07\"}";
   string mask = "updateMask.fieldPaths=account&updateMask.fieldPaths=server"
      "&updateMask.fieldPaths=balance&updateMask.fieldPaths=equity"
      "&updateMask.fieldPaths=currency&updateMask.fieldPaths=connectedSinceMs"
      "&updateMask.fieldPaths=heartbeatAtMs&updateMask.fieldPaths=algoTrading"
      "&updateMask.fieldPaths=tradeAllowed&updateMask.fieldPaths=licenseValid"
      "&updateMask.fieldPaths=openPositions&updateMask.fieldPaths=eaVersion";
   string url = BASE_URL + "mt5Status/" + LicenseCode + "?" + mask;
   string body = "{\"fields\":{" + fields + "}}";
   char post[], result[];
   string headers = "Content-Type: application/json\r\n";
   StringToCharArray(body, post, 0, WHOLE_ARRAY, CP_UTF8);
   ArrayResize(post, ArraySize(post) - 1);   // aakhri null hatao
   string respHeaders;
   ResetLastError();
   int code = WebRequest("PATCH", url, headers, 5000, post, result, respHeaders);
   if(code != 200 && TimeCurrent() - g_lastHeartbeatLog > 3600)
     {
      g_lastHeartbeatLog = TimeCurrent();
      Print("STP EA: Connected status website par nahi gaya (code ", code,
            ") — admin ko nayi Firestore Rules Publish karni hongi. ",
            "Trade wala kaam is se nahi rukta.");
     }
  }

//+------------------------------------------------------------------+
//| License: paid membership expiry check                            |
//+------------------------------------------------------------------+
void CheckLicense()
  {
   string body = HttpGet(BASE_URL + "mt5Licenses/" + LicenseCode);
   if(body == "") return;               // net masla — purani halat rakho
   long expiry = JsonIntegerValue(body, "expiryMs");
   bool active = (StringFind(body, "\"active\"") >= 0 &&
                  StringFind(body, "true", StringFind(body, "\"active\"")) >= 0 &&
                  StringFind(body, "true", StringFind(body, "\"active\"")) <
                  StringFind(body, "\"active\"") + 60);
   long nowMs = (long)TimeGMT() * 1000;
   g_licenseExpiryMs = expiry;
   bool valid = (expiry > nowMs && active);
   if(valid != g_licenseValid || TimeCurrent() - g_lastLicenseLog > 3600)
     {
      g_lastLicenseLog = TimeCurrent();
      if(valid)
         Print("STP EA: License theek hai, expiry ",
               TimeToString((datetime)(expiry / 1000), TIME_DATE), " tak.");
      else
         Print("STP EA: License expire/ghalat hai — nayi trade nahi lagegi. ",
               "Website par membership renew karke MT5 panel mein Code Refresh dabayein.");
     }
   g_licenseValid = valid;
  }

//+------------------------------------------------------------------+
//| Ek signal line: id|pair|dir|entry|sl|tp1|tp2|tp3|tp4|score|      |
//|                 status|createdAtMs|updatedAtMs                   |
//+------------------------------------------------------------------+
void ProcessSignal(string line)
  {
   string f[];
   if(StringSplit(line, '|', f) < 13) return;
   string tradeId = f[0], pair = f[1], dir = f[2], status = f[10];
   double entry = StringToDouble(f[3]);
   double sl    = StringToDouble(f[4]);
   double tp1   = StringToDouble(f[5]);
   double score = (f[9] == "" ? 0 : StringToDouble(f[9]));
   long createdMs = (long)StringToInteger(f[11]);
   string symbol = ResolveSymbol(pair);
   if(symbol == "")
     { LogOnce(tradeId, "symbol", "STP EA: " + pair + " ka broker symbol nahi mila — Market Watch mein " + pair + " wala symbol (masalan " + pair + "247m) Show All karke dekhein, ya EA settings mein sahi naam likhein. Trade nahi lagi."); return; }
   if(entry <= 0 || sl <= 0)
     { LogOnce(tradeId, "levels", "STP EA: " + pair + " signal ke entry/SL ghalat hain — trade nahi lagi."); return; }

   ulong ticket = FindPosition(tradeId);

   // App trade band ho gayi to MT5 trade bhi band karo
   if(status == "WIN" || status == "LOSS" || status == "CANCELLED")
     {
      if(ticket > 0) ClosePosition(ticket, tradeId);
      return;
     }
   if(status != "OPEN") return;         // PENDING limit par entry nahi

   // Trade pehle se lagi hai: sirf SL follow karo, TP kabhi na chhedo
   if(ticket > 0)
     {
      FollowSl(ticket, tradeId, sl);
      return;
     }

   // Nayi entry ke checks — har rok ki wajah Experts journal mein likhi jati hai
   if(!g_licenseValid)
     { LogOnce(tradeId, "license", "STP EA: License valid nahi — " + pair + " trade nahi lagi. Website MT5 panel mein Code Refresh karke naya code EA settings mein dalen."); return; }
   if(GlobalVariableCheck(DoneName(tradeId))) return;   // pehle lag chuki
   long ageMin = ((long)TimeGMT() * 1000 - createdMs) / 60000;
   if(createdMs > 0 && ageMin > MaxSignalAgeMin)
     { LogOnce(tradeId, "age", "STP EA: " + pair + " signal " + IntegerToString(ageMin) + " minute purana hai (limit " + IntegerToString(MaxSignalAgeMin) + ") — late entry nahi lagi. Agla fresh signal khud lagega."); return; }
   int openCount = CountEaPositions();
   if(openCount >= 2)
     { LogOnce(tradeId, "count", "STP EA: Pehle se 2 trades khuli hain — " + pair + " nayi trade nahi lagi."); return; }
   if(openCount == 1 && score < 9.5)
     { LogOnce(tradeId, "second", "STP EA: Ek trade pehle se khuli hai, doosri sirf score 9.5 par lagti hai (is signal ka score " + DoubleToString(score,1) + ") — " + pair + " trade nahi lagi."); return; }
   if(!SymbolSelect(symbol, true))
     { LogOnce(tradeId, "select", "STP EA: Symbol " + symbol + " Market Watch mein nahi khula — trade nahi lagi."); return; }
   bool buy = (dir == "BUY");
   double price = buy ? SymbolInfoDouble(symbol, SYMBOL_ASK)
                      : SymbolInfoDouble(symbol, SYMBOL_BID);
   if(price <= 0)
     { LogOnce(tradeId, "price0", "STP EA: " + symbol + " ki live price nahi aa rahi (market band ya symbol band) — trade nahi lagi."); return; }
   if(MathAbs(price - entry) > entry * MaxDeviationPct / 100.0)
     {
      LogOnce(tradeId, "deviation", "STP EA: " + pair + " (" + symbol + ") price entry se door hai (" + DoubleToString(price,2) + " vs entry " + DoubleToString(entry,2) + ") — entry roki gayi, price qareeb aayi to khud lagegi.");
      return;
     }
   // SL/TP sahi side par aur price se door hon
   if(buy  && (sl >= price || (tp1 > 0 && tp1 <= price)))
     { LogOnce(tradeId, "side", "STP EA: " + pair + " BUY mein SL/TP price ki ghalat side par hai (price " + DoubleToString(price,2) + ", SL " + DoubleToString(sl,2) + ") — trade nahi lagi."); return; }
   if(!buy && (sl <= price || (tp1 > 0 && tp1 >= price)))
     { LogOnce(tradeId, "side", "STP EA: " + pair + " SELL mein SL/TP price ki ghalat side par hai (price " + DoubleToString(price,2) + ", SL " + DoubleToString(sl,2) + ") — trade nahi lagi."); return; }

   OpenPosition(symbol, buy, sl, tp1, tradeId, pair, score);
  }

//+------------------------------------------------------------------+
void OpenPosition(string symbol, bool buy, double sl, double tp1,
                  string tradeId, string pair, double score)
  {
   int digits = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
   double point = SymbolInfoDouble(symbol, SYMBOL_POINT);
   long stopsLevel = SymbolInfoInteger(symbol, SYMBOL_TRADE_STOPS_LEVEL);
   double price = buy ? SymbolInfoDouble(symbol, SYMBOL_ASK)
                      : SymbolInfoDouble(symbol, SYMBOL_BID);
   sl  = NormalizeDouble(sl, digits);
   tp1 = (tp1 > 0 ? NormalizeDouble(tp1, digits) : 0);
   // Broker ki minimum SL/TP doori se kam ho to trade mat lagao
   if(stopsLevel > 0)
     {
      if(MathAbs(price - sl) < stopsLevel * point) 
        { Print("STP EA: SL broker ki minimum doori se qareeb hai — trade roki."); return; }
      if(tp1 > 0 && MathAbs(price - tp1) < stopsLevel * point) tp1 = 0;
     }
   double lot = NormalizeLot(symbol, LotSize);
   if(lot <= 0) return;

   MqlTradeRequest req; MqlTradeResult res;
   ZeroMemory(req); ZeroMemory(res);
   req.action       = TRADE_ACTION_DEAL;
   req.symbol       = symbol;
   req.volume       = lot;
   req.type         = buy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   req.price        = price;
   req.sl           = sl;
   req.tp           = tp1;              // sirf TP1 — member khud modify kare
   req.deviation    = SlippagePoints;
   req.magic        = MagicNumber;
   req.comment      = CommentName(tradeId);   // MT5 comment 31 harf se lamba nahi hota
   req.type_filling = FillingMode(symbol);
   if(OrderSend(req, res) &&
      (res.retcode == TRADE_RETCODE_DONE || res.retcode == TRADE_RETCODE_PLACED))
     {
      GlobalVariableSet(DoneName(tradeId), 1);
      GlobalVariableSet(SlName(tradeId), sl);
      Print("STP EA: Trade lag gayi ", pair, " ", buy ? "BUY" : "SELL",
            " lot ", lot, " SL ", sl, " TP1 ", tp1,
            " score ", score, "/10");
     }
   else
      Print("STP EA: Trade nahi lagi ", pair, " — broker jawab code ",
            res.retcode, " ", res.comment);
  }

//+------------------------------------------------------------------+
//| SL follow: sirf jab app mein SL badla ho. TP waisa hi rakho jaisa |
//| member ne MT5 mein rakha hai (TP3/TP4 modify mehfooz rahe).       |
//+------------------------------------------------------------------+
void FollowSl(ulong ticket, string tradeId, double feedSl)
  {
   if(!PositionSelectByTicket(ticket)) return;
   string symbol = PositionGetString(POSITION_SYMBOL);
   int digits = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
   feedSl = NormalizeDouble(feedSl, digits);
   double lastApplied = GlobalVariableCheck(SlName(tradeId))
                        ? GlobalVariableGet(SlName(tradeId)) : 0;
   if(MathAbs(feedSl - lastApplied) < MathPow(10, -digits)) return;
   double curSl = PositionGetDouble(POSITION_SL);
   double curTp = PositionGetDouble(POSITION_TP);   // member ka TP — na chhedo
   if(MathAbs(feedSl - curSl) < MathPow(10, -digits))
     { GlobalVariableSet(SlName(tradeId), feedSl); return; }
   MqlTradeRequest req; MqlTradeResult res;
   ZeroMemory(req); ZeroMemory(res);
   req.action   = TRADE_ACTION_SLTP;
   req.position = ticket;
   req.symbol   = symbol;
   req.sl       = feedSl;
   req.tp       = curTp;
   req.magic    = MagicNumber;
   if(OrderSend(req, res) && res.retcode == TRADE_RETCODE_DONE)
     {
      GlobalVariableSet(SlName(tradeId), feedSl);
      Print("STP EA: SL modify ho gaya ", symbol, " naya SL ", feedSl,
            " (TP waisa hi: ", curTp, ")");
     }
   else
      Print("STP EA: SL modify nahi hua ", symbol, " code ", res.retcode);
  }

void ClosePosition(ulong ticket, string tradeId)
  {
   if(!PositionSelectByTicket(ticket)) return;
   string symbol = PositionGetString(POSITION_SYMBOL);
   long type = PositionGetInteger(POSITION_TYPE);
   MqlTradeRequest req; MqlTradeResult res;
   ZeroMemory(req); ZeroMemory(res);
   req.action       = TRADE_ACTION_DEAL;
   req.position     = ticket;
   req.symbol       = symbol;
   req.volume       = PositionGetDouble(POSITION_VOLUME);
   req.type         = (type == POSITION_TYPE_BUY) ? ORDER_TYPE_SELL
                                                  : ORDER_TYPE_BUY;
   req.price        = (req.type == ORDER_TYPE_SELL)
                      ? SymbolInfoDouble(symbol, SYMBOL_BID)
                      : SymbolInfoDouble(symbol, SYMBOL_ASK);
   req.deviation    = SlippagePoints;
   req.magic        = MagicNumber;
   req.comment      = "STP close";
   req.type_filling = FillingMode(symbol);
   if(OrderSend(req, res) && res.retcode == TRADE_RETCODE_DONE)
      Print("STP EA: App trade band — MT5 trade bhi band kar di ", symbol);
   else
      Print("STP EA: Trade band nahi hui ", symbol, " code ", res.retcode);
  }

//+------------------------------------------------------------------+
//| Helpers                                                          |
//+------------------------------------------------------------------+
string ConfiguredSymbol(string pair)
  {
   if(pair == "XAUUSD") return GoldSymbol;
   if(pair == "XAGUSD") return SilverSymbol;
   if(pair == "BTCUSD") return BtcSymbol;
   if(pair == "ETHUSD") return EthSymbol;
   if(pair == "EURUSD") return EurSymbol;
   return "";
  }

string Upper(string v)
  {
   StringToUpper(v);
   return v;
  }

bool SymbolUsable(string symbol)
  {
   if(symbol == "" || !SymbolSelect(symbol, true)) return false;
   long mode = SymbolInfoInteger(symbol, SYMBOL_TRADE_MODE);
   if(mode == SYMBOL_TRADE_MODE_DISABLED) return false;
   return true;
  }

// Broker symbol auto-detect: XAUUSD247m / XAUUSDm / GOLD jaisay naam khud
// dhoondta hai. Pehle EA settings wala naam, phir chart wala symbol, phir
// saare broker symbols mein pair se shuru honay wala sab se chhota naam.
string ResolveSymbol(string pair)
  {
   for(int i = 0; i < 5; i++)
      if(g_resolvedPair[i] == pair && g_resolvedSymbol[i] != "")
         return g_resolvedSymbol[i];
   string found = "";
   string configured = ConfiguredSymbol(pair);
   if(SymbolUsable(configured) &&
      SymbolInfoDouble(configured, SYMBOL_BID) > 0)
      found = configured;
   if(found == "" && StringFind(Upper(_Symbol), pair) == 0 && SymbolUsable(_Symbol))
      found = _Symbol;
   if(found == "")
     {
      int total = SymbolsTotal(false);
      for(int i = 0; i < total; i++)
        {
         string name = SymbolName(i, false);
         string up = Upper(name);
         bool match = (StringFind(up, pair) == 0) ||
                      (pair == "XAUUSD" && StringFind(up, "GOLD") == 0);
         if(!match || !SymbolUsable(name)) continue;
         if(found == "" || StringLen(name) < StringLen(found))
            found = name;
        }
     }
   if(found == "" && SymbolUsable(configured))
      found = configured;   // price abhi na aaye to bhi settings wala naam
   if(found != "")
     {
      for(int i = 0; i < 5; i++)
         if(g_resolvedPair[i] == "" || g_resolvedPair[i] == pair)
           { g_resolvedPair[i] = pair; g_resolvedSymbol[i] = found; break; }
      Print("STP EA: ", pair, " ke liye broker symbol mila: ", found);
     }
   return found;
  }

// Har trade+reason ki wajah 10 minute mein ek dafa Experts journal mein.
void LogOnce(string tradeId, string reason, string message)
  {
   string key = tradeId + "|" + reason;
   for(int i = 0; i < g_logCount; i++)
      if(g_logKeys[i] == key)
        {
         if(TimeCurrent() - g_logTimes[i] < 600) return;
         g_logTimes[i] = TimeCurrent();
         Print(message);
         return;
        }
   if(g_logCount < 64)
     {
      g_logKeys[g_logCount] = key;
      g_logTimes[g_logCount] = TimeCurrent();
      g_logCount++;
     }
   Print(message);
  }

// MT5 comment ki hadd 31 harf hai — lambi trade id ka chhota hash.
string CommentName(string tradeId)
  {
   uint h = 2166136261;
   for(int i = 0; i < StringLen(tradeId); i++)
     {
      h ^= (uint)StringGetCharacter(tradeId, i);
      h *= 16777619;
     }
   return "STP:" + IntegerToString((long)h);
  }

string DoneName(string tradeId)
  { return "STP_done_" + IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN)) + "_" + tradeId; }
string SlName(string tradeId)
  { return "STP_sl_" + IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN)) + "_" + tradeId; }

ulong FindPosition(string tradeId)
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;
      string cmt = PositionGetString(POSITION_COMMENT);
      if(cmt == CommentName(tradeId) || cmt == "STP:" + tradeId ||
         StringFind("STP:" + tradeId, cmt) == 0 && StringLen(cmt) >= 20)
         return ticket;
     }
   return 0;
  }

int CountEaPositions()
  {
   int count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;
      if(StringFind(PositionGetString(POSITION_COMMENT), "STP:") == 0)
         count++;
     }
   return count;
  }

double NormalizeLot(string symbol, double lot)
  {
   double minLot = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN);
   double maxLot = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MAX);
   double step   = SymbolInfoDouble(symbol, SYMBOL_VOLUME_STEP);
   if(step > 0) lot = MathFloor(lot / step) * step;
   lot = MathMax(minLot, MathMin(maxLot, lot));
   return NormalizeDouble(lot, 2);
  }

ENUM_ORDER_TYPE_FILLING FillingMode(string symbol)
  {
   long filling = SymbolInfoInteger(symbol, SYMBOL_FILLING_MODE);
   if((filling & SYMBOL_FILLING_IOC) != 0) return ORDER_FILLING_IOC;
   if((filling & SYMBOL_FILLING_FOK) != 0) return ORDER_FILLING_FOK;
   return ORDER_FILLING_RETURN;
  }

string HttpGet(string url)
  {
   char post[]; char result[]; string headers;
   ResetLastError();
   int code = WebRequest("GET", url, "", 5000, post, result, headers);
   if(code == -1)
     {
      Print("STP EA: WebRequest band hai (error ", GetLastError(),
            ") — Tools > Options > Expert Advisors mein ",
            "https://firestore.googleapis.com add karein.");
      return "";
     }
   if(code != 200) return "";
   return CharArrayToString(result, 0, WHOLE_ARRAY, CP_UTF8);
  }

// Firestore REST JSON: "field":{"stringValue":"..."}
string JsonStringValue(string json, string field)
  {
   string key = "\"" + field + "\"";
   int p = StringFind(json, key);
   if(p < 0) return "";
   p = StringFind(json, "\"stringValue\"", p);
   if(p < 0) return "";
   p = StringFind(json, ":", p);
   if(p < 0) return "";
   p = StringFind(json, "\"", p);
   if(p < 0) return "";
   string out = "";
   for(int i = p + 1; i < StringLen(json); i++)
     {
      ushort c = StringGetCharacter(json, i);
      if(c == '\\' && i + 1 < StringLen(json))
        {
         ushort n = StringGetCharacter(json, i + 1);
         if(n == 'n') { out += "\n"; i++; continue; }
         if(n == 'r') { i++; continue; }
         if(n == 't') { out += "\t"; i++; continue; }
         out += ShortToString(n); i++; continue;
        }
      if(c == '"') break;
      out += ShortToString(c);
     }
   return out;
  }

// Firestore REST JSON: "field":{"integerValue":"123"}
long JsonIntegerValue(string json, string field)
  {
   string key = "\"" + field + "\"";
   int p = StringFind(json, key);
   if(p < 0) return 0;
   p = StringFind(json, "\"integerValue\"", p);
   if(p < 0) return 0;
   p = StringFind(json, ":", p);
   if(p < 0) return 0;
   string num = "";
   for(int i = p + 1; i < StringLen(json); i++)
     {
      ushort c = StringGetCharacter(json, i);
      if(c >= '0' && c <= '9') num += ShortToString(c);
      else if(num != "") break;
     }
   return (long)StringToInteger(num);
  }
//+------------------------------------------------------------------+
