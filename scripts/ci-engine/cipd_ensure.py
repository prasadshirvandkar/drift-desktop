#!/usr/bin/env python3
"""Writes a cipd ensure file for the build tools Chromium's DEPS pins for an Apple-silicon Mac host.

A source tarball leaves out CIPD packages (gclient downloads them into a checkout): tsgo, esbuild,
Python, Node and others. This picks the CIPD deps whose condition names the host (host_os/host_cpu)
and holds on mac-arm64 with a tarball (non_git_source), and skips paths the tarball already has.

    cipd_ensure.py <src> > ensure.txt ; cipd ensure -root <src> -ensure-file ensure.txt
"""
import os
import re
import sys

src = sys.argv[1]
text = open(os.path.join(src, "DEPS")).read()


class Str(str):
    pass


scope = {"Var": lambda name: "{%s}" % name, "Str": Str}
exec(compile(text, "DEPS", "exec"), scope)
deps_vars = dict(scope.get("vars", {}))
env = {k: v for k, v in deps_vars.items() if isinstance(v, bool)}
env.update(host_os="mac", host_cpu="arm64", checkout_mac=True, checkout_arm64=True,
           non_git_source=True, checkout_android=False, checkout_ios=False,
           checkout_linux=False, checkout_win=False, checkout_chromeos=False,
           checkout_fuchsia=False, checkout_x64=False)


def holds(cond):
    try:
        return bool(eval(cond, {"__builtins__": {}}, env))
    except NameError:
        return False


def expand(s):
    return re.sub(r"\{(\w+)\}", lambda m: str(deps_vars.get(m.group(1), m.group(0))), s)


out = ["$ParanoidMode CheckPresence", ""]
for path, dep in scope["deps"].items():
    if not isinstance(dep, dict) or dep.get("dep_type") != "cipd":
        continue
    rel = expand(path[len("src/"):] if path.startswith("src/") else path)
    # Test infrastructure, updaters, Intel builds and runtime downloads: not what the engine builds from.
    if (rel.startswith(("tools/", "chrome/test/", "third_party/updater/", "third_party/enterprise_companion/",
                        "third_party/apache-mac", "third_party/screen-ai/"))
            or "amd64" in rel or "x64" in rel):
        continue
    if os.path.isdir(os.path.join(src, rel)) and os.listdir(os.path.join(src, rel)):
        continue
    picked = []
    for pkg in dep["packages"]:
        conds = [c for c in (dep.get("condition"), pkg.get("condition")) if c]
        # A host tool (its condition names the host, or its package is per platform), or a
        # Mac checkout's own (its condition names checkout_mac).
        wanted = (any("host_" in c or "checkout_mac" in c for c in conds)
                  or "{platform}" in pkg["package"] or "{arch}" in pkg["package"])
        if not wanted or not all(holds(c) for c in conds):
            continue
        name = expand(pkg["package"])
        for token in ("${{platform}}", "${platform}"):
            name = name.replace(token, "mac-arm64")
        for token in ("${{arch}}", "${arch}"):
            name = name.replace(token, "arm64")
        picked.append("%s %s" % (name, expand(pkg["version"])))
    if picked:
        out += ["@Subdir " + rel] + picked + [""]
print("\n".join(out))
