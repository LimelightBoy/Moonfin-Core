"""Lenny: checks every built-in channel list before a release.

Reads the presets from lib/data/services/plus_presets.dart, loads each list
and guide, tries a few of each list's streams, and checks whether Pluto TV
plays again without a sign-in. Writes assets/plus/preset_status.json, which
the app reads to hide lists that are gone and to offer Pluto again, and a
short report for the release notes.
"""

import datetime as dt
import json
import random
import re
import sys
import urllib.request

PRESETS = "lib/data/services/plus_presets.dart"
STATUS = "assets/plus/preset_status.json"
REPORT = "lenny-check.md"
UA = {"User-Agent": "Mozilla/5.0 (Linux; Android 12) Lenny"}
GUIDES = "https://raw.githubusercontent.com/matthuisman/i.mjh.nz/master"


def fetch(url, limit=None, timeout=25):
    req = urllib.request.Request(url, headers=UA)
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.status, (r.read(limit) if limit else r.read())


def presets():
    src = open(PRESETS, encoding="utf-8").read()
    out = []
    for m in re.finditer(r"PlusPreset\(\s*'((?:[^'\\]|\\.)*)',\s*'(?:[^'\\]|\\.)*',\s*'([^']+)'(.*?)\),\n", src, re.S):
        name, file, rest = m.group(1).replace("\\'", "'"), m.group(2), m.group(3)
        custom = re.search(r"customUrl:\s*'([^']+)'", rest)
        guide = re.search(r"guideService:\s*'([^']+)'", rest)
        region = re.search(r"region:\s*'([^']+)'", rest)
        url = custom.group(1) if custom else f"https://raw.githubusercontent.com/iptv-org/iptv/master/streams/{file}.m3u"
        epg = f"{GUIDES}/{guide.group(1)}/{region.group(1) if region else 'all'}.xml.gz" if guide else None
        out.append({"name": name, "file": file, "url": url, "epg": epg})
    return out


def streams(text):
    return [l.strip() for l in text.splitlines() if l.strip().startswith("http")]


def stream_ok(url):
    try:
        status, body = fetch(url, limit=2048, timeout=15)
        return status < 400 and len(body) > 0
    except Exception:
        return False


def check(p):
    try:
        status, body = fetch(p["url"])
        text = body.decode("utf-8", "replace")
    except Exception as e:
        return {"ok": False, "channels": 0, "note": f"list didn't load ({e.__class__.__name__})"}
    urls = streams(text)
    if status >= 400 or not urls:
        return {"ok": False, "channels": 0, "note": "list is empty or gone"}
    sample = random.sample(urls, min(6, len(urls)))
    playing = sum(stream_ok(u) for u in sample)
    guide = ""
    if p["epg"]:
        try:
            fetch(p["epg"], limit=1024)
            guide = ", guide OK"
        except Exception:
            guide = ", guide not loading"
    return {"ok": True, "channels": len(urls), "note": f"{len(urls)} channels, {playing} of {len(sample)} sample streams play{guide}"}


def main():
    found = presets()
    if not found:
        print("No presets found; leaving the status file alone.")
        return 0
    results, dead = {}, []
    lines = ["### Channel list check", ""]
    for p in found:
        if p["url"].startswith("lenny-pluto:"):
            continue
        r = check(p)
        results[p["url"]] = r
        if not r["ok"] and not p["file"].endswith("_pluto"):
            dead.append(p["url"])
        if not p["file"].endswith("_pluto"):
            lines.append(f"- {p['name']}: {r['note'] if r['ok'] else 'GONE, hidden in this version (' + r['note'] + ')'}")
    pluto_works = False
    pluto_note = "didn't answer"
    try:
        import json as _json, uuid
        q = ("appName=web&appVersion=9.6.0&deviceVersion=122.0.0&deviceModel=web&deviceMake=chrome"
             f"&deviceType=web&clientID={uuid.uuid4()}&clientModelNumber=1.0.0&serverSideAds=false"
             "&drmCapabilities=&channelID=&blockingMode=")
        _, body = fetch("https://boot.pluto.tv/v4/start?" + q)
        boot = _json.loads(body.decode("utf-8", "replace"))
        token = boot.get("sessionToken")
        if token:
            req = urllib.request.Request(
                "https://service-channels.clusters.pluto.tv/v2/guide/channels?channelIds=&offset=0&limit=1000&sort=number:asc",
                headers={"Authorization": f"Bearer {token}", "User-Agent": "Mozilla/5.0"})
            with urllib.request.urlopen(req, timeout=25) as r:
                channels = _json.loads(r.read().decode("utf-8", "replace")).get("data", [])
            pluto_works = len(channels) > 0
            pluto_note = f"answered with {len(channels)} channels from GitHub's US servers"
    except Exception as e:
        pluto_note = f"didn't answer ({e.__class__.__name__})"
    lines.append(f"- Pluto TV (Lenny's own connection): {pluto_note}")
    today = dt.date.today().isoformat()
    json.dump({"dead": dead, "plutoWorks": pluto_works, "checkedAt": today,
               "lists": {u: r["note"] for u, r in results.items()}},
              open(STATUS, "w"), indent=1)
    open(REPORT, "w").write("\n".join(lines) + "\n")
    print("\n".join(lines))
    return 0


if __name__ == "__main__":
    sys.exit(main())
