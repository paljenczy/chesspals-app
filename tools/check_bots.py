#!/usr/bin/env python3
"""Check availability of Lichess bot accounts used in ChessPals.

Usage:
    python tools/check_bots.py              # human-readable output
    python tools/check_bots.py --json       # JSON output (for CI)
    python tools/check_bots.py --ci         # exit 1 if bots unhealthy, 2 if rate-limited, 3 on API error
"""

import json
import os
import sys
import time
import urllib.error
import urllib.request
from datetime import datetime, timezone

BOTS = [
    {"name": "Bella the Bee", "username": "StupidfishBOTBYDSCS", "fallback": "SF 1"},
    {"name": "Flutter the Butterfly", "username": "dala-700", "fallback": "SF 1"},
    {"name": "Rosie the Rabbit", "username": "uSunfish-l0", "fallback": "SF 1"},
    {"name": "Zip the Hummingbird", "username": "SquareFish-900", "fallback": "SF 1"},
    {"name": "Kira the Kangaroo", "username": "dala-900", "fallback": "SF 2"},
    {"name": "Dino the Deer", "username": "dala-1100", "fallback": "SF 2"},
    {"name": "Gabi the Giraffe", "username": "dala-1300", "fallback": "SF 2"},
    {"name": "Tara the Tiger", "username": "dala-1600", "fallback": "SF 3"},
]

STALE_DAYS = 30
# A bot that hasn't been online recently won't accept challenges.
# We flag it as OFFLINE to surface transient issues the weekly cron would miss.
OFFLINE_DAYS = 3


BULK_URL = "https://lichess.org/api/users"
USER_AGENT = "ChessPals-BotHealthCheck/1.0 (+https://github.com/paljenczy/chesspals-app)"
# Lichess API docs require waiting a full minute after an HTTP 429 response.
MAX_ATTEMPTS = 3
DEFAULT_RETRY_DELAYS = (60, 90)
EXIT_UNHEALTHY = 1
EXIT_RATE_LIMITED = 2
EXIT_API_ERROR = 3


class RateLimitError(Exception):
    """Raised when Lichess continues returning HTTP 429 after all retries."""


def _retry_delay(err: urllib.error.HTTPError, attempt: int) -> int:
    retry_after = err.headers.get("Retry-After") if err.headers else None
    if retry_after is not None:
        try:
            return max(1, min(int(retry_after), 120))
        except ValueError:
            pass
    return DEFAULT_RETRY_DELAYS[min(attempt, len(DEFAULT_RETRY_DELAYS) - 1)]


def _parse_user(data: dict) -> dict:
    seen_at = data.get("seenAt")
    seen_dt = None
    days_ago = None
    if seen_at:
        seen_dt = datetime.fromtimestamp(seen_at / 1000, tz=timezone.utc)
        days_ago = (datetime.now(timezone.utc) - seen_dt).days
    return {
        "exists": True,
        "online": data.get("online", False),
        "seen": seen_dt.isoformat() if seen_dt else None,
        "days_ago": days_ago,
        "disabled": data.get("disabled", False),
        "tosViolation": data.get("tosViolation", False),
    }


def fetch_all_bots(usernames: list[str]) -> dict[str, dict]:
    body = ",".join(usernames).encode()
    headers = {
        "Accept": "application/json",
        "Content-Type": "text/plain",
        "User-Agent": USER_AGENT,
    }
    token = os.environ.get("LICHESS_API_TOKEN")
    if token:
        headers["Authorization"] = f"Bearer {token}"

    req = urllib.request.Request(
        BULK_URL,
        data=body,
        headers=headers,
        method="POST",
    )
    for attempt in range(MAX_ATTEMPTS):
        try:
            with urllib.request.urlopen(req, timeout=15) as resp:
                users = json.loads(resp.read())
                return {u["id"].lower(): _parse_user(u) for u in users}
        except urllib.error.HTTPError as e:
            if e.code == 429:
                if attempt < MAX_ATTEMPTS - 1:
                    delay = _retry_delay(e, attempt)
                    print(
                        f"Lichess API rate-limited (HTTP 429); retrying in {delay}s "
                        f"(attempt {attempt + 1}/{MAX_ATTEMPTS})...",
                        file=sys.stderr,
                    )
                    time.sleep(delay)
                    continue
                raise RateLimitError(
                    f"Lichess API returned HTTP 429 after {MAX_ATTEMPTS} attempts"
                ) from e
            raise
    return {}


def main():
    ci_mode = "--ci" in sys.argv
    json_mode = "--json" in sys.argv
    results = []
    problems = []

    usernames = [b["username"] for b in BOTS]
    try:
        bot_data = fetch_all_bots(usernames)
    except RateLimitError as e:
        print(f"ERROR: {e}", file=sys.stderr)
        sys.exit(EXIT_RATE_LIMITED)
    except (urllib.error.URLError, TimeoutError, OSError) as e:
        print(f"ERROR: Failed to query Lichess API: {e}", file=sys.stderr)
        sys.exit(EXIT_API_ERROR)

    for bot in BOTS:
        info = bot_data.get(bot["username"].lower(), {"exists": False, "online": False, "seen": None, "disabled": False})
        status = "OK"
        problem = None

        if not info["exists"]:
            status = "GONE"
            problem = f"{bot['name']} ({bot['username']}) — account no longer exists"
        elif info.get("disabled") or info.get("tosViolation"):
            status = "BANNED"
            problem = f"{bot['name']} ({bot['username']}) — account disabled/TOS violation"
        elif info["days_ago"] is not None and info["days_ago"] > STALE_DAYS:
            status = "STALE"
            problem = f"{bot['name']} ({bot['username']}) — last seen {info['days_ago']} days ago"
        elif not info.get("online") and (info["days_ago"] is None or info["days_ago"] > OFFLINE_DAYS):
            status = "OFFLINE"
            seen_str = f"{info['days_ago']}d ago" if info.get("days_ago") is not None else "unknown"
            problem = f"{bot['name']} ({bot['username']}) — currently offline (last seen: {seen_str})"

        if problem:
            problems.append(problem)

        results.append({
            **bot,
            **info,
            "status": status,
        })

    if json_mode:
        print(json.dumps(results, indent=2, default=str))
    else:
        print(f"{'Character':<25} {'Username':<20} {'Status':<8} {'Online':<8} {'Last seen':<15} {'Fallback'}")
        print("-" * 100)
        for r in results:
            online = "yes" if r.get("online") else "no"
            seen = f"{r['days_ago']}d ago" if r.get("days_ago") is not None else "unknown"
            if not r["exists"]:
                online = "-"
                seen = "-"
            print(f"{r['name']:<25} {r['username']:<20} {r['status']:<8} {online:<8} {seen:<15} {r['fallback']}")

        print()
        if problems:
            print(f"PROBLEMS ({len(problems)}):")
            for p in problems:
                print(f"  - {p}")
        else:
            print("All bots healthy.")

    if ci_mode and problems:
        sys.exit(EXIT_UNHEALTHY)


if __name__ == "__main__":
    main()
