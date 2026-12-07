"""Keeps only uBlock Origin Lite's default filter lists in Drift's bundled copy.

Chromium indexes every declarativeNetRequest ruleset of an extension loaded with --load-extension
on its main thread at each launch, whether enabled or not: uBOL's 56 lists (13 MB) cost ~300 ms of
start-up. The lists uBOL turns on by default stay (uBlock filters, EasyList, EasyPrivacy, Peter
Lowe's, badware, URLhaus: the same protection uBOL ships with); the regional ones, off by default,
go, from the manifest, from the options page's list and from disk.
Usage: python3 -I trim-ublock.py <unpacked uBOL folder>
"""
import json, os, sys

root = sys.argv[1]
mpath = os.path.join(root, "manifest.json")
manifest = json.load(open(mpath, encoding="utf-8"))
rules = manifest["declarative_net_request"]["rule_resources"]
keep = {r["id"] for r in rules if r.get("enabled")}
for r in rules:
    if r["id"] not in keep:
        p = os.path.join(root, r["path"].lstrip("/"))
        if os.path.exists(p):
            os.remove(p)
manifest["declarative_net_request"]["rule_resources"] = [r for r in rules if r["id"] in keep]
json.dump(manifest, open(mpath, "w", encoding="utf-8"), indent=2, ensure_ascii=False)
dpath = os.path.join(root, "rulesets", "ruleset-details.json")
details = json.load(open(dpath, encoding="utf-8"))
json.dump([d for d in details if d["id"] in keep], open(dpath, "w", encoding="utf-8"), ensure_ascii=False)
print("uBOL: kept", len(keep), "of", len(rules), "lists:", ", ".join(sorted(keep)))
