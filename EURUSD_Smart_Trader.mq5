
#property strict
#property version "1.00"
#property description "EURUSD Demo Smart Trader"

#include <Trade/Trade.mqh>

CTrade trade;

// Settings
input double RiskPercent = 0.5;
input double DailyLossLimit = 2.0;
input int FastEMA = 50;
input int SlowEMA = 200;
input int ATRPeriod = 14;
input double ATRMultiplier = 2.0;
input double RewardRatio = 2.0;
input ulong MagicNumber = 20261218;

int fastHandle;
int slowHandle;
int atrHandle;

datetime lastBar = 0;

// Volume precision
int VolumeDigits()
{
   double step = SymbolInfoDouble(_Symbol,
                                  SYMBOL_VOLUME_STEP);
   int digits = 0;

   while(step < 1.0 && digits < 8)
   {
      step *= 10.0;
      digits++;
   }

   return digits;
}

// Daily equity baseline
double DailyStartEquity()
{
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);

   string key = StringFormat(
      "EURUSD_%I64d_%04d%02d%02d",
      AccountInfoInteger(ACCOUNT_LOGIN),
      dt.year, dt.mon, dt.day
   );

   if(!GlobalVariableCheck(key))
      GlobalVariableSet(key, AccountInfoDouble(ACCOUNT_EQUITY));

   return GlobalVariableGet(key);
}

// Calculate volume from risk
double CalculateVolume(ENUM_ORDER_TYPE type,
                       double entry,
                       double stopLoss)
{
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   double riskMoney = equity * RiskPercent / 100.0;

   double profit = 0;

   if(!OrderCalcProfit(type, _Symbol, 1.0,
                       entry, stopLoss, profit))
      return 0;

   double lossPerLot = MathAbs(profit);

   if(lossPerLot <= 0)
      return 0;

   double volume = riskMoney / lossPerLot;

   double step = SymbolInfoDouble(_Symbol,
                                  SYMBOL_VOLUME_STEP);
   double minVol = SymbolInfoDouble(_Symbol,
                                    SYMBOL_VOLUME_MIN);
   double maxVol = SymbolInfoDouble(_Symbol,
                                    SYMBOL_VOLUME_MAX);

   volume = MathFloor(volume / step) * step;

   if(volume < minVol)
      return 0;

   volume = MathMin(volume, maxVol);

   return NormalizeDouble(volume, VolumeDigits());
}

// Initialization
int OnInit()
{
   if(AccountInfoInteger(ACCOUNT_TRADE_MODE)
      != ACCOUNT_TRADE_MODE_DEMO)
   {
      Print("DEMO ACCOUNT REQUIRED");
      return INIT_FAILED;
   }

   if(_Period != PERIOD_H1)
   {
      Print("Please use H1 timeframe");
      return INIT_FAILED;
   }

   fastHandle = iMA(_Symbol, PERIOD_H1,
                    FastEMA, 0, MODE_EMA, PRICE_CLOSE);

   slowHandle = iMA(_Symbol, PERIOD_H1,
                    SlowEMA, 0, MODE_EMA, PRICE_CLOSE);

   atrHandle = iATR(_Symbol, PERIOD_H1, ATRPeriod);

   if(fastHandle == INVALID_HANDLE ||
      slowHandle == INVALID_HANDLE ||
      atrHandle == INVALID_HANDLE)
   {
      Print("Indicator initialization failed");
      return INIT_FAILED;
   }

   trade.SetExpertMagicNumber(MagicNumber);
   trade.SetDeviationInPoints(10);

   Print("EURUSD Smart Trader initialized");

   return INIT_SUCCEEDED;
}

// Main trading logic
void OnTick()
{
   if(AccountInfoInteger(ACCOUNT_TRADE_MODE)
      != ACCOUNT_TRADE_MODE_DEMO)
      return;

   // Daily loss protection
   double startEquity = DailyStartEquity();
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);

   if(startEquity <= 0)
      return;

   double dailyLoss =
      (startEquity - equity) / startEquity * 100.0;

   if(dailyLoss >= DailyLossLimit)
   {
      Print("Daily loss limit reached");
      return;
   }

   // Run once per new H1 candle
   datetime currentBar = iTime(_Symbol, PERIOD_H1, 0);

   if(currentBar == 0 || currentBar == lastBar)
      return;

   lastBar = currentBar;

   if(PositionSelect(_Symbol))
      return;

   double fast[2], slow[2], atr[1];

   if(CopyBuffer(fastHandle, 0, 1, 2, fast) != 2)
      return;

   if(CopyBuffer(slowHandle, 0, 1, 2, slow) != 2)
      return;

   if(CopyBuffer(atrHandle, 0, 1, 1, atr) != 1)
      return;

   if(atr[0] <= 0)
      return;

   bool buySignal =
      fast[0] <= slow[0] &&
      fast[1] > slow[1];

   bool sellSignal =
      fast[0] >= slow[0] &&
      fast[1] < slow[1];

   if(!buySignal && !sellSignal)
      return;

   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);

   double distance = atr[0] * ATRMultiplier;

   double minDistance =
      SymbolInfoInteger(_Symbol,
                        SYMBOL_TRADE_STOPS_LEVEL)
      * _Point;

   distance = MathMax(distance, minDistance + _Point);

   int digits = (int)SymbolInfoInteger(
      _Symbol, SYMBOL_DIGITS);

   double entry, sl, tp, volume;

   if(buySignal)
   {
      entry = ask;
      sl = NormalizeDouble(entry - distance, digits);
      tp = NormalizeDouble(
         entry + distance * RewardRatio, digits);

      volume = CalculateVolume(ORDER_TYPE_BUY,
                               entry, sl);

      if(volume > 0)
         trade.Buy(volume, _Symbol, 0, sl, tp,
                   "EMA Buy");
   }

   if(sellSignal)
   {
      entry = bid;
      sl = NormalizeDouble(entry + distance, digits);
      tp = NormalizeDouble(
         entry - distance * RewardRatio, digits);

      volume = CalculateVolume(ORDER_TYPE_SELL,
                               entry, sl);

      if(volume > 0)
         trade.Sell(volume, _Symbol, 0, sl, tp,
                    "EMA Sell");
   }

}

// Cleanup
void OnDeinit(const int reason)
{
   IndicatorRelease(fastHandle);
   IndicatorRelease(slowHandle);
   IndicatorRelease(atrHandle);

   Print("Smart Trader stopped");
}
