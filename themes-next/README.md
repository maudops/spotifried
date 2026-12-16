# themes-next: themes for the style engine

The default theme and the three new ones designed for the style engine (`docs/style-engine-plan.md`). They are
**not wired into the app**: there is no engine yet. Each folder is a theme package as the plan specifies:
`theme.json`, `styles.css` plus any per-screen files, `assets/` with a README of sources and licences, and
`mockup/index.html` (static drawings of Home, the player and lyrics; the mock-up is never part of the package).
`index.html` shows them all on one page.

| Theme | In a line | Proves | Phase |
|---|---|---|---|
| [Apple Music](liquid-glass/) | the default (Liquid Glass until 0.97.0): big covers, red accent, lists over Library, a moving player; drawn by `Redesigned/Kit/SGRApple.h`'s parts | components, palette, backgrounds, `@supports` | 4 |
| [Lucid](lucid/) | the song's colours drifting behind every page, big round type, a now playing bar that fills | clear glass, states and transitions, shelf order and size, grids | 5 |
| [Amp '97](winamp/) | a late-90s desktop player skin (the owner's "Winamp") | a bundled font, per-screen files, bevels, a new component | 8 |
| [Terminal](terminal/) | an ssh session on a CRT: folders, `$ ls` headings, an ASCII progress bar, no pictures | hiding images, lists for grids, new components | 8 |

Check them: `python3 harness/style-engine/lint.py themes-next/* --summary` (all have 0 errors). Redraw the
mock-ups: `python3 harness/style-engine/mockups.py`.
