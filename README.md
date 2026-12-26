# Game Day Scoreboard docs, publisher

This repo publishes [docs.gameday-scoreboard.com](https://docs.gameday-scoreboard.com/) with GitHub Pages. It holds no pages of its own.

The pages live in the firmware repo, [gameday-scoreboard/gameday-scoreboard](https://github.com/gameday-scoreboard/gameday-scoreboard), under `docs/wiki`, next to the code they describe. To fix or add a page, open a pull request there; its README explains the layout.

The Publish workflow here runs every 15 minutes, builds the site when the pages have moved since the last publish, and deploys it. Run it by hand from the Actions tab to publish right away.

It publishes one of two branches of the firmware repo:

- `docs-current`: `main` plus docs fixes that shouldn't wait for a release. Used while it has everything `main` has.
- `main`: what the last release brought. Used after a release, until `docs-current` is started again from `main`.

If a release goes out without a fix that was live from `docs-current`, the run publishes the release and then fails, naming the fix.
