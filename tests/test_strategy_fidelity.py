from pathlib import Path
from python.fidelity_validator import Bar, detect_body_close_bos, evaluate_5m_market_shift_signal, load_bars_csv
from python.backtest_analyzer import TradeRecord, compute_metrics, walk_forward_splits


def test_wick_only_break_does_not_count_as_body_close_bos():
    bars = [
        Bar(f"t{i}", 2650.0, 2655.0, 2645.0, 2650.0, hour_utc=9)
        for i in range(9)
    ]
    # Wick pierces 2655.0, but body close stays at 2653.0
    bars.append(Bar("t9", 2650.0, 2658.0, 2649.0, 2653.0, hour_utc=9))
    assert detect_body_close_bos(bars, lookback=8) == "NONE"


def test_body_close_bos_confirmed_on_close_above_high():
    bars = [
        Bar(f"t{i}", 2650.0, 2655.0, 2645.0, 2650.0, hour_utc=9)
        for i in range(9)
    ]
    bars.append(Bar("t9", 2651.0, 2657.5, 2650.5, 2656.2, hour_utc=9))
    assert detect_body_close_bos(bars, lookback=8) == "BULLISH"


def test_london_session_filter_blocks_outside_window():
    bars = load_bars_csv(Path("tests/sample_5m_bars.csv"))
    bars[-1].hour_utc = 21  # Outside 07:00-16:00 UTC London session
    sig = evaluate_5m_market_shift_signal(
        bars_5m=bars,
        htf_bias="BULLISH",
        zone_low=2642.0,
        zone_high=2650.0,
        equilibrium=2660.0,
        min_rr=2.0,
        london_only=True,
    )
    assert sig["valid"] is False
    assert sig["reason"] == "outside_london_session"


def test_bullish_setup_enforces_minimum_2r():
    bars = load_bars_csv(Path("tests/sample_5m_bars.csv"))
    sig = evaluate_5m_market_shift_signal(
        bars_5m=bars,
        htf_bias="BULLISH",
        zone_low=2642.0,
        zone_high=2650.0,
        equilibrium=2660.0,
        min_rr=2.0,
        london_only=True,
    )
    assert sig["valid"] is True
    assert sig["side"] == "BUY"
    assert sig["rr"] >= 2.0


def test_backtest_metrics_and_walk_forward():
    sample = [
        TradeRecord(pnl=20.0, rr=2.0),
        TradeRecord(pnl=-10.0, rr=2.0),
        TradeRecord(pnl=25.0, rr=2.5),
        TradeRecord(pnl=-10.0, rr=2.0),
        TradeRecord(pnl=30.0, rr=3.0),
        TradeRecord(pnl=-10.0, rr=2.0),
    ]
    m = compute_metrics(sample, initial_balance=1000.0)
    assert m["trades"] == 6.0
    assert m["profit_factor"] > 1.0
    wf = walk_forward_splits(sample, windows=3)
    assert len(wf) == 3
