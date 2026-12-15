# UpdateLog

**Instructions for agents:** this is a simple logbook of all changes to brett.
- After every task, add **one new entry at the top** (below these instructions): a heading `## Brett—<date and time>` in ISO 8601 (`YYYY-MM-DDThh:mm±hh:mm`, local time), then a few very short bullet points of what changed. Mention the commit hash if known.
- **Do not edit or delete previous entries.** Newest at the top.
- Keep it short: what changed, not how. Details belong in CLAUDE.md and the code.

---

## Brett—2026-12-15T02:18+01:00
- Collapsed panels are folder-like tabs (rounded corners), stacked in one column at the right edge.
- Panels can be 50 pt slimmer (min 150 pt).
- Properties panel in sections: name · Transform (X, Y, W, H, editable, undoable) · Appearance · Align (same actions as the align bar).
- CLAUDE.md: next step Character/Paragraph for text; idea: units and math in number fields. 57 tests.

## Brett—2026-12-15T01:40+01:00
- New **Properties panel** (⌘I): type and name of the selection; fill, stroke, stroke width, arrowhead.
- Several items selected: a change applies to all of them as one undo step; differing values show "Mixed".
- Floating style bar removed (its settings live in the Properties panel); align bar stays.
- Panels can be rearranged: right-click a panel title or tab → Move Left / Move Right / Reset Panel Order. Default order: Properties | History | Layers; all start collapsed.
- Canvas letter shortcuts (V, H, T …) no longer fire while typing in a text field.
- CLAUDE.md: Properties done, next step X/Y/W/H fields, panel order, History bug marked "probably fixed".
- New file `UpdateLog.md` (this log). 54 tests.

## Brett—2026-12-14T18:32+01:00 (df0fdb4)
- Panels collapse to a narrow tab with their vertical name, animated; History and Layers start collapsed.
- History: newest step at the top; rows identified by step ID (fixes dimmed "Move" rows).
- Fixed: a drag cancelled by a double-click left the next move unrecorded.
- Native tooltips for truncated Layers/History rows; text layer names show the full text.
- No icon buttons in panels/toolbar (custom icons later). Debug-only `[History]` console log.
- CLAUDE.md: notes and a to-do list at the bottom.

## Brett—2026-12-14T17:50+01:00 (c4a694f)
- Whole UI switched to English (German comes later as a language option).
- New History panel (⌘Y): one line per step, click to jump, undone steps dimmed.
- Own undo history (`UndoHistory`) instead of Apple's UndoManager.
- Resizable sidebars (200–500 pt, width remembered). Layers on ⌘L.

## Brett—2026-12-14T16:34+01:00 (1baa87a)
- CLAUDE.md edited.

## Brett—2026-12-14T16:28+01:00 (20e9ef2)
- CLAUDE.md: Undo/Redo section, planned History and Properties panels.

## Brett—2026-12-08T12:44+01:00 (058ed07)
- Undo/redo finished: style changes merge (0.6 s), typing is one step, Edit menu shows step names.

## Brett—2026-12-08T11:05+01:00 (273fd56)
- Undo steps defined for all actions (move, resize, draw, align, layers, groups …), with unit tests.

## Brett—2026-12-08T10:28+01:00 (14a8e20)
- Undo groundwork: `DocumentChange` (before/after records), unit test target `brettTests`.

## Brett—2026-12-08T07:24+01:00 (cb7605c)
- CLAUDE.md updated (file layout, file dialog rule, undo decisions).

## Brett—2026-12-08T07:17+01:00 (2ebc05c)
- Fixed: floating row in the Layers panel was far from the cursor while dragging.

## Brett—2026-12-08T06:56+01:00 (561b7ed)
- Image file dialog no longer blocks the app (`panel.begin`).

## Brett—2026-12-08T06:46+01:00 (1301d38)
- Split the big canvas file into several files; fixed English/German mix in code.

## Brett—2026-12-08T05:49+01:00 (dfeef39)
- Added CLAUDE.md (project briefing for agents).

## Brett—2026-12-08T05:31+01:00 (250f10c)
- Initial commit: canvas prototype.
