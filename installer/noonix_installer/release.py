"""the newest noonix tv from github, checked against the release's own checksums"""
import hashlib, json, os, re, urllib.error
from .base import Fail, home, http, load, save

REPO = "https://github.com/dzeliks/noonix-tv/releases/"
LIST = "https://api.github.com/repos/dzeliks/noonix-tv/releases?per_page=20"
KINDS = {"samsung": r"Noonix-TV-(\d[\d.]*)-tizen[\w-]*\.wgt", "lg": r"Noonix-TV-(\d[\d.]*)-webos[\w-]*\.ipk"}
_found = {}


def _look(base):
    text = http(base + "SHA256SUMS", limit=1 << 20).decode("utf-8", "replace")
    for h, n in re.findall(r"^([0-9a-f]{64})\s+\*?(\S+)$", text, re.M):
        for brand, kind in KINDS.items():
            m = re.fullmatch(kind, n)
            if m:
                _found.setdefault(brand, (m.group(1), n, h, base))


def find(brand):
    """(version, file name, sha256, where it is)"""
    try:
        if brand not in _found:
            _look(REPO + "latest/download/")
        if brand not in _found:
            # the latest one is a hotfix for computers only
            for r in json.loads(http(LIST, limit=8 << 20)):
                if not r["draft"] and not r["prerelease"] and any(re.fullmatch(KINDS[brand], a["name"]) for a in r["assets"]):
                    _look(REPO + "download/%s/" % r["tag_name"])
                    break
    except urllib.error.HTTPError as e:
        raise Fail("no_release", why="HTTP %d" % e.code)
    if brand not in _found:
        raise Fail("no_release", why=brand)
    return _found[brand]


def fetch(brand, progress=None):
    """(version, bytes)"""
    ver, name, digest, base = find(brand)
    data = load("cache/" + name, True)
    if data is None or hashlib.sha256(data).hexdigest() != digest:
        try:
            data = http(base + name, timeout=60, progress=progress)
        except urllib.error.HTTPError as e:
            raise Fail("no_release", why="HTTP %d" % e.code)
        if hashlib.sha256(data).hexdigest() != digest:
            raise Fail("bad_download")
        for old in os.listdir(os.path.join(home(), "cache")) if os.path.isdir(os.path.join(home(), "cache")) else []:
            os.remove(os.path.join(home(), "cache", old))
        save("cache/" + name, data)
    return ver, data
