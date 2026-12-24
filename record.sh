#!/usr/bin/env bash
# Keep published.txt, the record of what this repo published last: the
# firmware repo's commit and when. The commit also keeps the schedule in
# .github/workflows/publish.yml on (its top comment says why).
#
#   PUBLISHED=true SHA=<commit> bash record.sh   after a publish
#   PUBLISHED=false bash record.sh               nothing new: commits only when
#                                                the last commit is 45 days old,
#                                                and leaves the published line
set -euo pipefail

now=$(date -u +%s)
stamp=$(date -u -d "@$now" +%Y-%m-%dT%H:%M:%SZ)
age=$(( (now - $(git log -1 --format=%ct)) / 86400 ))
if [ "$PUBLISHED" = true ]; then
  message="Published the firmware repo's ${SHA:0:8}"
  printf '%s published %s\n' "$SHA" "$stamp" > published.txt
elif [ "$age" -ge 45 ]; then
  message="Still checking: nothing published for $age days"
  touch published.txt
  sed -i '/^still checking /d' published.txt
  echo "still checking $stamp" >> published.txt
else
  echo "Nothing published, and the last commit is $age days old, so there is nothing to record."
  exit 0
fi

git config user.name "github-actions[bot]"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
git add published.txt
git commit -q -m "$message"
# main may have moved since the checkout.
for i in 1 2 3; do
  if git push -q origin HEAD:main; then echo "$message"; exit 0; fi
  git pull -q --rebase origin main
done
echo "::error::Could not push published.txt to main"
exit 1
