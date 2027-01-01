# Parchment Reader

Parchment Reader is an in-game library for World of Warcraft. Save stories,
notes, roleplay material, and other long-form text, then read it in a focused,
resizable window.

## Features

- Create, edit, and organize saved books and notes.
- Add bold, italic, lists, quotes, and links to headings in the same book.
- Open **Formatting Help** in Add Book or Edit Book for localized examples
  and reader previews. Plain text works too.
- Rename books while keeping their bookmarks and reading positions.
- Recover deleted saved books and notes for 30 days through a quiet Trash window
  in Settings > General > Maintenance.
- Switch between Library, Favorites, and the 20 most recently opened books.
- Sort Library and Favorites by title, by most recently modified, or by most recently added.
- Search titles and collections by default, or open the sliders menu and enable **Include book text**
  to find a complete phrase in book content within the active collection.
- Open a content result with Enter or a click, highlight the matching phrase,
  move between occurrences, and return without replacing saved reading progress.
- Use **Find in this book** from the title-bar magnifying glass in Normal or
  Compact, with a footer search field, match count, and previous/next arrows.
- Read continuously with automatic position saving.
- Browse marked sections through **Contents** in Normal and Compact. Preview a
  section, then **Return** to your original passage or **Stay here** to continue
  from the new position.
- Group books into collections.
- Keep the line breaks of poems, lists, and notes per book with **Keep Line Breaks**
  in the book menu; other books keep joining hard-wrapped prose into paragraphs.
- Add, rename, navigate, delete, and restore bookmarks, ordered by reading position.
- Reopen the bookmark list at the selected bookmark. Repeated **+ Here** clicks
  at the same exact point select the existing bookmark and keep its name.
- Keep older duplicate bookmarks independently usable, including rename and Undo.
- Read clearer bookmark titles and excerpts with separate progress percentages,
  wrapped hover excerpts with continuation ellipses, and a theme-colored rename pencil.
- Capture text quickly without leaving the game through Quick Note.
- Resume the last saved Quick Note in its current collection, or start a new
  note without losing an unsaved draft.
- Use Compact Mode or minimize the reader to a movable floating icon.
- Assign a shortcut that switches a visible Reader into or out of Compact Mode.
- Keep the Reader or minimized launcher in its saved screen position between
  sessions, and pin the Reader to prevent accidental movement or resizing.
- Enable keyboard navigation only when the book page has focus, leaving
  gameplay keys available to WoW at other times.
- Configure reader size, font, transparency, shortcuts, and minimap access, with
  an optional transparent background override while in combat.
- Enter exact whole-pixel window sizes in **Settings > Reading**, with separate
  saved dimensions for Normal and Compact.
- Adjust line spacing from 2 to 10 pixels in **Settings > Reading**, next to
  Font size; the reader updates immediately and keeps your place.
- Choose Off, Always, Smart, or Custom reader transparency. Custom reveals a
  live 0–100% slider and a Transparent until hovered checkbox. Text keeps its
  opacity; at high transparency in a light theme, use Azeroth Glass or enable
  Transparent until hovered to keep reading comfortable.
- Choose Azeroth Glass, Light Parchment, Warm Parchment, Leatherbound, Gray UI, or Forever,
  and assign the sun/moon switch independently. Leatherbound combines dark leather
  with pale paper; Gray UI uses native quest parchment, graphite panels and red
  buttons. Forever adds warm panels, gold frames and native red/gold controls.
  Click an appearance preview or page through choices without applying
  them. Themes update open windows immediately.
- Seasonal appearances are offered by the addon release. Hallow's End is now
  retired, restoring the previous ordinary theme while keeping your seasonal
  preference for its return.
- On WoW Forever, a one-time Forever appearance invitation offers **Enable now** or
  **Later**. You can also choose Forever in **Settings > Appearance**.
- Discover seasonal appearance through a localized invitation, with improved
  collection scrollbar dragging and clearer list-row separators.
- Find settings in Reading, Appearance, Controls, and General, with a live font
  sample and theme previews.
- Choose the interface language independently of the WoW client: English,
  German, French, Russian, Spanish, or Brazilian Portuguese.

