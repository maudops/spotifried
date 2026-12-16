# Amp '97 (the owner's "Winamp")

**Mood.** A late-90s desktop player skin, after Winamp's. Charcoal panels with a light top edge and a hard dark
shadow. A black LCD with lime pixel text. Capitals in a pixel font, square corners everywhere. A spectrum analyser
in the now playing bar. Home becomes a numbered playlist, and Library a tight grid of small square covers.

**Name.** The folder keeps the owner's name. The theme calls itself "Amp '97": "Winamp" is a trademark, and the
gallery is meant to be public. Nothing of Winamp's is used (skin bitmaps, logo, or the name in the app). Open
decision in the plan.

**Screens.** The tab bar becomes a panel with pixel labels. The now playing bar becomes an LCD with `eq-bars`. On
Home, the shortcuts are one column of LCD rows and the shelves are bevelled panels. Library is four columns with
2 pt gaps. The player has the Visualiser background and a bevelled square cover. Lyrics are pixel capitals on the
left.

**Exercises.** `@font-face` from `assets/`, per-screen files (`home.css`, `library.css`, `player.css`), `*` for
every named element, a bevel from `border` plus one hard `box-shadow`, `text-transform` and `letter-spacing`,
dense grids, `-sg-shelf-hidden`, `visibility: hidden` on tile images, and a new component (`eq-bars`).

**Depends on.** Phase 8 (`eq-bars`). Without it, phase 5 gives everything but the analyser.

**Unsupported ideas, left out.**
- A two-tone bevel (light top-left, dark bottom-right): one border colour per element. The hard shadow stands in for
  the dark side.
- A scrolling (marquee) title in the LCD: Spotify's marquee label scrolls by itself, but its speed and look are not
  style properties.
- Skin bitmaps (window chrome drawn from images): not feasible over Spotify's views, which lay out in code.
- A pixel font in the system's own controls (alerts, share sheets): those are outside Spotify's views.

**Assets.** `Silkscreen-Regular.ttf`, SIL OFL 1.1 (`assets/README.md`). **Mock-up.** `mockup/index.html`.
