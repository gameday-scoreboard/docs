#!/usr/bin/env bash
# Choose what to publish from the firmware repo, and keep early fixes live.
#
# docs-current is main plus docs fixes that shouldn't wait for a release. It is
# published while it has everything main has. When main is ahead (a release, or
# a page merged straight into main), main is published, and each docs-current
# fix that main doesn't have is copied on top of it for the build, so a fix
# that was live stays live. A fix that no longer applies can't be kept: the
# site says which in /version.txt, and every run fails until it is sorted out.
# A fix main already has, as the same change or as pages that come out the
# same as docs-current's, isn't one of those.
#
#   pick.sh choose <git dir>    A bare clone of the firmware repo (commits are
#                               enough). Writes ref, sha, version and keep to
#                               $GITHUB_OUTPUT. REF publishes one branch by name.
#   pick.sh compare             Is $VERSION live already? Reads $LIVE, the text
#                               of the site's /version.txt. Writes go and missing.
#   pick.sh keep <file> <version> [<commit>...]
#                               In a full checkout of the chosen commit: copies
#                               each commit on top, and writes version.txt to
#                               <file>. Writes dropped to $GITHUB_OUTPUT.
#   pick.sh --selftest
set -euo pipefail

BRANCH=docs-current
out() { echo "$1" >> "${GITHUB_OUTPUT:-/dev/null}"; }
# The commit on dev a fix was copied from (git cherry-pick -x), or nothing.
source_of() { git log -1 --format=%B "$1" | sed -nE 's/^\(cherry picked from commit ([0-9a-f]{40})\)$/\1/p' | tail -n1; }
title() { git log -1 --abbrev=8 --format='%h %s' "$1"; }

choose() {
  export GIT_DIR=$1
  local ref=${REF:-} keep="" names="" fixes sha source version
  # Any failure to read the clone stops here, before an absent branch could be
  # taken for "no early fixes".
  git rev-parse --verify -q refs/heads/main > /dev/null || { echo "::error::No main branch in $GIT_DIR."; return 1; }
  if [ -n "$ref" ]; then
    if [ "$ref" != main ] && [ "$ref" != "$BRANCH" ]; then
      echo "::warning::Publishing the firmware repo's $ref branch, so the live docs describe it until the next scheduled run."
    fi
  elif ! git rev-parse --verify -q "refs/heads/$BRANCH" > /dev/null; then
    ref=main
  elif git merge-base --is-ancestor refs/heads/main "refs/heads/$BRANCH"; then
    ref=$BRANCH
  else
    ref=main
    # Listed before the loop: a list git couldn't make must stop the run, and
    # a command inside "for ... in" that fails only leaves the loop empty.
    fixes=$(git rev-list --no-merges --reverse "refs/heads/main..refs/heads/$BRANCH")
    for sha in $fixes; do
      source=$(source_of "$sha")
      # A source this clone doesn't have isn't in main either.
      if [ -n "$source" ] && git merge-base --is-ancestor "$source" refs/heads/main 2> /dev/null; then continue; fi
      keep+="$sha "
      names+="$(title "$sha"); "
    done
  fi
  sha=$(git rev-parse --verify "refs/heads/$ref^{commit}")
  version=$sha
  if [ -n "$keep" ]; then
    # Moves when either branch does, so a new fix or a new main is a new build.
    version="$sha+$(git rev-parse "refs/heads/$BRANCH")"
    echo "::notice::$BRANCH is behind main. Publishing main with these fixes from it on top: $names"
  fi
  echo "Chose $ref at $sha"
  out "ref=$ref"
  out "sha=$sha"
  out "version=$version"
  out "keep=${keep% }"
}

compare() {
  local live_version missing go=true
  live_version=${LIVE:-none}
  live_version=${live_version%%$'\n'*}
  missing=$(printf '%s\n' "${LIVE:-}" | sed -n 's/^missing: //p' | paste -sd '|' | sed 's/|/; /g')
  echo "Chosen is $VERSION, live is $live_version"
  if [ "${FORCE:-false}" != true ] && [ "$live_version" = "$VERSION" ]; then
    echo "Up to date, nothing to publish."
    go=false
  fi
  out "go=$go"
  out "missing=$missing"
}

