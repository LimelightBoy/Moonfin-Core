import re
#!/usr/bin/env python3
"""Lenny: a small TV guide for website channels, made once a day on GitHub.

Downloads free listings (EPGTalk's XMLTV files for US and UK channels and
US local stations, and Pluto TV's US guide), keeps the next 36 hours, drops descriptions, artwork
and everything else Lenny doesn't show, and writes one small gzipped JSON
file. The TV downloads that instead of the 48 MB original, so it costs the
TV almost nothing.

Output: {"made": <unix>, "channels": {"<name>": [[start, stop, title, sub], ...]},
         "logos": {"<name>": "<logo url>"}}
"""

import gzip
import io
import json
import sys
import time
import urllib.parse
import urllib.request
import uuid
import xml.etree.ElementTree as ET
from datetime import datetime, timedelta, timezone

EPGTALK = "https://raw.githubusercontent.com/acidjesuz/EPGTalk/master/guide.xml.gz"
# US local stations (CBS Washington, ABC Chicago...) in 140+ markets.
EPGTALK_LOCAL = "https://raw.githubusercontent.com/acidjesuz/EPGTalk/master/US_local_guide.xml.gz"
HOURS = 36


def fetch(url, timeout=120):
    req = urllib.request.Request(url, headers={"User-Agent": "Lenny-guide/1.0"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.read()


def xmltv_time(s):
    # 20261214180000 +0000
    s = s.strip()
    base = datetime.strptime(s[:14], "%Y%m%d%H%M%S")
    off = s[14:].strip()
    if off:
        sign = 1 if off[0] == "+" else -1
        h, m = int(off[1:3]), int(off[3:5])
        base -= sign * timedelta(hours=h, minutes=m)
    return int(base.replace(tzinfo=timezone.utc).timestamp())


def add(out, name, start, stop, title, sub):
    name = " ".join(name.split())
    if not name or not title:
        return
    out.setdefault(name, []).append([start, stop, title, sub or ""])


LOGOS = {}


def logo(name, url):
    name = " ".join((name or "").split())
    if name and url and url.startswith("http") and name not in LOGOS:
        LOGOS[name] = url


def key(name):
    """The same as PlusWebGuide.key in Lenny, so names match up there."""
    n = (name or "").lower()
    n = re.sub(r"\((.*?)\)", " ", n)
    n = re.sub(r"\b(hd|uhd|4k|east|west|us|usa|uk|live|tv|channel|network)\b", " ", n)
    n = n.replace("&", "and")
    return re.sub(r"[^a-z0-9]", "", n)


IPTV_ORG = "https://iptv-org.github.io/api/"
LOGO_COUNTRIES = {"US", "UK", "GB", "CA", "AU", "IE", "NZ"}


def more_logos():
    """Logos for channels the listings don't have (Court TV, Dateline 24/7
    and so on), from the iptv-org channel database, by matching name."""
    channels = json.loads(fetch(IPTV_ORG + "channels.json"))
    try:
        logo_rows = json.loads(fetch(IPTV_ORG + "logos.json"))
    except Exception:
        logo_rows = []
    best = {}
    for row in logo_rows:
        if row.get("feed"):
            continue
        url = row.get("url") or ""
        if not url.startswith("http"):
            continue
        score = (row.get("format") in ("PNG", "SVG"), row.get("width") or 0)
        old = best.get(row.get("channel"))
        if old is None or score > old[0]:
            best[row.get("channel")] = (score, url)
    out = {}
    for c in channels:
        if c.get("is_nsfw") or c.get("closed"):
            continue
        if c.get("country") not in LOGO_COUNTRIES:
            continue
        url = (best.get(c.get("id")) or (None, c.get("logo")))[1]
        if not url or not str(url).startswith("http"):
            continue
        for name in [c.get("name")] + list(c.get("alt_names") or []):
            k = key(name)
            if len(k) >= 3 and k not in out:
                out[k] = url
    return out


def from_xmltv(raw, now, end, out):
    names = {}
    # Streamed, so the big file is never all held at once.
    for _, el in ET.iterparse(io.BytesIO(gzip.decompress(raw)), events=("end",)):
        if el.tag == "channel":
            dn = el.find("display-name")
            if dn is not None and dn.text:
                names[el.get("id")] = dn.text.strip()
                ic = el.find("icon")
                if ic is not None:
                    logo(dn.text, ic.get("src") or "")
            el.clear()
        elif el.tag == "programme":
            try:
                start, stop = xmltv_time(el.get("start")), xmltv_time(el.get("stop"))
            except Exception:
                el.clear()
                continue
            if stop > now and start < end:
                name = names.get(el.get("channel"))
                t = el.find("title")
                st = el.find("sub-title")
                if name and t is not None and t.text:
                    add(out, name, start, stop, t.text.strip(),
                        (st.text or "").strip() if st is not None else "")
            el.clear()


def from_pluto(now, end, out):
    start = datetime.fromtimestamp(now, timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    stop = datetime.fromtimestamp(end, timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    q = urllib.parse.urlencode({
        "start": start, "stop": stop,
        "deviceId": str(uuid.uuid4()), "deviceMake": "Chrome",
        "deviceType": "web", "deviceVersion": "unknown",
        "appName": "web", "appVersion": "unknown", "clientID": str(uuid.uuid4()),
    })
    data = json.loads(fetch("https://api.pluto.tv/v2/channels?" + q, timeout=60))
    for ch in data:
        name = ch.get("name") or ""
        logo(name, (ch.get("colorLogoPNG") or ch.get("logo") or {}).get("path") or "")
        for p in ch.get("timelines") or []:
            try:
                s = int(datetime.fromisoformat(p["start"].replace("Z", "+00:00")).timestamp())
                e = int(datetime.fromisoformat(p["stop"].replace("Z", "+00:00")).timestamp())
            except Exception:
                continue
            ep = p.get("episode") or {}
            add(out, name, s, e, p.get("title") or ep.get("name") or "",
                ep.get("name") if ep.get("name") != p.get("title") else "")


def main():
    path = sys.argv[1] if len(sys.argv) > 1 else "guide.json.gz"
    now = int(time.time()) - 3600
    end = now + HOURS * 3600
    out = {}
    for label, job in (("EPGTalk", lambda: from_xmltv(fetch(EPGTALK), now, end, out)),
                       ("EPGTalk US local", lambda: from_xmltv(fetch(EPGTALK_LOCAL), now, end, out)),
                       ("Pluto US", lambda: from_pluto(now, end, out))):
        try:
            before = len(out)
            job()
            print(f"{label}: ok, {len(out) - before} new channels")
        except Exception as e:
            print(f"{label}: failed ({e}); carrying on without it")
    for name in out:
        seen, keep = set(), []
        for p in sorted(out[name]):
            if p[0] in seen:
                continue
            seen.add(p[0])
            keep.append(p)
        out[name] = keep
    if not out:
        print("Nothing fetched; leaving the old guide in place.")
        sys.exit(1)
    logos = {n: u for n, u in LOGOS.items() if n in out}
    print(f"{len(logos)} channel logos")
    try:
        extra = more_logos()
        print(f"{len(extra)} more logos by name")
    except Exception as e:
        extra = {}
        print(f"More logos: failed ({e}); carrying on without them")
    body = json.dumps({"made": int(time.time()), "channels": out, "logos": logos, "more_logos": extra},
                      separators=(",", ":"), ensure_ascii=False).encode("utf-8")
    with open(path, "wb") as f:
        f.write(gzip.compress(body, 9))
    print(f"{len(out)} channels, {len(body)//1024} KB, {len(gzip.compress(body, 9))//1024} KB gzipped")


if __name__ == "__main__":
    main()
