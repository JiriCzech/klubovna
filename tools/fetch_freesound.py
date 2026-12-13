"""Read-only Freesound helper: search and download HQ OGG previews of CC0 sounds.

    python tools/fetch_freesound.py search "query words" [--filter '...'] [--sort rating_desc] [--n 15]
    python tools/fetch_freesound.py info <id> [<id> ...]
    python tools/fetch_freesound.py fetch <id> [<id> ...]

The API token is read from <Game-dev>/.env (FREESOUND_TOKEN) and sent only in the Authorization header to
freesound.org. It is never printed, logged or put in a URL. Previews come from cdn.freesound.org without the token.
Only sounds whose licence is Creative Commons 0 are downloaded. Each download goes to
<repo>/../klubovna-progress/freesound/<id>_<slug>.ogg and is added to manifest.json there (existing entries are kept).
"""

import argparse
import json
import os
import re
import ssl
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

import certifi

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ENV_FILE = os.path.join(os.path.dirname(os.path.dirname(ROOT)), ".env")
OUT_DIR = os.path.join(os.path.dirname(ROOT), "klubovna-progress", "freesound")
MANIFEST = os.path.join(OUT_DIR, "manifest.json")
API = "https://freesound.org/apiv2/"
ALLOWED_HOSTS = ("freesound.org", "cdn.freesound.org")
CC0_MARK = "publicdomain/zero"
USER_AGENT = "sound-fetch-script/1.0"
CTX = ssl.create_default_context(cafile=certifi.where())


def load_token() -> str:
    with open(ENV_FILE, encoding="utf-8") as handle:
        for line in handle:
            line = line.strip()
            if line.startswith("FREESOUND_TOKEN"):
                value = line.split("=", 1)[1].strip().strip('"').strip("'")
                if value:
                    return value
    raise SystemExit("FREESOUND_TOKEN not found in the .env file")


def http_get(url: str, token: str | None) -> bytes:
    host = urllib.parse.urlparse(url).hostname
    if host not in ALLOWED_HOSTS:
        raise SystemExit("refusing to talk to host %s" % host)
    headers = {"User-Agent": USER_AGENT}
    if token and host == "freesound.org":
        headers["Authorization"] = "Token " + token
    request = urllib.request.Request(url, headers=headers)
    for attempt in range(6):
        try:
            with urllib.request.urlopen(request, context=CTX, timeout=60) as response:
                return response.read()
        except urllib.error.HTTPError as error:
            if error.code == 429 and attempt < 5:       # rate limited: wait and retry
                time.sleep(20 * (attempt + 1))
                continue
            raise SystemExit("HTTP %d for %s" % (error.code, url.split("?")[0]))
    raise SystemExit("gave up on " + url.split("?")[0])


def api_json(path: str, params: dict, token: str) -> dict:
    url = API + path + "?" + urllib.parse.urlencode(params)
    return json.loads(http_get(url, token))


def slug(name: str) -> str:
    return re.sub(r"[^a-z0-9]+", "_", name.lower()).strip("_")[:40]


def cmd_search(args, token) -> None:
    params = {"query": args.query, "fields": "id,name,duration,license,avg_rating,num_downloads,username,description",
              "page_size": args.n, "sort": args.sort}
    if args.filter:
        params["filter"] = args.filter
    data = api_json("search/text/", params, token)
    print("count:", data.get("count"))
    for item in data.get("results", []):
        lic = item["license"].rstrip("/").split("/")[-2:] if item.get("license") else "?"
        desc = (item.get("description") or "").replace("\n", " ").replace("\r", " ")[:150]
        print("%d | %s | %.2fs | %s | rating %.2f | dl %d | %s\n    %s" % (
            item["id"], item["name"], item["duration"], "/".join(lic), item.get("avg_rating") or 0,
            item.get("num_downloads") or 0, item["username"], desc))


def info(sound_id: int, token: str) -> dict:
    return api_json("sounds/%d/" % sound_id, {"fields": "id,name,username,license,duration,previews,description,tags,filesize"}, token)


def cmd_info(args, token) -> None:
    for sound_id in args.ids:
        meta = info(sound_id, token)
        print(sound_id, meta["name"], "|", meta["username"], "|", meta["license"], "|", meta["duration"], "s")
        print("  tags:", ",".join(meta.get("tags", [])))
        print("  desc:", (meta.get("description") or "").replace("\n", " ")[:600])


def cmd_fetch(args, token) -> None:
    os.makedirs(OUT_DIR, exist_ok=True)
    manifest = []
    if os.path.exists(MANIFEST):
        with open(MANIFEST, encoding="utf-8") as handle:
            manifest = json.load(handle)
    have = {entry["id"] for entry in manifest}
    total = 0
    for sound_id in args.ids:
        meta = info(sound_id, token)
        if CC0_MARK not in meta["license"]:
            print("SKIP %d: licence is %s" % (sound_id, meta["license"]))
            continue
        file_name = "%d_%s.ogg" % (sound_id, slug(meta["name"]))
        target = os.path.join(OUT_DIR, file_name)
        if os.path.exists(target):
            with open(target, "rb") as handle:
                data = handle.read()
        else:
            data = http_get(meta["previews"]["preview-hq-ogg"], None)
            if data[:4] != b"OggS":
                print("SKIP %d: not an OGG file" % sound_id)
                continue
            with open(target, "wb") as handle:
                handle.write(data)
            total += len(data)
        if sound_id not in have:
            have.add(sound_id)
            manifest.append({"id": sound_id, "file": file_name, "name": meta["name"], "author": meta["username"],
                             "license": meta["license"], "duration_s": round(meta["duration"], 2),
                             "page": "https://freesound.org/s/%d/" % sound_id, "bytes": len(data)})
            with open(MANIFEST, "w", encoding="utf-8") as handle:      # saved after every sound
                json.dump(manifest, handle, indent=1, ensure_ascii=False)
        print("OK %d -> %s (%d bytes, %.2f s, %s)" % (sound_id, file_name, len(data), meta["duration"], meta["username"]))
    print("newly downloaded bytes:", total)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    sub = parser.add_subparsers(dest="mode", required=True)
    search = sub.add_parser("search")
    search.add_argument("query")
    search.add_argument("--filter", default='license:"Creative Commons 0" duration:[0.2 TO 12]')
    search.add_argument("--sort", default="rating_desc")
    search.add_argument("--n", type=int, default=15)
    for name in ("info", "fetch"):
        sp = sub.add_parser(name)
        sp.add_argument("ids", type=int, nargs="+")
    args = parser.parse_args()
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    token = load_token()
    {"search": cmd_search, "info": cmd_info, "fetch": cmd_fetch}[args.mode](args, token)
    return 0


if __name__ == "__main__":
    sys.exit(main())