## Supported clients

- World of Warcraft Retail, including 12.1.7
- Mists of Pandaria Classic
- Burning Crusade Classic Anniversary
- Classic Era, Hardcore, and Season of Discovery
- WoW Forever 1.60.1 (Interface 16001)

All supported clients share one package. World of Warcraft automatically selects
the appropriate manifest. From 2.5.2 on, one CurseForge and Wago file is tagged
for every client, including WoW Forever 1.60.1. Releases 2.0.0 to 2.5.1 published
Forever as a separate CurseForge file containing the same addon.

The Forever package retains the native `_Camelot` manifest suffix confirmed in
the original Beta. The local installation audit on 2026-11-04 found client
1.60.1.70755 in `_forever_`; the existing Interface 16001 manifest target remains
unchanged for that patch. This records the installed build, not a new in-game check.

The original Forever Beta loader and API diagnostic passed on client
1.60.1.70205 (Interface 16001), Classic Beta PvP. The owner confirmed all six
focused addon game checks passed there on 2026-10-03, including persistence
after reload and a full client restart. The separate CurseForge 2.0.0 Forever
file was owner-confirmed Approved on 2026-10-03. The original GitHub 2.0.0
archive predates that additional manifest. The 2.0.1 package contains all five
manifests. Through 2.5.1 Forever used a separate CurseForge file tagged only for
1.60.1; its addon payload was identical to the standard package.
The custom-transparency update was accepted in Retail on 2026-10-05; additional
client checks for this bounded change were waived by the owner.

## Downloads

**Parchment Reader 2.10.0** adds book formatting and **Formatting Help** in
the editor. Use bold, italic, lists, quotes, and links to sections in the same
book while keeping the original text editable.

One download covers all supported clients, including WoW Forever. Updating
preserves your books, collections, bookmarks, reading progress, settings,
and unsaved editor drafts.

