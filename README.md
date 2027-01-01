# Game Day Scoreboard docs, publisher

This repo publishes [docs.gameday-scoreboard.com](https://docs.gameday-scoreboard.com/) with GitHub Pages. It holds no pages of its own.

The pages live in the firmware repo, [gameday-scoreboard/gameday-scoreboard](https://github.com/gameday-scoreboard/gameday-scoreboard), under `docs/wiki`, next to the code they describe. To fix or add a page, open a pull request there; its README explains the layout.

The Publish workflow here runs every 15 minutes, builds the site when the pages have moved since the last publish, and deploys it. Run it by hand from the Actions tab to publish right away.

It publishes one of two branches of the firmware repo:

- `docs-current`: `main` plus docs fixes that shouldn't wait for a release. Used while it has everything `main` has.
- `main`: used when it has moved ahead of `docs-current`, after a release or a page merged straight into `main`. Each fix on `docs-current` that `main` doesn't have is copied on top for the build, so a fix that was live stays live.

A fix that no longer applies on top of `main` can't be kept. The run publishes the rest and fails, naming the fix, and so does every run after it until `docs-current` is started again from `main` with that fix. The live site's `/version.txt` names what it was built from and any fix it is without. A fix isn't counted as missing when `main` made the same change itself, or when the pages it touched come out the same as on `docs-current`. If git can't start copying a fix at all, the build stops and the live site stays as it was.

`pick.sh` makes these choices. `bash pick.sh --selftest` runs it against small repos it builds, and the Test workflow runs that on every pull request.
