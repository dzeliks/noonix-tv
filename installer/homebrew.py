#!/usr/bin/env python3
"""writes tv/hb.json, the repository people add in lg's Homebrew Channel (Settings, Add repository).
  homebrew.py <the released .ipk>      the release workflow runs it after publishing
the channel reads {packages: [{id, title, iconUri, manifest: {...}}]} and installs manifest.ipkUrl after checking its sha256"""
import hashlib, json, pathlib, re, sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
RAW = "https://raw.githubusercontent.com/dzeliks/noonix-tv/main/"
sys.path.insert(0, str(ROOT / "installer"))
from noonix_installer.lg import APP
ipk = pathlib.Path(sys.argv[1])
version = re.search(r"-(\d+\.\d+\.\d+)-webos", ipk.name).group(1)
about = "Movies and shows from your own library and the addons you add. Unofficial preview for LG TVs."
icon = RAW + "tv/static/icons/icon-130.png"
data = ipk.read_bytes()
(ROOT / "tv/hb.json").write_text(json.dumps({"packages": [{
    "id": APP, "title": "Noonix TV", "iconUri": icon, "pool": "main", "shortDescription": about,
    "manifest": {
        "id": APP, "version": version, "type": "web", "title": "Noonix TV", "appDescription": about, "iconUri": icon,
        "sourceUrl": "https://github.com/dzeliks/noonix-tv", "rootRequired": False,
        "ipkUrl": "https://github.com/dzeliks/noonix-tv/releases/download/v%s/%s" % (version, ipk.name),
        "ipkHash": {"sha256": hashlib.sha256(data).hexdigest()}, "ipkSize": len(data)}}]}, indent=2) + "\n")
