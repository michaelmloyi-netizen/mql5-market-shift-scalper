#!/usr/bin/env python3
"""Composio & MT5 operational orchestrator for Market Shift Scalper."""

from __future__ import annotations

import argparse
import json
import os
import sys
from pathlib import Path
from typing import Any


def read_telemetry_tail(telemetry_path: Path, lines: int = 25) -> list[dict[str, Any]]:
    if not telemetry_path.exists():
        return []
    raw_lines = telemetry_path.read_text(encoding="utf-8", errors="replace").splitlines()
    parsed: list[dict[str, Any]] = []
    for line in raw_lines[-lines:]:
        line = line.strip()
        if not line:
            continue
        try:
            parsed.append(json.loads(line))
        except json.JSONDecodeError:
            parsed.append({"raw": line})
    return parsed


def execute_composio_action(action_slug: str, params: dict[str, Any]) -> dict[str, Any]:
    """Invoke a Composio action via SDK or REST API if COMPOSIO_API_KEY is configured."""
    api_key = os.environ.get("COMPOSIO_API_KEY", "").strip()
    if not api_key:
        return {
            "ok": False,
            "mode": "dry_local",
            "message": "COMPOSIO_API_KEY not set; returning local orchestration payload preview.",
            "action": action_slug,
            "params": params,
        }

    try:
        import requests
    except ImportError:
        return {"ok": False, "error": "requests library not installed"}

    base_url = os.environ.get("COMPOSIO_BASE_URL", "https://backend.composio.dev/api/v2").rstrip("/")
    entity_id = os.environ.get("COMPOSIO_ENTITY_ID", "default")
    resp = requests.post(
        f"{base_url}/actions/{action_slug}/execute",
        headers={"x-api-key": api_key, "Content-Type": "application/json"},
        json={"entityId": entity_id, "input": params},
        timeout=15.0,
    )
    return {
        "ok": resp.ok,
        "status_code": resp.status_code,
        "response": resp.json() if resp.headers.get("content-type", "").startswith("application/json") else resp.text,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Orchestrate Market Shift Scalper via Composio & inspect telemetry.")
    parser.add_argument(
        "--telemetry-file",
        default=os.environ.get("MT5_COMMON_TELEMETRY_JSONL", "market_shift_scalper_telemetry.jsonl"),
        help="Path to JSONL telemetry log produced by MarketShiftScalper.mq5",
    )
    parser.add_argument("--status", action="store_true", help="Print latest telemetry & circuit-breaker summary")
    parser.add_argument("--tail", type=int, default=15, help="Number of recent telemetry events to inspect")
    parser.add_argument("--composio-action", default="", help="Optional Composio action slug to trigger (e.g., SLACK_SEND_MESSAGE)")
    parser.add_argument("--composio-payload", default="{}", help="JSON string payload for Composio action")
    parser.add_argument("--trigger-kill-switch", action="store_true", help="Emit emergency halt alert/action via Composio")
    args = parser.parse_args()

    events = read_telemetry_tail(Path(args.telemetry_file), lines=args.tail)
    halts = [e for e in events if e.get("event") in {"HALT", "ORDER_FAIL"}]

    summary = {
        "telemetry_file": args.telemetry_file,
        "events_loaded": len(events),
        "recent_errors_or_halts": len(halts),
        "latest_event": events[-1] if events else None,
    }

    if args.status or not args.composio_action and not args.trigger_kill_switch:
        print(json.dumps(summary, indent=2))

    if args.trigger_kill_switch:
        payload = json.loads(args.composio_payload) if args.composio_payload else {}
        payload.setdefault("reason", "manual_or_risk_kill_switch")
        res = execute_composio_action(args.composio_action or "SLACK_SEND_MESSAGE", payload)
        print(json.dumps({"kill_switch_dispatch": res}, indent=2))
        return 0 if res.get("ok") or not os.environ.get("COMPOSIO_API_KEY") else 1

    if args.composio_action:
        payload = json.loads(args.composio_payload) if args.composio_payload else {}
        res = execute_composio_action(args.composio_action, payload)
        print(json.dumps({"composio_dispatch": res}, indent=2))
        return 0 if res.get("ok") or not os.environ.get("COMPOSIO_API_KEY") else 1

    return 0


if __name__ == "__main__":
    sys.exit(main())