keep() {
  local file=$1 version=$2 dropped="" clash="" sha when main tip="" said path same
  shift 2
  # Nothing is pushed: the commits exist so each page's Last updated date is
  # its fix's date. The committer and date are fixed so a rebuild is the same.
  export GIT_COMMITTER_NAME="docs publisher" GIT_COMMITTER_EMAIL="docs@gameday-scoreboard.com"
  echo "$version" > "$file"
  main=$(git rev-parse HEAD)
  # With fixes to keep, the version is <main>+<the docs-current commit>.
  case $version in *+*) tip=${version#*+} ;; esac
  said=$(mktemp)
  for sha in "$@"; do
    git cat-file -e "$sha^{commit}" 2> /dev/null || git fetch -q --no-tags origin "$BRANCH"
    when=$(git log -1 --format=%cI "$sha")
    if GIT_COMMITTER_DATE=$when git cherry-pick "$sha" > "$said" 2>&1; then
      echo "Kept $(title "$sha")"
    elif ! git rev-parse -q --verify CHERRY_PICK_HEAD > /dev/null; then
      # git stopped before it tried the change (a file in the way, an index it
      # can't write), so nothing says whether main has this fix. Stop the
      # build: the live site stays as it is and the run is red.
      cat "$said"
      rm -f "$said"
      echo "::error::Couldn't copy this docs fix on top of main: $(title "$sha")"
      return 1
    elif [ -z "$(git diff --name-only --diff-filter=U)" ] && git diff --cached --quiet; then
      # Nothing left to apply: main has the same change under another commit.
      git cherry-pick --skip
      echo "Already in main: $(title "$sha")"
    else
      git cherry-pick --abort
      # main made this same change under another commit, then changed those
      # lines again.
      if [ "$(git cherry "$main" "$sha" "$sha^" | cut -c1)" = - ]; then
        echo "Already in main, which has changed it since: $(title "$sha")"
      else
        clash+="$sha "
      fi
    fi
  done
  # A fix that didn't apply is only missing when the build lacks something
  # docs-current has. Two fixes to the same lines that main has as one change:
  # the first doesn't apply, and its pages still come out the same.
  for sha in $clash; do
    same=no
    if [ -n "$tip" ]; then
      git cat-file -e "$tip^{commit}" 2> /dev/null || git fetch -q --no-tags origin "$BRANCH"
      same=yes
      git diff-tree --no-commit-id --name-only -r -z "$sha" > "$said"
      while IFS= read -r -d '' path; do
        # A page the fix left in place and docs-current has since renamed or
        # removed: git carries main's text to the new name, so the old name is
        # gone from both and matches without the fix being anywhere.
        if git cat-file -e "$sha:$path" 2> /dev/null && ! git cat-file -e "$tip:$path" 2> /dev/null; then same=no; fi
        git diff --quiet HEAD "$tip" -- ":(literal)$path" || same=no
      done < "$said"
    fi
    if [ "$same" = yes ]; then
      echo "Already in the build, its pages match $BRANCH: $(title "$sha")"
    else
      echo "::error::Doesn't apply on top of main any more: $(title "$sha")"
      echo "missing: $(title "$sha")" >> "$file"
      dropped+="$(title "$sha"); "
    fi
  done
  rm -f "$said"
  out "dropped=$dropped"
}

