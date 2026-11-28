"""Lenny phone alerts.

Runs on a schedule in GitHub Actions. Sends a push alert through ntfy when
something new lands in Plex, and once a morning lists the shows from the Plex
library that have an episode airing that day.

Needs these repository secrets: NTFY_TOPIC, PLEX_URL (the server's address
from outside the house, with Remote Access on) and PLEX_TOKEN. TMDB_API_KEY
is optional and turns on the morning list. With any of the first three
missing it does nothing.
"""

import datetime as dt
import json
import os
import sys
import urllib.parse
import urllib.request

STATE_FILE = os.path.join(os.environ.get("STATE_DIR", "."), "lenny-notify.json")
TOPIC = os.environ.get("NTFY_TOPIC", "").strip()
PLEX_URL = os.environ.get("PLEX_URL", "").strip().rstrip("/")
PLEX_TOKEN = os.environ.get("PLEX_TOKEN", "").strip()
TMDB_KEY = os.environ.get("TMDB_API_KEY", "").strip()
MORNING_HOUR_UTC = 8


def load_state():
    try:
        with open(STATE_FILE) as f:
            return json.load(f)
    except Exception:
        return {}


def save_state(state):
    os.makedirs(os.path.dirname(STATE_FILE) or ".", exist_ok=True)
    with open(STATE_FILE, "w") as f:
        json.dump(state, f)


def ntfy(title, message, tags=None, click=None):
    body = {"topic": TOPIC, "title": title, "message": message}
    if tags:
        body["tags"] = tags
    if click:
        body["click"] = click
    req = urllib.request.Request(
        "https://ntfy.sh/",
        data=json.dumps(body).encode(),
        headers={"Content-Type": "application/json"},
    )
    urllib.request.urlopen(req, timeout=15).read()


def plex(path, **query):
    query["X-Plex-Token"] = PLEX_TOKEN
    url = f"{PLEX_URL}{path}?{urllib.parse.urlencode(query)}"
    req = urllib.request.Request(url, headers={"Accept": "application/json"})
    with urllib.request.urlopen(req, timeout=30) as r:
        return json.load(r).get("MediaContainer", {})


def tmdb(path, **query):
    query["api_key"] = TMDB_KEY
    url = f"https://api.themoviedb.org/3{path}?{urllib.parse.urlencode(query)}"
    with urllib.request.urlopen(url, timeout=20) as r:
        return json.load(r)


def describe(m):
    kind = m.get("type")
    if kind == "episode":
        return (
            f"{m.get('grandparentTitle', '')} "
            f"S{m.get('parentIndex', '?')} E{m.get('index', '?')}: {m.get('title', '')}"
        )
    if kind == "season":
        return f"{m.get('parentTitle', '')}: {m.get('title', '')}"
    year = f" ({m['year']})" if m.get("year") else ""
    return f"{m.get('title', '')}{year}"


def new_media(state, now):
    since = state.get("lastAddedAt") or int(now.timestamp()) - 3600
    items = plex("/library/recentlyAdded", **{"X-Plex-Container-Size": 50}).get(
        "Metadata", []
    )
    fresh = [m for m in items if int(m.get("addedAt", 0)) > since]
    if fresh:
        state["lastAddedAt"] = max(int(m.get("addedAt", 0)) for m in fresh)
        lines = [describe(m) for m in sorted(fresh, key=lambda m: m.get("addedAt", 0))]
        title = "New in Plex" if len(lines) == 1 else f"{len(lines)} new in Plex"
        shown = lines[:8] + ([f"and {len(lines) - 8} more"] if len(lines) > 8 else [])
        ntfy(title, "\n".join(shown), tags=["clapper"])
    elif "lastAddedAt" not in state:
        state["lastAddedAt"] = since


def airing_today(state, now):
    today = now.date().isoformat()
    if not TMDB_KEY or now.hour < MORNING_HOUR_UTC or state.get("airingSent") == today:
        return
    state["airingSent"] = today
    shows = []
    for section in plex("/library/sections").get("Directory", []):
        if section.get("type") != "show":
            continue
        shows += plex(f"/library/sections/{section['key']}/all", includeGuids=1).get(
            "Metadata", []
        )
    airing = []
    for show in shows:
        ids = dict(
            g["id"].split("://", 1) for g in show.get("Guid", []) if "://" in g.get("id", "")
        )
        tmdb_id = ids.get("tmdb")
        try:
            if not tmdb_id and ids.get("tvdb"):
                found = tmdb(f"/find/{ids['tvdb']}", external_source="tvdb_id")
                results = found.get("tv_results") or []
                tmdb_id = results[0]["id"] if results else None
            if not tmdb_id:
                continue
            details = tmdb(f"/tv/{tmdb_id}")
        except Exception:
            continue
        nxt = details.get("next_episode_to_air") or {}
        if nxt.get("air_date") == today:
            airing.append(
                f"{show.get('title')} S{nxt.get('season_number')} E{nxt.get('episode_number')}"
                + (f": {nxt['name']}" if nxt.get("name") else "")
            )
    if airing:
        ntfy("On today", "\n".join(airing), tags=["tv"])


def main():
    if not (TOPIC and PLEX_URL and PLEX_TOKEN):
        print("Lenny alerts are not set up (NTFY_TOPIC, PLEX_URL, PLEX_TOKEN). Nothing to do.")
        save_state(load_state())
        return 0
    now = dt.datetime.now(dt.timezone.utc)
    state = load_state()
    try:
        new_media(state, now)
        airing_today(state, now)
        state.pop("failingSince", None)
    except Exception as e:
        print(f"Check failed: {e}", file=sys.stderr)
        # One alert a day at most, so a server that's off overnight doesn't
        # buzz the phone every half hour.
        today = now.date().isoformat()
        if state.get("failAlertSent") != today:
            state["failAlertSent"] = today
            try:
                ntfy(
                    "Lenny can't reach Plex",
                    "The alert check couldn't reach your Plex server. Is the NAS "
                    "on, and Remote Access switched on in Plex?",
                    tags=["warning"],
                )
            except Exception:
                pass
    save_state(state)
    return 0


if __name__ == "__main__":
    sys.exit(main())
