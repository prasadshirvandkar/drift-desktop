#!/usr/bin/env python3 -I
"""Renames an upstream Arc-style checkout to Drift names for a one-off import.

    rename.py <dir> [--dry]     rewrite the files and rename the paths under <dir>
    rename.py --text            rewrite stdin to stdout (commit messages)

- Paths: a file or folder whose name has a product prefix as a word part.
- Text: names and words, never inside other words (Crash, Crawl, crate stay).
- Identifiers: legacy bundle ids -> dev.drift.native, legacy schemes -> drift://,
  CRA_ -> DRIFT_, legacy website hosts -> Drift's repository, legacy Keychain
  service name -> DriftSafeStorage (the Keychain item fetch-cef.sh renames in
  the framework).
- Kept: MIT copyright notices, and CEF ABI names compiled into the prebuilt
  CEF (patches under scripts/cef-patches).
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
# Shielded from the rules: CEF ABI names compiled into the prebuilt binary.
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


def rename_path(name):
    new = re.sub(r'(?<![A-Za-z])Cra(?=[A-Z0-9_]|[^A-Za-z]|$)', 'Drift', name)
    return re.sub(r'(?<![A-Za-z])cra(?=[^A-Za-z]|$)', 'drift', new)


def walk(root, dry):
    for dirpath, dirnames, filenames in os.walk(root, topdown=False):
        dirnames[:] = [d for d in dirnames if d not in SKIP_DIRS]
        for name in filenames + dirnames:
            path = os.path.join(dirpath, name)
            if name in KEEP_FILES or any(part in SKIP_DIRS for part in path.split(os.sep)):
                continue
            new_name = rename_path(name)
            new_path = os.path.join(dirpath, new_name)
            if os.path.isfile(path) and (os.path.splitext(name)[1] in TEXT_EXT or name in TEXT_EXT):
                try:
                    text = open(path, encoding='utf-8').read()
                except UnicodeDecodeError:
                    text = None
                if text is not None:
                    out = rewrite(text)
                    if out != text and not dry:
                        open(path, 'w', encoding='utf-8').write(out)
            if new_name != name and not dry:
                os.rename(path, new_path)


def main():
    if len(sys.argv) >= 2 and sys.argv[1] == '--text':
        sys.stdout.write(rewrite(sys.stdin.read()))
        return
    if len(sys.argv) < 2:
        sys.exit('usage: rename.py <dir> [--dry] | rename.py --text')
    dry = '--dry' in sys.argv
    walk(sys.argv[1], dry)


if __name__ == '__main__':
    main()
