# CLAUDE.md

Project briefing for AI agents working in this repository. Read this first, keep it up to date.

## About the person you are working with

- Designer, **beginner in Swift/Xcode**, but has time and wants the best possible result.
- Explain *why* you change something, in plain language, in small steps. Prefer clarity over cleverness.
- Conversation may be in German or English. **Code, identifiers and comments are always English.**

## Product

A local-first, project-based **infinite-canvas board app for macOS** (think Miro/Milanote, but configured for one person and stored locally without limits).

- Boards for collecting, organizing, moving and linking ideas, inspiration and notes.
- Drag & drop and paste of project files (images first, later PDFs, video, fonts, colors, links).
- Items can be linked. Hovering a link to another board shows a **portal preview** of that board (first a cached snapshot, later a live mini canvas).
- Use cases: moodboards, testing colors/fonts/layouts, dumping information, comparing boards, **presenting without slides** (frames on the canvas), later collaboration.

## Tech stack

- Swift, **SwiftUI** UI, **AppKit** where SwiftUI falls short (event monitor, scroll view access, file panels, later NSTextView).
- Target: **macOS 14+** (uses `@Observable`). Mac only.
- No third-party packages without asking first.

## Current state (prototype v3)

Source files (all in `brett/`, a folder synced with Xcode, so new files there are built automatically):

| File | Contents |
|---|---|
| `MyApp.swift` | App entry `BrettApp`: creates the `CanvasModel`, window and menu commands |
| `CanvasTypes.swift` | Value types: `CanvasItem`, `ItemContent`, `Appearance`, `LineData`, `Tool`, `ShapeKind`, `ItemGroup`, `Guide`, layer types |
| `CanvasModel.swift` | `CanvasModel`: document + UI state, all editing logic, undo steps and undo/redo |
| `DocumentChange.swift` | `DocumentState` (snapshot), `DocumentChange` (one undo step as data), `apply(_:)` |
| `CanvasCommands.swift` | Menu commands (undo/redo, arrange, group, align, view toggles) |
| `CanvasView.swift` | The canvas: world, marquee, tool gestures, drop/paste/file dialog, event monitor, HUD |
| `ItemView.swift` | One item: move gesture, resize handle, text editing, context menu |
| `ShapeViews.swift` | Shape, line and arrow drawing |
| `CanvasOverlays.swift` | Dot grid and snapping guides |
| `SelectionBars.swift` | Align bar (2 or more items selected) |
| `ToolPalette.swift` | Tool palette on the left |
| `LayersPanel.swift` | Layers panel with drag-reorder, autoscroll, thumbnails |
| `UndoHistory.swift` | `UndoHistory`: list of undo steps plus current position (feeds Edit menu and History panel) |
| `PropertiesPanel.swift` | Properties panel, sections top to bottom: name/type of the selection, Transform (X, Y, W, H), Appearance (fill, stroke, stroke width, arrowhead), Align. Works for one or several items, "Mixed" when values differ |
| `HistoryPanel.swift` | History panel: one line per step, newest at the top, click to jump, undone steps dimmed |
| `Sidebar.swift` | `SidebarPanel`: right-hand panel container (header, collapse to a vertical name tab, animated, width dragged at its left edge and remembered); `VerticalText`; `HoverToolTip` (native tooltip for truncated rows); `PanelTab` (collapsed panel as a folder tab); `PanelID` / `PanelOrder` (panel order, Move Left/Right) |

Tests: `brettTests/brettTests.swift` (target `brettTests`, Swift Testing), 57 tests.

Implemented: infinite canvas with pan/zoom (trackpad, pinch, ⌘+scroll), image drop/paste/file dialog, text items (TextEditor), shapes (rect, rounded rect, ellipse, triangle), lines and arrows, marquee selection, multi-move, resize handle, snapping to other items (guides) and optional snap-to-grid, align/distribute bar, z-order commands, groups (⌘G / ⇧⌘G), undo/redo (⌘Z / ⇧⌘Z), properties panel (⌘I), history panel (⌘Y), layers panel (⌘L) with drag-reorder and variable-speed autoscroll, resizable and rearrangeable sidebar panels, dot grid, light background, tool palette (V select, H hand, T text, L line, A arrow, R rect, O ellipse, Space = temporary hand, Esc = select).

