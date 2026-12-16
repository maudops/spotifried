# Terminal

**Mood.** Spotify over ssh. Phosphor green monospace on black, an amber cursor for what is playing. No pictures
anywhere, every grid a list, the now playing bar a shell prompt.

**Screens.** Every main screen. On Home, the shortcuts are one per line and the shelves are lines. Search's
categories are one column. Library is a list. The player has no cover. Lyrics are monospace on the left. The tab
bar is Spotify's own, flat.

**Exercises.** No covers through Cover art's None (`:root { --covers: none }`: small covers go and the words close
up, large ones become plates; Appearance > Layout > Cover art overrides it for this theme), `PlayIndicator` hidden, lists in place of grids (`grid-template-columns: repeat(1, 1fr)` on three grids, `-sg-shelf-style: list`,
`list-rows`), `*` with no surfaces at all, `text-transform: lowercase`, `system-mono` everywhere, a new component
(`terminal-prompt`), and shelves hidden.

**Depends on.** Phase 8 (`terminal-prompt`, `list-rows`, `-sg-shelf-style: list`). Phase 5 gives everything but
those three.

**Unsupported ideas, left out.**
- `ls`-style text in the rows ("drwxr-xr-x", the shelf as a path): generated text is not feasible (`content`).
  The mock-up shows it as the ideal; the engine draws Spotify's own titles in monospace.
- A blinking cursor after the playing title: free animation is not feasible. The prompt component can draw one.
- A CRT scanline overlay: an overlay over every page is a `filter` on content, which is not feasible.

**Assets.** None: `system-mono` is SF Mono, which iOS carries (`assets/README.md`). **Mock-up.** `mockup/index.html`.
