#!/usr/bin/env bash
# Choose which commit of the firmware repo to publish.
#
# docs-current is main plus docs fixes that shouldn't wait for a release. It is
# published only while it has everything main has. After a release main is
# ahead, so main is published until docs-current is started again from main.
#
# Writes ref, sha and missed to $GITHUB_OUTPUT. missed lists the docs-current
# fixes that main doesn't have when main is chosen: the live site loses them.
# Needs SOURCE_REPO and GH_TOKEN. REF publishes one branch by name instead.
set -euo pipefail

api() { gh api "repos/$SOURCE_REPO/$1" --jq "$2"; }
# Sets has to yes when $2 has every commit $1 has. Not a true or false return:
# inside an if, a failed GitHub call would pass for "no".
contains() {
  local status
  status=$(api "compare/$1...$2?per_page=1" .status)
  has=no
  case $status in ahead | identical) has=yes ;; esac
}

ref=${REF:-}
missed=
if [ -n "$ref" ]; then
  if [ "$ref" != main ] && [ "$ref" != docs-current ]; then
    echo "::warning::Publishing the firmware repo's $ref branch, so the live docs describe it until the next scheduled run."
  fi
else
  ref=main
  # An absent branch is an empty list here, so any error still stops the run.
  found=$(api git/matching-refs/heads/docs-current '[.[] | select(.ref == "refs/heads/docs-current")] | length')
  if [ "$found" = 1 ]; then
    main=$(api commits/main .sha)
    contains "$main" docs-current
    if [ "$has" = yes ]; then
      ref=docs-current
    else
      # Each fix names the dev commit it was copied from (git cherry-pick -x).
      commits=$(api "compare/$main...docs-current" '.commits[] | select(.parents | length == 1)
        | [.sha[:8], ((.commit.message | capture("cherry picked from commit (?<s>[0-9a-f]{40})") | .s) // "none"),
           (.commit.message | split("\n")[0])] | join(" ")')
      while read -r sha source title; do
        [ -n "$sha" ] || continue
        has=no
        [ "$source" = none ] || contains "$source" "$main"
        [ "$has" = yes ] || missed+="$sha $title; "
      done <<< "$commits"
    fi
  fi
fi

sha=$(api "commits/$ref" .sha)
echo "Chose $ref at $sha${missed:+, without: $missed}"
{
  echo "ref=$ref"
  echo "sha=$sha"
  echo "missed=$missed"
} >> "$GITHUB_OUTPUT"
