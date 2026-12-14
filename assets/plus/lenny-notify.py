#!/usr/bin/env python3
"""Lenny's new-episode alerts, run on the NAS by a DSM scheduled task.

Lenny on the TV keeps lenny-notify.json next to this file up to date: your
saved shows (with their TMDB numbers), the TMDB key, your Plex address and
key, and the ntfy topic your phone listens to. Each run this:

  * asks TMDB whether any saved show has a new episode out, and
  * asks Plex whether any episodes were added since the last run,
  * and, for actors you follow, whether a new film or show of theirs is out,

and sends one ntfy notification per new episode, never the same one twice.
The first run only notes what's already out, so you aren't sent old ones.

It only writes to the disk when it has sent something, and uses nothing
between runs. Plain Python 3, nothing to install.
"""

import json
import os
import sys
import time
import urllib.parse
import urllib.request
from datetime import date, datetime, timedelta

HERE = os.path.dirname(os.path.abspath(__file__))
CONFIG = os.path.join(HERE, "lenny-notify.json")
STATE = os.path.join(HERE, "lenny-notify-state.json")


def get_json(url, headers=None, timeout=20):
    req = urllib.request.Request(url, headers=headers or {})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.loads(r.read().decode("utf-8"))


def notify(server, topic, title, message, click=None, tags="tv"):
    # Sent as JSON, so names with accents or quotes come through intact.
    body = {"topic": topic, "title": title, "message": message, "tags": [tags]}
    if click:
        body["click"] = click
    req = urllib.request.Request(
        server.rstrip("/"),
        data=json.dumps(body).encode("utf-8"),
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=20) as r:
        r.read()


def load(path, default):
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except Exception:
        return default


def episode_code(s, e):
    return "S%d E%d" % (s, e)


def check_tmdb(cfg, state, send):
    key = cfg.get("tmdbKey") or ""
    seen = state.setdefault("tmdb", {})
    if not key:
        return
    today = date.today()
    for show in cfg.get("shows", []):
        tid = show.get("tmdb")
        if not tid:
            continue
        try:
            d = get_json(
                "https://api.themoviedb.org/3/tv/%s?api_key=%s&language=en-GB"
                % (tid, urllib.parse.quote(key))
            )
        except Exception as e:
            print("TMDB %s: %s" % (show.get("name"), e))
            continue
        last = d.get("last_episode_to_air") or {}
        s, e, aired = last.get("season_number"), last.get("episode_number"), last.get("air_date")
        if s is None or e is None or not aired:
            continue
        try:
            aired_on = datetime.strptime(aired, "%Y-%m-%d").date()
        except ValueError:
            continue
        mark = "%d:%d" % (s, e)
        before = seen.get(str(tid))
        if before == mark:
            continue
        seen[str(tid)] = mark
        # TMDB sometimes steps back after a correction: that's not news.
        if before is not None:
            try:
                ps, pe = (int(x) for x in before.split(":"))
                if (s, e) <= (ps, pe):
                    state["_changed"] = True
                    continue
            except ValueError:
                pass
        # First sight of a show, or something that aired a while ago: just
        # note it. Only episodes out in the last couple of days are news.
        if before is None or aired_on < today - timedelta(days=2) or aired_on > today:
            state["_changed"] = True
            continue
        name = show.get("name") or d.get("name") or "A saved show"
        ep_name = last.get("name") or ""
        where = show.get("service")
        msg = "%s is out%s." % (episode_code(s, e), ' on ' + where if where else "")
        if ep_name and not ep_name.lower().startswith("episode"):
            msg = "%s, “%s”, is out%s." % (
                episode_code(s, e), ep_name, ' on ' + where if where else "")
        send("New episode: " + name, msg)