**Not implemented yet:** saving/loading, thumbnails/LOD, export, link/portal feature, typography, collaboration.

## Architecture rules

- `CanvasModel` (`@Observable`) is the single source of truth. Views only render it and call its methods. Keep logic out of views.
- Every object has a **UUID**. Never identify things by array index across calls.
- **Z-order = array order** of `CanvasModel.items` (last = front). Groups are `groupID` on items; members are kept contiguous via `displayTree()` / `rebuild(from:)`. Always change layer order through these helpers.
- **Camera:** `screen = canvas * zoom + offset`. Items store positions/sizes in canvas coordinates. Gestures use the named coordinate space `"viewport"` and divide by `zoom`.
- Separate **document state** (items, groups, boards) from **ephemeral UI state** (selection, camera, tool, hover). Only document state will be saved or synced.
- Make the canvas a **reusable component** (it will be embedded small for portals).
- **Sidebars:** default window layout is canvas | Properties | History | Layers. All panels are separate and equal, side by side in the right-hand sidebar; none is bundled with another. Right-click a panel's title or tab: Move Left / Move Right / Reset Panel Order (order stored as `panelOrder` via `@AppStorage`, see `PanelOrder`). Open panels (`SidebarPanel`) sit side by side; each collapses on its own to a folder-like tab (`PanelTab`, vertical name, rounded on the canvas side). All collapsed tabs share one column at the window's right edge, stacked top to bottom in panel order (click the title to collapse, the tab to expand; animated). All start collapsed. Expanded width 150–500 pt, default 250 pt, stored per sidebar in UserDefaults via `@AppStorage`; UI state, not part of the board). Shortcuts: ⌘L Layers, ⌘Y History, ⌘I Properties.
- Undo steps are done and are **before/after records** (`DocumentChange`). Real-time collaboration (planned work item 8) may need actual operations on top; we decide that when we get there.

## Undo/Redo

