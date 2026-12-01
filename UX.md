# Goblin Guide UX guidelines

Blizzard publishes no addon style guide, so these follow the default UI's own
conventions plus what made the first window hard to read (2026-11-30
screenshots). Every new screen follows them.

## Read at a glance
- **Numbers first.** Each tab opens with a row of stat tiles (small grey
  label, large white value), never a paragraph. Two to six tiles.
- **One idea per row.** Row text is short enough not to truncate at the
  default width. Detail, math and caveats go in the hover tooltip.
- **Group repeats.** Five similar items become one row ("Repost 6 undercut
  listings") with the list in the tooltip.
- **Who does it** gets its own column instead of a prefix on every line.

## Legible
- Opaque dark background: nothing from the game shows through.
- Rows use the normal UI font (`GameFontHighlight`), not the small one.
  Small font is for labels, hints and column headers only.
- Row height 22px; alternate rows faintly striped; section headers sit on a
  tinted bar so they can't be mistaken for data.
- The selected tab is unmistakable (gold underline).

## Money
- Text, not coin icons: `19g 82s`, `82s 94c`, `94c`. Drop copper once a value
  is 1g or more. Letters colored gold / silver / copper.
- Right-align every number column.

## Color means one thing
- Green: good / done / profitable. Red: problem (undercut, error, missing).
  Yellow: warning or section title. Grey: secondary text, timestamps, done rows.
- Item names keep their quality color.

## Honest
- Every estimate can explain itself on hover ("Why this?").
- Show data age where it matters (scan time, listings seen, recipes synced).
- Missing data says what to do ("Open the Auctions tab on each character").
