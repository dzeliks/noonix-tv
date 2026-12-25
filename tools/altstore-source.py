#!/usr/bin/env python3
# the altstore / sidestore source (altstore-source.json): every published release with an iphone/ipad ipa,
# newest first, from github's releases (gh cli). release.yml's altstore job runs it once a release is out
# and puts the file on the latest release, so the source url never changes:
#   https://github.com/dzeliks/noonix-tv/releases/latest/download/altstore-source.json
#   tools/altstore-source.py [--repo owner/name] [--out altstore-source.json] [--source-url url]
# apple tv: altstore and sidestore don't install on tvOS, so the tvos ipa isn't listed
import argparse
import json
import os
import re
import struct
import subprocess
import sys

BUNDLE_ID = "io.github.dzeliks.noonix-tv"
TINT = "F0559F"


def gh(*args):
    return subprocess.run(["gh", *args], check=True, capture_output=True, text=True).stdout


def minos(version):
    # 1.0.1 lowered the floor from 26 to 17 (mac/ios.sh)
    n = tuple(int(x) for x in re.findall(r"\d+", version)[:3])
    return "17.0" if n >= (1, 0, 1) else "26.0"


# a release's notes cover every version; altstore shows only what changed on iphone and ipad
IOS = re.compile(r"\b(iPhones?|iPads?|iOS|every version|all versions|everywhere|on phones|on touch)\b", re.I)
OTHER = re.compile(r"\b(LG|Samsung|webOS|Tizen|TVs?|PCs?|Windows|Linux|macOS|Mac|Android|tvOS|browsers?|Chromebooks?|AppImage)\b")


def other_only(text):
    # names another platform and not the phone (the app's own name isn't a platform)
    t = re.sub(r"Noonix TV", "", text)
    return bool(OTHER.search(t)) and not IOS.search(t)


def ios_only(text):
    # the sections: a platform's own (kept for iphone/ipad, dropped for the others), or a general one
    # whose points are dropped when they're about another platform only
    out = []
    for i, sec in enumerate(re.split(r"(?m)^(?=### )", text)):
        head, _, rest = sec.partition("\n") if sec.startswith("### ") else ("", "", sec)
        if not head:
            # the lead paragraph speaks for every version: left out
            continue
        mine = bool(IOS.search(head))
        theirs = other_only(head)
        points = re.findall(r"(?m)^- .*(?:\n(?!- |### ).+)*", rest)
        keep = [x for x in points if mine or (not other_only(x) if not theirs else IOS.search(x))]
        if keep:
            out.append(head + "\n" + "\n".join(keep))
    return "\n\n".join(out)


def notes(body):
    # what's new on iphone and ipad, as plain text: past a personal preface (---), up to the download list
    parts = re.split(r"(?m)^---\s*$", body or "")
    text = parts[-1] if len(parts) > 1 else parts[0]
    text = re.split(r"(?m)^### Downloads", text)[0]
    text = ios_only(text) or "Fixes and changes for the other versions; nothing new on iPhone and iPad."
    text = re.sub(r"(?m)^#+\s*", "", text)
    text = text.replace("**", "").replace("`", "")
    text = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", text)
    return re.sub(r"\n{3,}", "\n\n", text).strip()


def screenshots(raw_base):
    # docs/screenshots/<device>/*.png in the checkout, upright ones first, then in name order (altstore wants each one's size)
    root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "docs", "screenshots")
    out = {}
    for device in ("iphone", "ipad"):
        d = os.path.join(root, device)
        if not os.path.isdir(d):
            continue
        shots = []
        for name in sorted(os.listdir(d)):
            if not name.endswith(".png"):
                continue
            with open(os.path.join(d, name), "rb") as f:
                head = f.read(24)
            # a png's size sits in its first chunk (IHDR), right after the signature
            w, h = struct.unpack(">II", head[16:24])
            shots.append({"imageURL": f"{raw_base}/docs/screenshots/{device}/{name}", "width": w, "height": h})
        # held upright first
        shots.sort(key=lambda x: x["width"] > x["height"])
        if shots:
            out[device] = shots
    return out