- **Rule:** every document change goes through a `CanvasModel` method and runs inside a step (`perform`, `beginStep`/`commitStep`, `performCoalesced`). Never mutate `model.items` / `model.groups` directly from a view. Every new action needs a unit test.
- The model keeps its **own undo history** (`CanvasModel.history`, an `UndoHistory`: list of steps + current position; not Apple's `UndoManager`, which cannot list its steps). Each user action is one named step (transaction). Undo applies the step inverted and moves the position back; redo applies it again. Steps after the position are undone; a new step drops them.
- A step is stored as a `DocumentChange`: before/after of only the touched items, layer order and groups only if they changed, plus selection before/after. A step that changes nothing in the document is not recorded (e.g. selecting, a click without drag).
- One drag (move, resize, draw) = one step. Several images dropped or pasted at once = one step. A style change in the Properties panel with several items selected = one step.
- **Merge window 0.6 s:** repeated style changes of the same item (or the same set of items) (color picker or stepper drags) are one step until 0.6 s pass without a change. Typing is one step per editing session (until editing ends or another action runs), not time-based. ⌘Z first closes any open step (style change or typing), then undoes it, so nothing is lost or skipped.
- **No limit** on the number of undo steps (`UndoHistory` keeps all of them). Steps keep deleted images in memory.
- Undo restores the selection from before the step.
- **History panel:** newest step at the top, a "Start" row (board before the first step) at the bottom. Clicking a row jumps there (repeated undo/redo via `jumpInHistory(to:)`).
- Edit menu shows the step's name ("Undo Move" etc., built in `CanvasModel.undoMenuTitle`) and is disabled when there is nothing to undo/redo. While a text item is being edited, ⌘Z / ⇧⌘Z go to the text field (menu items stay enabled); the text field's leftover history is cleared when editing starts or ends.
- **Not undoable on purpose:** zoom/pan, tool choice, selection clicks, expanding layers, showing/hiding panels, grid toggle.
- **Tests:** target `brettTests` (Swift Testing), 57 tests. To run them, select the brettTests scheme, then ⌘U.

## Planned work (suggested order)

1. **History panel:** done (clickable, dimmed undone steps, see Undo/Redo).
2. **Properties panel (⌘I):** done (own panel; sections: name, Transform X/Y/W/H, Appearance, Align; one or several items; the floating style bar is removed).
   - **Next step:** Character (typeface, font size, kerning/tracking, leading …) and Paragraph sections, shown when only text is selected. Needs a style stored per text item, which overlaps with planned work 7 (typography). Short plan first.
   - Later idea for number fields: units (mm, pt, px, cm) and simple math (e.g. `120*2`, `300/3`). Today they accept plain numbers only (letters are discarded when the field commits).
   - Later ideas for panels (not now):
     - A setting to choose "only one panel open at a time" or "several panels open".
     - Rearrange panels by dragging them (today: right-click → Move Left / Move Right).
     - A sidebar option to auto-fit its width to the longest line (within the min/max width).
   - Later idea for the layers panel: multi-select like a file list. With a layer selected, Shift + click (or Shift + hover) on another layer selects everything in between; ⌥⇧ + click adds or removes single layers from the selection.
   - Later idea for step names (keep them as short as possible): syntax *action · object · filename (if any) · details*, e.g. "Change Rectangle fill color". A step that touches several objects could become a collapsible list showing which items were affected.
3. Persistence: **vault** = normal folder (e.g. in Documents) with projects; each board is a readable **JSON** file (`*.board.json`, schema version field), assets in `assets/` named by content hash. Cross-board links by UUID. Use security-scoped bookmarks if sandboxed.
4. Performance: downsampled thumbnails (ImageIO), async loading off the main thread, disk cache, level of detail by zoom, draw only visible items. AppKit/Core Animation canvas only if still needed.
5. Links and portal preview, presentation frames.
6. Export: PDF per frame for clients; editable package (ZIP of JSON + referenced assets, like InDesign "Package"). Warn about missing fonts instead of bundling them.
7. Typography: replace `TextEditor` with an `NSTextView`-based editor storing attributed text (font, size, kerning, tracking, line height, paragraph indent, bullets, styles).
   - Rework text as its own tool (maybe with sub-tools). Moving between text boxes must feel intuitive: today you have to leave one box, then double-click into the next.
8. Collaboration (CRDT or CloudKit), presence, accounts. Keep EU data protection in mind.

## Conventions

- English identifiers and comments. UI strings: English base language with German translation via a **String Catalog** (`Localizable.xcstrings`). Do not hard-code new user-facing strings without localization.
  - Known exception (to-do): the undo step names ("Move", "Align", …) in `CanvasModel.swift` and `CanvasView.swift` are hard-coded English and appear in the Edit menu. Small job: wrap them so they show up in `Localizable.xcstrings` and add the German translations. (The String Catalog does not exist yet.) Same for all other UI strings (the UI is English everywhere now).
- **UI language is English for now**; German is added at the end as a language option.
- **No icons for now:** the user designs their own icons later. Don't add new SF Symbols to the UI; panels use text (title / vertical name tab) instead of icon buttons. Existing symbols (tool palette, layer thumbnails, grid toggle) stay until the custom set exists.
- Prefer small, focused types and files. Propose splitting large files before adding big features.
- Avoid force unwraps. Handle failure cases (missing files, unreadable images).
- Keep SwiftUI views small; no heavy work in `body`.
- File dialogs: always `NSOpenPanel.begin { }`, never `runModal()`.
- Keyboard shortcuts: do not reuse macOS-wide ones, e.g. ⌘H (hide app), ⌥⌘H (hide others), ⌘P (print, needed later for PDF export), ⌘Q, ⌘W, ⌘M. ⌘I = Properties (no italic shortcut planned; typography gets its own tools).

## Working agreement for agents

- One feature per task. After changes, **build the app** and fix errors before reporting.
- Do not delete, rename or move files, and do not change signing, entitlements or project settings, without asking.
- Make a short plan first for anything bigger than a small fix.
- Summarize what changed and what to test, in plain language.
- Remind the user to **commit to Git** before large changes.
- After every task, add an entry at the top of `UpdateLog.md` (see the instructions there).

## Known gotchas (learned the hard way)

- **Test with ⌘R in a real window.** Xcode Previews do not work reliably here (NSEvent monitors, file panels, focus).
- Project uses strict member imports: add `import Combine` where `Timer.publish`/`autoconnect()` is used, `import AppKit` where needed.
- In `ItemView`, `.position(...)` must come **after** the gestures, otherwise every item swallows all clicks.
- The canvas "world" is a large frame placed in an `.overlay` so it does not inflate the layout.
- App Sandbox needs *File Access → User Selected File: Read Only* to open dropped/selected files.
- The layers panel intentionally uses `VStack`, not `LazyVStack`: the row being dragged must stay alive while the list autoscrolls.
- SwiftUI's scroll-position preference can be stale on macOS; read the scroll position from the `NSScrollView` instead.
- A drag gesture can be **cancelled** (e.g. when a double-click wins) and then `onEnded` never runs. Finish drags also when a `@GestureState` flag falls back to false (see `ItemView`, `CanvasView.toolGesture`), otherwise the next drag is not recorded as an undo step.
- `.help(...)` tooltips don't show on rows that carry gestures (layers/history lists). Use `HoverToolTip` (AppKit tooltip overlay that lets clicks through).
- The canvas's single-letter shortcuts (V, H, T …) come from an `NSEvent` monitor in `CanvasView`; it ignores keys while any text field is active (`firstResponder is NSTextView`), otherwise typing in panel fields would switch tools.
- `TextEditor` for text items so Enter inserts a line break (a plain `TextField` selects/commits).

## Definition of done

Builds without warnings that matter, works in a real run (⌘R), no regression in pan/zoom/drag smoothness with ~250 large images, README/CLAUDE.md updated if architecture changed.

## To-do list (collected notes, for deciding future steps)

Except for the open bugs, each point also sits in its section above; this list is the overview. Remove a point when it is done.

**Open bugs**
- [ ] History: sometimes a "Move" row appeared dimmed (undone) or an "Add Text" step seemed missing, when working fast (switching text boxes, reordering layers). **Probably fixed** by giving History rows their own IDs (step UUIDs instead of position numbers); not seen again in testing. Watching. Only Undo (⌘Z / Edit menu) or a History row click can dim a row. Debug builds print every history change to Xcode's console as `[History] …`; use that log if it shows up again.
- [ ] Remove the `[History]` debug log (`CanvasModel.logHistory`) once that bug is solved.

**Panels**
- [ ] **Next:** Character and Paragraph sections in the Properties panel for text (planned work 2, overlaps with 7).
- [ ] Number fields: units (mm, pt, px, cm) and simple math (`*`, `/`).
- [ ] Setting: only one panel open at a time, or several.
- [ ] Optional: rearrange panels by dragging (today: right-click → Move Left / Move Right / Reset Panel Order).
- [ ] Sidebar option: auto-fit width to the longest line (within 200–500 pt).
- [ ] Layers panel multi-select: Shift + click (or Shift + hover) selects the range between; ⌥⇧ + click adds or removes single layers.

**History / undo**
- [ ] Step-name syntax *action · object · filename (if any) · details*, e.g. "Change Rectangle fill color"; a step that touches several objects becomes a collapsible list showing which items were affected. Afterwards, check the hover tooltip on truncated History rows.
- [ ] Decide at planned work 8 (collaboration) whether before/after records need real operations on top.

**Text**
- [ ] Rework text as its own tool (maybe with sub-tools); make moving between text boxes intuitive (planned work 7).

**Design and language**
- [ ] Custom icons (designed by the user); until then, no new SF Symbols.
- [ ] German translation at the end via `Localizable.xcstrings` (wrap step names and all UI strings).
