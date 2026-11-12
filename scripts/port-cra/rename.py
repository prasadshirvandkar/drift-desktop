#!/usr/bin/env python3 -I
"""Renames Cra to Drift in a checkout of Cra's code, the way Drift was made from it.

    rename.py <dir> [--dry]     rewrite the files and rename the paths under <dir>
    rename.py --text            rewrite stdin to stdout (commit messages)

- Paths: a file or folder whose name has Cra/cra as a word part (CraCore, cra-mark.svg).
- Text: names and words, never inside other words (Crash, Crawl, crate stay).
- Identifiers: dk.kildahl.cra -> dev.drift.native, cra:// -> drift://, CRA_ -> DRIFT_,
  crabrowser.app -> Drift's repository, "Cra Safe Storage" -> "DriftSafeStorage" (the
  Keychain item fetch-cef.sh renames in the framework).
- Kept: credit to Cra (links to VictorKildahl/cra, LICENSE), and the names Cra's prebuilt
  CEF knows (its patches in scripts/cef-patches are compiled into it).
"""
import os, re, sys

SKIP_DIRS = {'.git', 'vendor', '.build', 'build', 'node_modules', 'cef-patches'}
TEXT_EXT = {'.swift', '.h', '.m', '.mm', '.c', '.cc', '.cpp', '.sh', '.py', '.md', '.json', '.plist',
            '.entitlements', '.txt', '.yml', '.yaml', '.html', '.css', '.js', '.svg', '.strings',
            '.xcconfig', '.cmake', '.scenario', '.sdef', '.mjs', '.ts', ''}
KEEP_FILES = {'LICENSE', 'fetch-cef.sh', '.git'}

RULES = [
    (re.compile(r'Cra Safe Storage'), 'DriftSafeStorage'),
    (re.compile(r'dk\.kildahl\.cra'), 'dev.drift.native'),
    (re.compile(r'https?://crabrowser\.app[^\s)"\'>]*'), 'https://github.com/prasadshirvandkar/drift-desktop'),
    (re.compile(r'crabrowser\.app'), 'github.com/prasadshirvandkar/drift-desktop'),
    (re.compile(r'\bcra://'), 'drift://'),
    (re.compile(r'\bCRA_'), 'DRIFT_'),
    (re.compile(r'\bCRA\b'), 'DRIFT'),
    (re.compile(r'\bCra(?=[A-Z0-9_]|[^A-Za-z]|$)'), 'Drift'),
    (re.compile(r'(?<=[a-z])Cra(?=[A-Z0-9_]|[^A-Za-z]|$)'), 'Drift'),
    (re.compile(r'\bcra(?=[^A-Za-z]|$)'), 'drift'),
]
# Shielded from the rules: upstream credit, and names compiled into Cra's CEF.
SHIELD = re.compile(r'VictorKildahl/cra'
                    r'|Cra\.(?:activate|audible|discard|getFreezingState|load|setFreezingVote)\b'
                    r'|"Cra\."'
                    r'|cra-freezing-vote|cra-load-extension-profiles|kCraFreezingVoteKey'
                    r'|CraSidePanelRequest|SetCraSidePanelHandler|cra\.fingerprinting_protection')


def rewrite(text):
    marks = {}
    def shield(m):
        k = '\x00%d\x00' % len(marks)
        marks[k] = m.group(0)
        return k
    text = SHIELD.sub(shield, text)
    for rx, rep in RULES:
        text = rx.sub(rep, text)
    for k, v in marks.items():
        text = text.replace(k, v)
    return text


def rename_name(name):
    new = re.sub(r'(?<![A-Za-z])Cra(?=[A-Z0-9_]|[^A-Za-z]|$)', 'Drift', name)
    return re.sub(r'(?<![A-Za-z])cra(?=[^A-Za-z]|$)', 'drift', new)


def walk(root):
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = [d for d in dirnames if d not in SKIP_DIRS]
        yield dirpath, dirnames, filenames


def main():
    if '--text' in sys.argv:
        sys.stdout.write(rewrite(sys.stdin.read()))
        return
    root, dry = sys.argv[1], '--dry' in sys.argv
    changed = 0
    for dirpath, _, filenames in walk(root):
        for f in filenames:
            p = os.path.join(dirpath, f)
            if f in KEEP_FILES or os.path.islink(p) or os.path.splitext(f)[1].lower() not in TEXT_EXT:
                continue
            try:
                old = open(p, encoding='utf-8').read()
            except (UnicodeDecodeError, OSError):
                continue
            new = rewrite(old)
            if new != old:
                changed += 1
                if not dry:
                    open(p, 'w', encoding='utf-8').write(new)
    renames = [(os.path.join(d, n), os.path.join(d, rename_name(n)))
               for d, dirs, files in walk(root) for n in dirs + files if rename_name(n) != n]
    renames.sort(key=lambda x: -x[0].count(os.sep))
    for a, b in renames:
        if not dry:
            os.rename(a, b)
    print(f'{changed} files rewritten, {len(renames)} paths renamed' + (' (dry run)' if dry else ''))


if __name__ == '__main__':
    main()