def check_people(cfg, state, send):
    key = cfg.get("tmdbKey") or ""
    seen = state.setdefault("people", {})
    if not key:
        return
    today = date.today()
    for person in cfg.get("people", []):
        pid = person.get("tmdb")
        if not pid:
            continue
        try:
            d = get_json(
                "https://api.themoviedb.org/3/person/%s/combined_credits?api_key=%s&language=en-GB"
                % (pid, urllib.parse.quote(key))
            )
        except Exception as e:
            print("TMDB %s: %s" % (person.get("name"), e))
            continue
        out = []
        for c in (d.get("cast") or []) + [
            c for c in (d.get("crew") or []) if c.get("job") in ("Director", "Creator")
        ]:
            if c.get("media_type") not in ("movie", "tv"):
                continue
            # Talk shows, news and awards nights aren't news.
            if set(c.get("genre_ids") or []) & {10767, 10763}:
                continue
            when = c.get("release_date") or c.get("first_air_date") or ""
            try:
                on = datetime.strptime(when, "%Y-%m-%d").date()
            except ValueError:
                continue
            if on <= today:
                out.append(("%s:%s" % (c["media_type"], c.get("id")), on, c))
        had = seen.get(str(pid))
        now = sorted({k for k, _, _ in out})
        if had is not None and set(had) == set(now):
            continue
        seen[str(pid)] = now
        state["_changed"] = True
        if had is None:
            continue  # First look: just note what's already out.
        name = person.get("name") or "Someone you follow"
        for k, on, c in out:
            if k in had or on < today - timedelta(days=3):
                continue
            title = c.get("title") or c.get("name") or "Something new"
            kind = "film" if c.get("media_type") == "movie" else "show"
            send("New from " + name, "%s, a %s, is out now." % (title, kind))


def check_plex(cfg, state):
    token = cfg.get("plexToken") or ""
    base = (cfg.get("plexUrl") or "http://127.0.0.1:32400").rstrip("/")
    if not token:
        return []
    try:
        d = get_json(
            base + "/library/recentlyAdded?X-Plex-Container-Start=0&X-Plex-Container-Size=60",
            {"Accept": "application/json", "X-Plex-Token": token},
        )
    except Exception as e:
        print("Plex: %s" % e)
        return []
    items = (d.get("MediaContainer") or {}).get("Metadata") or []
    since = state.get("plexSince")
    newest = since or 0
    found = []
    for it in items:
        added = int(it.get("addedAt") or 0)
        newest = max(newest, added)
        if since is None or added <= since:
            continue
        if it.get("type") == "episode":
            found.append((
                it.get("grandparentTitle") or "A show",
                episode_code(int(it.get("parentIndex") or 0), int(it.get("index") or 0)),
                it.get("title") or "",
            ))
        elif it.get("type") == "season":
            # Several episodes at once come back as their season.
            found.append((it.get("parentTitle") or "A show", it.get("title") or "New episodes", ""))
    if newest != since:
        state["plexSince"] = newest
        state["_changed"] = True
    return found


def main():
    cfg = load(CONFIG, None)
    if not cfg:
        print("No lenny-notify.json yet: open Lenny on the TV once.")
        return 1
    topic = cfg.get("ntfyTopic")
    server = cfg.get("ntfyServer") or "https://ntfy.sh"
    if not topic:
        print("No ntfy topic in lenny-notify.json.")
        return 1
    state = load(STATE, {})
    sent = []

    def send(title, msg):
        try:
            notify(server, topic, title, msg)
            sent.append(title)
            state["_changed"] = True
        except Exception as e:
            print("ntfy: %s" % e)

    if "--test" in sys.argv:
        send("Lenny", "Notifications from your NAS are working.")
    check_tmdb(cfg, state, send)
    check_people(cfg, state, send)
    for show, code, name in check_plex(cfg, state):
        send("New on Plex: " + show, code + (", “%s”" % name if name else "") + " was added.")

    if state.pop("_changed", False):
        state["lastRun"] = int(time.time())
        tmp = STATE + ".tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(state, f)
        os.replace(tmp, STATE)
    print("Sent %d." % len(sent))
    return 0


if __name__ == "__main__":
    sys.exit(main())
