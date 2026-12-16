# Lucid

**Mood.** A lucid dream in colour. The glass is clear and the song's colours bend through it. Everything is soft and
round (SF Rounded, capsules, 28 pt corners). Home is rebuilt around big covers. Every touch answers with a quick
fade.

**Screens.** On Home, the shelves are reordered (what is made for you first), the cards are drawn large, and the
shortcuts are three round columns. Search has round category cards. Library is a two-column grid of round covers.
The player has the Colours background and a 36 pt cover. Lyrics are rounded and left-aligned, with a larger sung
line. The tab bar, field and bar are clear glass.

**Exercises.** `-sg-material: glass-clear` with a blur fallback (`@supports glass`), the accent following the song
(`--accent: song`), states (`:pressed`, `:selected`, `:playing`) with `transition`, one `font-family` across the
app through `Label`, `-sg-shelf-order` and `-sg-shelf-style: large`, and `grid-template-columns` with `gap` and
`height` on two grids.

**Depends on.** Phase 5 (layout). Clear glass needs iOS 26; below it the frost fallback applies.

**Unsupported ideas, left out.**
- A ring on the Home card that is playing: no `:playing` on HomeCard (no play indicator in its tree).
- Cards that tilt with the phone: `transform` is not feasible (Spotify owns its views' transforms).
- A colour gradient running through the text: text fills are a single colour.

**Assets.** None (`assets/README.md`). **Mock-up.** `mockup/index.html`.
