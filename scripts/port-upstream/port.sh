#!/bin/bash
# Brings upstream commits into Drift with Drift's names.
#   scripts/port-upstream/port.sh <commit>...
# For each commit: Drift's tree before and after it is renamed the way Drift was made
# (rename.py), and that pair is cherry-picked onto the current branch, so git merges three
# ways and only stops where Drift changed the same lines. Needs the upstream remote
# (git remote add upstream https://github.com/VictorKildahl/cra.git; git fetch upstream).
# Stops at a conflict: resolve it, `git cherry-pick --continue`, then run the rest again.
set -euo pipefail
cd "$(dirname "$0")/../.."
REPO="$PWD"
W="${DRIFT_PORT_WORKTREE:-$REPO/.build/port-upstream}"
[ -d "$W" ] || { git worktree prune; git worktree add -q --detach "$W" HEAD; }
renamed_tree() {
  git -C "$W" checkout -q --detach -f "$1"
  git -C "$W" clean -qfdx
  python3 -I "$REPO/scripts/port-upstream/rename.py" "$W" >/dev/null
  git -C "$W" add -A
  git -C "$W" write-tree
}
for c in "$@"; do
  echo "== $(git log -1 --format='%h %s' "$c")"
  base=$(git commit-tree "$(renamed_tree "$c^")" -m "Upstream $c^, renamed")
  msg="$(git log -1 --format=%B "$c" | python3 -I "$REPO/scripts/port-upstream/rename.py" --text)

Ported from upstream $c (github.com/VictorKildahl/cra)."
  pick=$(GIT_AUTHOR_NAME="$(git log -1 --format=%an "$c")" GIT_AUTHOR_EMAIL="$(git log -1 --format=%ae "$c")" \
         GIT_AUTHOR_DATE="$(git log -1 --format=%aI "$c")" git commit-tree "$(renamed_tree "$c")" -p "$base" -m "$msg")
  git cherry-pick --allow-empty "$pick" >/dev/null || { echo "CONFLICT porting $c"; git status --short | grep -E '^(UU|AA|DU|UD|AU|UA|DD) ' ; exit 1; }
done
