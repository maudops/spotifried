# Apple Music (the default; Liquid Glass until 0.97.0)

Built to `docs/concepts/theme-settings`: the pages are code (`Redesigned/Kit/SGRApple.h` names the parts), the sheet
holds the colours. What follows is from when it was Liquid Glass.

**Mood.** The redesign exactly as 0.83.0 ships it. This is the theme every Liquid Glass user is moved onto in phase 6,
so it must look the same as today, pixel for pixel where the engine can manage it.

**Screens.** Every screen the redesign changes: the tab bar, the now playing bar, Home, Search, Library,
playlist/album/artist (through the `music-app-hero` component), the player and lyrics. Mod Settings follows the
palette.

**Files.** `styles.css` holds the palette, the components and the glass. `home.css` has the cover behind Home.
`player.css` has the player and lyrics defaults.

**Where today's settings went.** Each setting is a variable or a rule here, and the migration writes only what a
user changed into `user.css`:

| Setting today | In the stylesheet |
|---|---|
| Accent colour, Follows the song | `--accent` (`song` or a colour), `@palette { green }` |
| Theme colours (background, surface, raised, secondary text, destructive) | `@palette` |
| Glass and shape: Corner radius | `--radius-card`; the other radii are written out, as SGRTokens scales them today |
| Glass opacity, tint | `--glass-fill` |
| Hairlines | `--hairline` |
| Glass blur | `backdrop-filter` (0, the default, writes nothing) |
| Background: Song's cover, blur, dim | `HomeView { background; -sg-background-blur; -sg-dim }` |
| Player background style | `Player { -sg-player-background }` |
| Lyrics alignment, unsung, sung size, backing | `LyricsLine { -sg-lyrics-* }` |

**Depends on.** Phase 4. It uses six components (`glass-tab-bar`, `glass-now-playing-bar`, `glass-search-field`,
`redesigned-player`, `karaoke-lyrics`, `music-app-hero`), plus `@palette`, `background: song-cover`, `@supports
glass` and the lyrics properties.

**Not expressed (stays code or a setting).** These stay code inside the components: Home's allow list of sections,
the large-title header, the cover run across each shortcut tile, the curtain the playlist pages come in behind, and
the menu's rows. The tab editor, mini player transition and Sing button are settings, not style.

**Assets.** None (`assets/README.md`). **Mock-up.** `mockup/index.html`.
