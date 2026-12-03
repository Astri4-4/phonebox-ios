#!/usr/bin/env python3
"""Writes the SideStore / AltStore source (AltStore source format) for a release IPA.

    python3 scripts/make-source.py <ipa> <owner/repo> <tag> <changelog.md> <out.json>

Everything about the app (bundle id, versions, minimum iOS, privacy strings) is read from the IPA's Info.plist, so
the source can't drift from the build. Download URLs point at the release's assets; the source itself is served as
https://github.com/<owner/repo>/releases/latest/download/source.json, so adding that URL to SideStore once is enough.
"""
import datetime
import json
import os
import plistlib
import re
import sys
import zipfile


def info_plist(ipa):
    with zipfile.ZipFile(ipa) as z:
        name = next(n for n in z.namelist() if re.fullmatch(r"Payload/[^/]+\.app/Info\.plist", n))
        return plistlib.loads(z.read(name))


def release_notes(changelog, version):
    text = open(changelog, encoding="utf-8").read()
    m = re.search(r"^## \[?" + re.escape(version) + r"\]?[^\n]*\n(.*?)(?=^## |\Z)", text, re.S | re.M)
    return m.group(1).strip() if m else ""


def build(ipa, repo, tag, changelog):
    info = info_plist(ipa)
    version = info["CFBundleShortVersionString"]
    assets = f"https://github.com/{repo}/releases/download/{tag}"
    latest = f"https://github.com/{repo}/releases/latest/download"
    privacy = {k: v for k, v in sorted(info.items()) if k.startswith("NS") and k.endswith("UsageDescription")}
    return {
        "name": "PhoneBox for iOS",
        "identifier": info["CFBundleIdentifier"] + ".source",
        "subtitle": "A desk panel for your computer.",
        "sourceURL": f"{latest}/source.json",
        "iconURL": f"{latest}/icon.png",
        "website": f"https://github.com/{repo}",
        "tintColor": "#FF9E3D",
        "apps": [{
            "name": info.get("CFBundleDisplayName", "PhoneBox"),
            "bundleIdentifier": info["CFBundleIdentifier"],
            "developerName": "PhoneBox for iOS contributors",
            "subtitle": "PC stats, AI sessions, music and touch controls on your iPhone.",
            "localizedDescription": (
                "PhoneBox turns an iPhone or iPad into a desk panel for your computer: PC stats, AI coding "
                "sessions, music and touch controls over Wi-Fi, Tailscale or USB. Pair it with the PhoneBox "
                "desktop agent (https://github.com/ersinkoc/phonebox)."
            ),
            "iconURL": f"{latest}/icon.png",
            "tintColor": "#FF9E3D",
            "category": "utilities",
            "versions": [{
                "version": version,
                "buildVersion": info["CFBundleVersion"],
                "date": datetime.date.today().isoformat(),
                "localizedDescription": release_notes(changelog, version) or f"PhoneBox {version}",
                "downloadURL": f"{assets}/{os.path.basename(ipa)}",
                "size": os.path.getsize(ipa),
                "minOSVersion": info["MinimumOSVersion"],
            }],
            "appPermissions": {"entitlements": [], "privacy": privacy},
        }],
        "news": [],
    }


if __name__ == "__main__":
    if len(sys.argv) != 6:
        sys.exit(__doc__)
    ipa, repo, tag, changelog, out = sys.argv[1:]
    source = build(ipa, repo, tag, changelog)
    v = source["apps"][0]["versions"][0]
    assert v["version"] and v["buildVersion"] and v["minOSVersion"] and v["size"] > 0, v
    with open(out, "w", encoding="utf-8") as f:
        json.dump(source, f, indent=2, ensure_ascii=False)
        f.write("\n")
    print(f"{out}: {source['apps'][0]['bundleIdentifier']} {v['version']} ({v['buildVersion']}) -> {v['downloadURL']}")
