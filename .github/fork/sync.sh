#!/usr/bin/env bash
# Rebases the fork's patch stack. The Fork sync workflow and people resolving a
# conflict run this same script. See FORK.md.
#
#   .github/fork/sync.sh rebase [vX.Y.Z|main]   default: upstream's latest release
#   .github/fork/sync.sh save-rerere            share the conflict resolutions recorded here
#
# `rebase` works in its own worktree and never pushes. It exits 3 on a conflict and
# leaves the rebase open there.
set -euo pipefail

UPSTREAM_URL="${UPSTREAM_URL:-https://github.com/pingdotgg/t3code}"
PATCHES="fork/patches"
RERERE="fork/rerere"

die() { echo "sync.sh: $*" >&2; exit 1; }

latest_release() {
  local url
  url="$(curl -fsSL --retry 3 -o /dev/null -w '%{url_effective}' "$UPSTREAM_URL/releases/latest")"
  echo "${url##*/}"
}

restore_rerere() {
  # Git records resolutions whenever this directory exists, also for a plain `git rebase --continue`.
  mkdir -p "$common/rr-cache"
  git ls-remote --exit-code --heads origin "refs/heads/$RERERE" >/dev/null || return 0
  git fetch -q --no-tags origin "+refs/heads/$RERERE:refs/remotes/origin/$RERERE"
  local shared entry
  shared="$(mktemp -d)"
  git archive "origin/$RERERE" | tar -x -C "$shared"
  for entry in "$shared"/*/; do
    # Resolutions recorded on this machine win over shared ones.
    if ! compgen -G "$common/rr-cache/$(basename "$entry")/postimage*" >/dev/null; then
      rm -rf "$common/rr-cache/$(basename "$entry")"
      cp -R "${entry%/}" "$common/rr-cache/"
    fi
  done
  rm -rf "$shared"
}

save_rerere() {
  local stage tree parent=() commit entry
  stage="$(mktemp -d)"
  trap "rm -rf '$stage'" EXIT
  restore_rerere
  for entry in "$common"/rr-cache/*/; do
    # A preimage alone is a conflict nobody resolved.
    if compgen -G "${entry}postimage*" >/dev/null; then cp -R "${entry%/}" "$stage/"; fi
  done
  [ -n "$(ls -A "$stage")" ] || die "no recorded resolutions to save"
  export GIT_INDEX_FILE="$stage.index"
  git --work-tree="$stage" add -A -f .
  tree="$(git write-tree)"
  rm -f "$GIT_INDEX_FILE"
  unset GIT_INDEX_FILE
  if git rev-parse -q --verify "origin/$RERERE" >/dev/null; then
    [ "$tree" != "$(git rev-parse "origin/$RERERE^{tree}")" ] || { echo "Already saved."; return; }
    parent=(-p "origin/$RERERE")
  fi
  commit="$(git commit-tree "$tree" ${parent[@]+"${parent[@]}"} -m "Save conflict resolutions")"
  git push origin "$commit:refs/heads/$RERERE"
}

rebasing() { [ -d "$(git rev-parse --git-path rebase-merge)" ]; }

rebase_patches() {
  local target="${1:-}" ref tree
  [ -n "$target" ] || target="$(latest_release)"
  case "$target" in
    main) ref="refs/heads/main" ;;
    v[0-9]*) ref="refs/tags/$target" ;;
    *) die "expected main or a release tag such as v0.1.18, got '$target'" ;;
  esac
  tree="${FORK_PATCHES_DIR:-$(git rev-parse --show-toplevel)-patches}"
  [ ! -e "$tree" ] || die "$tree already exists. Finish the work there, then: git worktree remove '$tree'"

  # The fork's vX.Y.Z tags name its own builds, so upstream's never go into refs/tags.
  git fetch -q --no-tags "$UPSTREAM_URL" "+$ref:refs/fork-sync/target"
  git fetch -q --no-tags origin "+refs/heads/$PATCHES:refs/remotes/origin/$PATCHES"
  restore_rerere
  git worktree add -q --detach "$tree" "origin/$PATCHES"
  cd "$tree"

  local onto rerere=(-c rerere.enabled=true -c rerere.autoupdate=true)
  onto="$(git rev-parse 'refs/fork-sync/target^{commit}')"
  if git merge-base --is-ancestor "$onto" HEAD; then
    echo "$PATCHES is already on $target."
    return
  fi
  git "${rerere[@]}" rebase "$onto" || true
  while rebasing; do
    if [ -n "$(git diff --name-only --diff-filter=U)" ]; then
      echo "Conflict on $target in:"
      git diff --name-only --diff-filter=U
      echo "Resolve it in $tree, then see 'Resolving a conflict' in FORK.md."
      return 3
    fi
    # rerere resolved every file of this commit; an empty result means upstream has it already.
    if git diff --cached --quiet; then
      git "${rerere[@]}" rebase --skip || true
    else
      GIT_EDITOR=true git "${rerere[@]}" rebase --continue || true
    fi
  done
  git merge-base --is-ancestor "$onto" HEAD || die "the rebase onto $target did not finish"
  echo "Rebased $(git rev-list --count "$onto..HEAD") patch(es) onto $target in $tree."
}

main() {
  common="$(git rev-parse --path-format=absolute --git-common-dir)"
  case "${1:-}" in
    rebase) rebase_patches "${2:-}" ;;
    save-rerere) save_rerere ;;
    *) die "usage: sync.sh rebase [vX.Y.Z|main] | save-rerere" ;;
  esac
}

main "$@"