def sums(repo, tag):
    try:
        out = gh("release", "download", tag, "--repo", repo, "--pattern", "SHA256SUMS", "--output", "-")
    except subprocess.CalledProcessError:
        return {}
    have = {}
    for line in out.splitlines():
        p = line.split()
        if len(p) == 2:
            have[p[1].lstrip("*")] = p[0]
    return have


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--repo", default="dzeliks/noonix-tv")
    ap.add_argument("--out", default="altstore-source.json")
    ap.add_argument("--source-url", default="https://github.com/dzeliks/noonix-tv/releases/latest/download/altstore-source.json")
    a = ap.parse_args()

    raw = gh("api", "--paginate", f"repos/{a.repo}/releases?per_page=100")
    # --paginate joins the pages' arrays back to back
    releases = [r for page in json.loads("[" + raw.replace("][", "],[") + "]") for r in page]
    versions = []
    for r in releases:
        if r["draft"] or r["prerelease"]:
            continue
        v = r["tag_name"].lstrip("v")
        # (1.8.0's has another name)
        ipa = next((x for x in r["assets"] if x["name"] in (f"Noonix-TV-{v}-ios.ipa", f"Noonix-TV-{v}-ios-upright.ipa")), None)
        if not ipa:
            print(f"::warning::{r['tag_name']} has no iphone/ipad ipa: left out", file=sys.stderr)
            continue
        entry = {
            "version": v,
            "buildVersion": v,
            "date": r["published_at"],
            "localizedDescription": notes(r["body"]),
            "downloadURL": ipa["browser_download_url"],
            "size": ipa["size"],
            "minOSVersion": minos(v),
        }
        sha = sums(a.repo, r["tag_name"]).get(ipa["name"])
        if sha:
            entry["sha256"] = sha
        versions.append(entry)
    if not versions:
        sys.exit("no release has an ios ipa")
    versions.sort(key=lambda e: e["date"], reverse=True)

    raw_base = f"https://raw.githubusercontent.com/{a.repo}/main"
    source = {
        "name": "Noonix TV",
        "identifier": BUNDLE_ID + ".source",
        "sourceURL": a.source_url,
        "subtitle": "A media center for your TV, phone and computer",
        "description": "Noonix TV for iPhone and iPad, straight from its GitHub releases. Unsigned: AltStore or SideStore signs it with your Apple ID.",
        "iconURL": f"{raw_base}/tv/static/icons/icon-512.png",
        "website": f"https://github.com/{a.repo}",
        "tintColor": TINT,
        "apps": [{
            "name": "Noonix TV",
            "bundleIdentifier": BUNDLE_ID,
            "developerName": "dzeliks",
            # the store's card cuts a subtitle past about 30 characters
            "subtitle": "Movies, shows, your videos",
            "localizedDescription": (
                "Noonix TV plays the videos on your network and the sources you add yourself, with a "
                "controller-first interface that works with touch too. It comes with no sources.\n\n"
                f"Source code, every release and the changes: https://github.com/{a.repo}\n\n"
                "Only use videos you have the right to. See TERMS.md in the repository."
            ),
            "iconURL": f"{raw_base}/tv/static/icons/icon-512.png",
            "tintColor": TINT,
            "category": "entertainment",
            "versions": versions,
            # what the ipa declares (mac/ios.sh): altstore checks these against the app it installs
            "appPermissions": {
                "entitlements": [],
                "privacy": {"NSLocalNetworkUsageDescription": "Plays from media servers and addons on your network."},
            },
        }],
        "news": [],
    }
    shots = screenshots(raw_base)
    if shots:
        source["apps"][0]["screenshots"] = shots
    with open(a.out, "w") as f:
        json.dump(source, f, indent=2, ensure_ascii=False)
        f.write("\n")
    print(f"{a.out}: {len(versions)} versions, newest {versions[0]['version']}")


if __name__ == "__main__":
    main()