- [CurseForge](https://www.curseforge.com/wow/addons/parchment-reader)
- [Wago Addons](https://addons.wago.io/addons/parchment-reader)
- [GitHub Releases](https://github.com/Helsdar/ParchmentReader/releases)

## Installation

1. Extract the archive.
2. Copy the `ParchmentReader` folder into the `Interface\AddOns` directory for
   the client you play.
3. Restart World of Warcraft and enable **Parchment Reader** in the AddOns list.

The final path should look like:

```text
World of Warcraft\_retail_\Interface\AddOns\ParchmentReader\ParchmentReader.toc
```

Use `_classic_`, `_anniversary_`, or `_classic_era_` instead of `_retail_` for
the corresponding Classic client. For WoW Forever,
use `_forever_` and keep `ParchmentReader_Camelot.toc` alongside the base
manifest.

## Getting started

- Left-click the minimap icon to show or hide the reader.
- Right-click the minimap icon to open settings.
- Ctrl + left-click the minimap icon to open Quick Note.
- Drag the minimap icon to reposition it.
- Use **+ Add Book** to create your first saved book.
- Use Library, Favorites, and Recent below the search field. Right-click a book
  to change its favorite status, keep its line breaks, edit it, or move it to
  another collection.
- Right-click Recent to clear reading history after confirmation.
- Use the sort button next to the search field to choose **Title (A-Z)**,
  **Recently modified** or **Recently added**. Recent keeps its last-opened order.
- Use **Move to Trash** from a book's context menu or
  editor, then use **Settings > General > Maintenance > Open Trash**. Inspect a deleted record and
  choose **Restore** or **Delete Permanently**; **Empty Trash** clears confirmed
  entries. Restoring preserves dates, reading position, bookmarks and Favorite,
  uses a unique title if necessary, and falls back to **No Collection** if the
  original collection is gone. Entries expire 30 days after deletion; expiry
  while the game is closed is processed when the addon next loads.
- Change a book's title in Edit Book; titles must be unique in its collection.
- Open Quick Note and use **Resume** to continue its last saved note. Assign
  **Resume Last Quick Note** in Controls or WoW Key Bindings for direct access.
  Resume becomes available after your first Quick Note save in this version.
- Use the library search field for titles and collections. Open the sliders
  and choose **Include book text** to search for phrases across books.
  Press Enter to open the first result or click another result.
- In Normal or Compact, click the magnifying glass in the title bar to search
  the open book. Type a phrase in the centered footer field and press Enter
  or click the magnifying glass inside the field.
- Use the contextual footer arrows to move between content matches and **×** to
  return to the ordinary saved reading position.
- Add section headings in Add Book or Edit Book with two hashes and a space at
  the left edge, such as `## Before the pull`. Save the book, then click
  **Contents** in the title bar to choose a section. The reader hides the hashes
  and shows the heading in bold; the editor keeps them for later edits.
- While previewing sections, use **Return** to resume your original passage or
  **Stay here** to save the new reading position. Escape closes the list first,
  then returns from the preview. Books without marked headings have no Contents
  button.
- Click the book page before using keyboard navigation; click outside it or
  press Escape to return keyboard control to WoW.
- Use the Pin button in the Reader header to lock its position and size and
  restore it after reloads or logins.
- Open **Keyboard Help** in the reader or editor to see available shortcuts.
- In Appearance, choose **Custom — adjust transparency** to show the slider
  and **Transparent until hovered** option.
- Choose **Forever** in **Settings > Appearance**, or use **Enable now** in the
  WoW Forever invitation. **Later** dismisses that news without changing your
  design; it does not repeat on the next open or reload.
- Hallow's End is retired in this update. Seasonal controls return when a future
  release offers an event; your saved preference and ordinary theme are retained.
  Availability is supplied by the addon release; it does not follow the calendar.

## Book formatting

Open **Formatting Help** in Add Book or Edit Book to see what to type and how
it looks in the reader, in your chosen interface language. Closing help returns
input to the title or body field you were using. Save the book to read the
formatted result in Normal or Compact. The editor keeps the original markers.

```text
## Before the pull

- Bring **healing potions** and food.
- Review [[Interrupt order]] before starting.

> The scout whispers, *Wait for my signal.*

## Interrupt order

Call the next player by name.
```

Start a heading with `## `, a list item with `- `, or a quote with `> ` at the
left edge of its line. Each prefix needs a space and nonempty text. Put each
item on its own line and repeat `> ` for every quoted line. Wrapped items align
under their first word. Headings appear in Contents and use their own style.
Inline markers inside heading titles stay visible.

Use `**bold**` and `*italic*` in prose, list items and quotes. Keep both ends on
the same line, with no spaces just inside the markers, and apply them to whole
words or phrases. Regular and bold text use your selected reader font. Italic
text uses bundled **Droid Serif Italic** at the chosen reader size.

A link such as `[[Interrupt order]]` targets a heading in the same book. Copy
the heading exactly, including capitals and spaces, without `## `. The heading
name must be unique. Click an underlined link to preview that section, then use
**Return** for your original passage or **Stay here** to keep the new position.
Missing or duplicate targets remain literal text.

Keep list items at one level and use one inline style at a time. Links work
only within the current book.
Unsupported or incomplete syntax stays visible. Find can match visible phrases
across formatting markers, such as `bring healing potions`.

Blank lines separate paragraphs. Ordinary prose keeps its existing paragraph
flow. For poems or notes where every line ending matters, enable **Keep Line
Breaks** in the book menu. Headings, list items and quotes already keep their
separate lines. Plain text needs no markers. Existing books are not rewritten,
but any recognized markers already in them now display as formatting.

## Commands

- `/reader` — show or hide the reader.
- `/reader refresh` — refresh the reader interface.
- `/pr` — short alias for `/reader`.

## Unsaved drafts

Add/Edit Book and Quick Note each retain one unsaved draft across ordinary
`/reload` and relog. The next editor opening offers **Restore** or **Delete
Draft**, with its title and date. Escape leaves the draft for later. Drafts are
shared between characters using the same database and do not expire.

Successful Save, confirmed Discard Changes, or returning all fields to their
original values clears the draft. A failed Save keeps it. If the original book
changed or disappeared, restore the text as a separate copy. This supports
normal reloads/logouts and is not a crash-recovery guarantee.

## Saved data

Books, collections, bookmarks, reading positions, settings, and unsaved editor
drafts are stored by World of Warcraft in the account-wide `ParchmentReaderDB`.
Back up the account's `WTF` directory before updating the addon, reinstalling the
game, or moving to another computer.
Version 2.0.1 retains books, bookmarks, and reading progress, adding only the
custom transparency amount and hover preference to settings.
Version 2.0.2 improves bookmark presentation without changing saved books,
bookmarks, or reading progress.
Version 2.0.3 updates compatibility and package-version metadata only;
books, bookmarks, reading progress, settings, and their saved format are unchanged.
Version 2.0.4 improves bookmark navigation and hover excerpts while preserving
existing bookmark records, names, and saved data format.
Version 2.1.0 preserves books, bookmarks, reading progress, and
ordinary theme choices. Seasonal preferences and invitation seen state persist
between sessions; reinstalling does not reset the invitation.
Version 2.1.1 adds `editorDrafts` with separate Add/Edit Book and Quick Note
slots. These drafts are shared across characters using the same database and
remain separate from saved books. Existing books, collections, bookmarks,
reading progress, and settings are preserved; no saved-data reset is required.
Version 2.2.0 adds a shared Trash for deleted saved books and Quick Notes.
Restoring retains their saved metadata; records expire 30 days after deletion.
Unsaved editor drafts remain separate and do not expire.

Version 2.3.0 preserves books, collections, bookmarks, reading progress,
settings, and unsaved editor drafts. New appearances and news do not reset data
or change the sun/moon assignments. Hallow's End retirement restores the saved
ordinary appearance while retaining the seasonal preference.

Version 2.4.0 preserves books, collections, bookmarks, reading progress,
settings, and unsaved editor drafts. Line spacing defaults to the previous
value; no saved-data reset is required.

Version 2.5.0 preserves books, collections, bookmarks, reading progress,
settings, and unsaved editor drafts. Sorting defaults to the previous title
order and never changes saved dates; no saved-data reset is required.

Version 2.5.1 is a visual polish release. It preserves books, collections,
bookmarks, reading progress, settings, and unsaved editor drafts; no saved-data
reset is required.

Version 2.5.2 is a visual fix release and the first single download that also
covers WoW Forever. It preserves books, collections, bookmarks, reading progress,
settings, and unsaved editor drafts; no saved-data reset is required.

Version 2.6.0 preserves books, collections, bookmarks, reading progress,
settings, and unsaved editor drafts. Sorting still defaults to title order, and
Recently added only reads existing creation dates; no saved-data reset is required.

Version 2.7.0 preserves books, collections, bookmarks, reading progress,
settings, and unsaved editor drafts. Existing books keep their current layout
until you choose Keep Line Breaks; no saved-data reset is required.

Version 2.7.1 changes only Retail compatibility metadata. It preserves books,
collections, bookmarks, reading progress, settings, and unsaved editor drafts;
no saved-data reset is required.

Version 2.8.0 adds search inside the open book and revises library search controls.
It preserves books, collections, bookmarks, reading progress, settings, and
unsaved editor drafts. No saved-data reset is required.

Version 2.8.1 improves search feedback, combat focus release, collection menus,
and overlapping windows. It preserves books, collections, bookmarks, reading
progress, settings, and unsaved editor drafts. No saved-data reset is required.

Version 2.9.0 adds Contents and keeps exact window sizes. It preserves books,
collections, bookmarks, reading progress, settings, and unsaved editor drafts.
Heading markers remain in editable source. No saved-data reset is required.

Version 2.10.0 adds book formatting and editor help. It preserves books,
collections, bookmarks, reading progress, settings, and unsaved editor drafts.
Original text stays editable, including formatting markers. No saved-data reset
is required.

## License

Copyright © 2026 Helsdar. All rights reserved. See [LICENSE](LICENSE).

The bundled `Assets/ReaderItalic.ttf` is an unmodified copy of **Droid Serif
Italic**, copyright © 2007 Google Corporation, licensed under the Apache
License, Version 2.0. See [the font license](Assets/ReaderItalic-LICENSE.txt).
