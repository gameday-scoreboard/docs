#!/usr/bin/env bash
# Keep published.txt, the record of what docs.gameday-scoreboard.com has: the
# firmware repo's commit and when it was published. The commit also keeps the
# schedule in .github/workflows/publish.yml on (its top comment says why).
#
#   PUBLISHED=true SHA=<commit> bash record.sh   after a publish
#   PUBLISHED=false SHA=<commit> bash record.sh  nothing new: commits only when
#                                                the last commit is 45 days old
set -euo pipefail

now=$(date -u +%s)
age=$(( (now - $(git log -1 --format=%ct)) / 86400 ))
if [ "$PUBLISHED" = true ]; then
  message="Published the firmware repo's ${SHA:0:8}"
elif [ "$age" -ge 45 ]; then
  message="Still publishing: nothing new for $age days"
else
  echo "Nothing published, and the last commit is $age days old, so there is nothing to record."
  exit 0
fi

printf '%s live, checked %s\n' "$SHA" "$(date -u -d "@$now" +%Y-%m-%dT%H:%M:%SZ)" > published.txt
git config user.name "github-actions[bot]"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
git add published.txt
git commit -q -m "$message"
git push -q origin HEAD:main
echo "$message"
