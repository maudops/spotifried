# Themes

The in-app gallery (Mod Settings > Appearance > Theme > Gallery) reads `index.json` here, raw from GitHub
(`https://raw.githubusercontent.com/maudops/spotifried/spotifried/themes/index.json`), or from any address set under
Gallery address. Each entry names a theme file next to the index and carries its colours for the swatch.

A theme file is `spotifriedTheme` 2 (format 1, colours and settings only, still reads):

- `colors`: background, surface, surfaceRaised, textSecondary, destructive, accent (`#RRGGBB`, or `spotify`)
- `settings`: fonts, backgrounds, glass and wallpaper settings (`SGRThemeCarriedKeys`)
- `layout`: `shape` (rounded, square, circle, wide), `homeColumns` (0-3), `libraryColumns` (0, 2-5), `density`
  (comfortable, compact, roomy), and optionally `homeOrder` / `homeHidden` (Arrange Home's section keys)
- `lyrics`: the lyrics' look and `spotifyglass.redesign.lyricsLayout.*` keys
- `wallpaper`: a base64 JPEG, at most 500 KB

To add one: export it from the Theme page, put the file here and add an entry to `index.json`.