selftest() {
  local bad=0 self day="2026-12-25T21:05:47-06:00"
  self=$(realpath "$0")
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  # Every commit made here is dated $day. keep runs without these, as it does
  # in a build, so a fix it copies has that date only if keep gave it.
  export GIT_AUTHOR_DATE=$day GIT_COMMITTER_DATE=$day
  unset REF GITHUB_OUTPUT
  as_build() { env -u GIT_AUTHOR_DATE -u GIT_COMMITTER_DATE "$@"; }

  # commit <file> <text> <message>
  commit() { mkdir -p "$(dirname "$1")"; printf '%s\n' "$2" > "$1"; git add -A; git commit -qm "$3"; }
  # A firmware repo: main, a fix to setup.md and a new page week.md on dev,
  # and docs-current with both copied over. Each case changes main after it.
  origin() {
    rm -rf "$tmp/origin" "$tmp/bare" "$tmp/run"
    git init -q -b main "$tmp/origin"
    cd "$tmp/origin"
    commit docs/wiki/setup.md "setup, old" "Release"
    git checkout -qb dev
    commit docs/wiki/setup.md "setup, fixed" "Fix the setup page"
    commit docs/wiki/week.md "first week" "Add the first week page"
    git checkout -qb "$BRANCH" main
    git cherry-pick -x dev~1 dev > /dev/null
  }
  # run <what> <ref wanted> <fixes to keep> <page=text wanted, ...> <text a missing line has, or ->
  run() {
    local what=$1 ref=$2 count=$3 pages=$4 drop=$5 code=0 got keep version main chosen page text ok=yes why=""
    git clone -q --bare "$tmp/origin" "$tmp/bare"
    : > "$tmp/out"
    got=$(GITHUB_OUTPUT="$tmp/out" bash "$self" choose "$tmp/bare" 2>&1) || code=$?
    keep=$(sed -n 's/^keep=//p' "$tmp/out")
    version=$(sed -n 's/^version=//p' "$tmp/out")
    main=$(git -C "$tmp/origin" rev-parse main)
    [ "$code" = 0 ] || { ok=no; why+=" choose exited $code;"; }
    [ "$(sed -n 's/^ref=//p' "$tmp/out")" = "$ref" ] || { ok=no; why+=" ref;"; }
    [ "$(wc -w <<< "$keep")" = "$count" ] || { ok=no; why+=" keeps $(wc -w <<< "$keep");"; }
    # The version names main alone only when the build is main alone.
    if [ "$ref" = main ] && [ "$count" = 0 ]; then [ "$version" = "$main" ] || { ok=no; why+=" version;"; }
    else [ "$version" != "$main" ] || { ok=no; why+=" version is main's;"; }; fi
    git clone -q "$tmp/origin" "$tmp/run"
    : > "$tmp/out"
    chosen=$(git -C "$tmp/bare" rev-parse "$ref")
    # shellcheck disable=SC2086
    got+=$(cd "$tmp/run" && git checkout -q "$chosen" &&
      GITHUB_OUTPUT="$tmp/out" as_build bash "$self" keep "$tmp/version.txt" "$version" $keep 2>&1) || { ok=no; why+=" keep failed;"; }
    # A page's Last updated line is its last commit's date: a fix copied on
    # top keeps its own, not the time of the build.
    [ -z "$(git -C "$tmp/run" log --format=%cI "$chosen..HEAD" | grep -vx "$day")" ] || { ok=no; why+=" a copied fix is dated by the build;"; }
    for page in $pages; do
      text=$(cat "$tmp/run/docs/wiki/${page%%=*}.md" 2> /dev/null || echo absent)
      [ "$text" = "$(tr _ ' ' <<< "${page#*=}")" ] || { ok=no; why+=" ${page%%=*} says '$text';"; }
    done
    [ "$(head -n1 "$tmp/version.txt")" = "$version" ] || { ok=no; why+=" stamp;"; }
    if [ "$drop" = - ]; then
      grep -q '^missing: ' "$tmp/version.txt" && { ok=no; why+=" a fix is marked missing;"; }
    else
      grep -q "^missing: [0-9a-f]\{8\} $drop\$" "$tmp/version.txt" || { ok=no; why+=" no missing line;"; }
      grep -q "^dropped=[0-9a-f]\{8\} $drop; \$" "$tmp/out" || { ok=no; why+=" dropped output;"; }
    fi
    [ -z "$(git -C "$tmp/run" status --porcelain)" ] || { ok=no; why+=" checkout left dirty;"; }
    # The live site then answers the next run: up to date, and what is missing.
    : > "$tmp/out"
    LIVE=$(cat "$tmp/version.txt") VERSION=$version GITHUB_OUTPUT="$tmp/out" bash "$self" compare > /dev/null
    grep -qx 'go=false' "$tmp/out" || { ok=no; why+=" would publish again;"; }
    if [ "$drop" = - ]; then grep -qx 'missing=' "$tmp/out" || { ok=no; why+=" next run would fail;"; }
    else grep -q "^missing=[0-9a-f]\{8\} $drop\$" "$tmp/out" || { ok=no; why+=" next run wouldn't fail;"; }; fi
    if [ "$ok" = yes ]; then echo "ok    $what"; else echo "FAIL  $what:$why"; echo "$got" | sed 's/^/      /'; bad=1; fi
    rm -rf "$tmp/bare" "$tmp/run"
  }

  origin
  run "docs-current has everything main has: it is published" "$BRANCH" 0 "setup=setup,_fixed week=first_week" -

  origin; git checkout -q main; git branch -qD "$BRANCH"
  run "no docs-current: main" main 0 "setup=setup,_old week=absent" -

  origin; git checkout -q main; commit docs/wiki/privacy.md "privacy" "Add the privacy page"
  run "a page merged straight into main: main with both fixes on top" main 2 "setup=setup,_fixed week=first_week privacy=privacy" -

  origin; git checkout -q main; git merge -q --no-ff -m "Release" dev
  run "a release with every fix: main alone" main 0 "setup=setup,_fixed week=first_week" -

  origin; git checkout -q main; git merge -q --no-ff -m "Release" dev~1
  run "a release without one fix: main with that fix on top" main 1 "setup=setup,_fixed week=first_week" -

  origin; git checkout -q main; commit docs/wiki/setup.md "setup, rewritten" "Rewrite the setup page"
  run "a fix that no longer applies: the other is kept, this one is named" main 2 "setup=setup,_rewritten week=first_week" "Fix the setup page"

  origin; git checkout -q main; commit docs/wiki/setup.md "setup, fixed" "The same fix, made on main"
  run "main has the same change under another commit: nothing missing" main 2 "setup=setup,_fixed week=first_week" -

  origin; git checkout -q main; commit docs/wiki/setup.md "setup, fixed" "The same fix, made on main"
  commit docs/wiki/setup.md "setup, fixed and more" "More on the setup page"
  run "main has the same change, then changed it again: nothing missing" main 2 "setup=setup,_fixed_and_more week=first_week" -

  origin; commit docs/wiki/setup.md "setup, fixed twice" "Fix the setup page again"
  git checkout -q main; commit docs/wiki/setup.md "setup, fixed twice" "Both setup fixes as one, made on main"
  run "two fixes to the same lines that main has as one: nothing missing" main 3 "setup=setup,_fixed_twice week=first_week" -

  # git carries main's text to the page's new name, so no page is left at the
  # name the fix touched, in the build or on docs-current.
  origin; git mv docs/wiki/setup.md docs/wiki/install.md; git commit -qm "Rename the setup page"
  git checkout -q main; commit docs/wiki/setup.md "setup, rewritten" "Rewrite the setup page"
  run "a fix that no longer applies to a page docs-current renamed since: named" main 3 "setup=absent install=setup,_rewritten week=first_week" "Fix the setup page"

  # keep doesn't try to tell a renamed page from a removed one, so a fix to a
  # page both branches removed is named too: a red run that wasn't needed,
  # not a fix lost quietly.
  origin; git rm -q docs/wiki/setup.md; git commit -qm "Remove the setup page"
  git checkout -q main; git rm -q docs/wiki/setup.md; git commit -qm "Remove the setup page, on main"
  run "a fix to a page both branches removed since: named" main 3 "setup=absent week=first_week" "Fix the setup page"

  origin; git checkout -q "$BRANCH"; commit docs/wiki/week.md "first week, better" "Fix made on docs-current itself"
  git checkout -q main; git merge -q --no-ff -m "Release" dev
  run "a fix with no source on dev is kept after a release" main 1 "setup=setup,_fixed week=first_week,_better" -

  # One branch by name, a live site that is behind, a run by hand, and a clone that can't be read.
  origin; git clone -q --bare "$tmp/origin" "$tmp/bare"
  check() { if "${@:2}"; then echo "ok    $1"; else echo "FAIL  $1"; bad=1; fi; }
  by_name() { : > "$tmp/out"; REF=dev GITHUB_OUTPUT="$tmp/out" bash "$self" choose "$tmp/bare" > /dev/null && grep -qx "sha=$(git rev-parse dev)" "$tmp/out"; }
  behind() { : > "$tmp/out"; LIVE=$1 VERSION=abc FORCE=$2 GITHUB_OUTPUT="$tmp/out" bash "$self" compare > /dev/null && grep -qx go=true "$tmp/out"; }
  unreadable() { ! GITHUB_OUTPUT="$tmp/out" bash "$self" choose "$tmp/nowhere" > /dev/null 2>&1; }
  # A git that can't list commits, and does everything else.
  mkdir "$tmp/bin"
  printf '#!/bin/sh\n[ "$1" = rev-list ] && exit 1\nexec "%s" "$@"\n' "$(command -v git)" > "$tmp/bin/git"
  chmod +x "$tmp/bin/git"
  unlisted() { : > "$tmp/out"; ! PATH="$tmp/bin:$PATH" GITHUB_OUTPUT="$tmp/out" bash "$self" choose "$tmp/bare" > /dev/null 2>&1 && ! grep -q '^ref=' "$tmp/out"; }
  check "a branch by name is published as it is" by_name
  check "a live site on another version is published again" behind def false
  check "a live site that can't be read is published again" behind none false
  check "a run by hand publishes even when up to date" behind abc true
  check "a clone that can't be read stops the run" unreadable
  git checkout -q main; commit docs/wiki/privacy.md "privacy" "Add the privacy page"
  rm -rf "$tmp/bare"; git clone -q --bare "$tmp/origin" "$tmp/bare"
  check "a list of fixes git can't make stops the run" unlisted

  # git refuses to start a pick over a file that isn't tracked. The build
  # stops and names the fix; it doesn't pass it off as already in main.
  origin; git checkout -q main; commit docs/wiki/privacy.md "privacy" "Add the privacy page"
  rm -rf "$tmp/bare"; git clone -q --bare "$tmp/origin" "$tmp/bare"; git clone -q "$tmp/origin" "$tmp/run"
  blocked() {
    : > "$tmp/out"; GITHUB_OUTPUT="$tmp/out" bash "$self" choose "$tmp/bare" > /dev/null
    cd "$tmp/run"; git checkout -q "$(sed -n 's/^sha=//p' "$tmp/out")"
    echo "in the way" > docs/wiki/week.md
    # shellcheck disable=SC2046
    ! as_build bash "$self" keep "$tmp/version.txt" "$(sed -n 's/^version=//p' "$tmp/out")" $(sed -n 's/^keep=//p' "$tmp/out") > "$tmp/said" 2>&1 &&
      grep -q "Couldn't copy this docs fix on top of main: [0-9a-f]\{8\} Add the first week page\$" "$tmp/said" &&
      ! grep -q "Already in" "$tmp/said"
  }
  check "a fix git can't start copying stops the build and is named" blocked
  return $bad
}

case ${1:-} in
  choose) choose "$2" ;;
  compare) compare ;;
  keep) shift; keep "$@" ;;
  --selftest) selftest ;;
  *) echo "usage: pick.sh choose <git dir> | compare | keep <file> <version> [<commit>...] | --selftest" >&2; exit 2 ;;
esac
