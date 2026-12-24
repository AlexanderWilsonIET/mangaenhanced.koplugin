# Manga Enhanced

A [KOReader](https://github.com/koreader/koreader) plugin that makes reading
manga and comics (CBZ, CBR, PDF) on e-readers smoother. It works on top of
KOReader's own "Page crop: auto" and page turning, so it fits alongside other
comic plugins.

## Features

### Reading

| Feature | Default | What it does |
| --- | --- | --- |
| **End of volume screen** | On | When you finish a comic: how far you are through the series ("Volume 12 of 72 · 60 to go"), how long the volume took, and one tap to mark it as read and open the next unread volume. The series is the files in the same folder whose names match without their volume numbers. |
| **Auto chapters** | On | Comics usually have no table of contents. Manga Enhanced finds chapters in ComicInfo.xml, the archive's folders or the image names (c001, Ch.2...), or by scanning for the near-empty pages between chapters. They fill KOReader's table of contents, so the status bar can show pages left in the chapter. |
| **Panel gallery** | | Drag a box over a panel you love to save it, then flip through your saved panels any time. Assign "Manga Enhanced: save a panel" to a gesture for quick saving. |
| **Recap** | After 3 days | Open a comic you haven't read for a few days and the last pages you read appear as thumbnails, so you remember where the story was. |

### Page display

| Feature | Default | What it does |
| --- | --- | --- |
| **Smart crop** | On, 80% | When the content covers less than the threshold of the page area (a small drawing on a chapter-break page), the page is shown whole instead of being zoomed in. These pages also load faster, since KOReader doesn't have to enlarge them. |
| **Steady crop** | On | Each page's crop grows to match the typical crop of nearby pages, so the art doesn't change size from page to page. It never crops tighter than auto crop, so no art is cut off. |
| **Dark borders** | On | Pages framed in black or grey, such as flashbacks, are cropped like pages with white margins. Normally auto crop treats the dark frame as content. Page numbers and anything else in the frame are kept, a thin dark edge is left around the art, and thin borders (under 10% of the page) aren't cropped at all. Any spare screen space around a cropped framed page is filled with its own frame, not white. |
| **Auto manga setup** | On | The first time you open a CBZ/CBR whose `ComicInfo.xml` marks it as manga, auto crop is switched on, plus right-to-left page turns for right-to-left manga. KCC and Calibre can write this. There's also an option to treat every comic as right-to-left manga. |
| **Skip blank pages** | Off, 1% | Turns past empty pages in the direction you're reading. A page is blank when its content covers less than the threshold of the page area. |
| **Rotate for spreads** | Off | Switches to landscape for double-page spreads (pages wider than they are tall), then back to portrait. Only applies if your files still contain spreads as single wide pages: KCC splits or rotates them by default. |
| **E-ink refresh** | Off, 40% dark, 30% grey | Full refresh (flash) on dark pages and grey pages (screentone shading leaves the most obvious ghosting), and when going from one to a lighter page, to clear ghosting. Both thresholds are adjustable. Works alongside KOReader's own Full refresh rate: set that to never or every 6 pages, so light pages turn without a flash. |

Settings are global and live in the top menu's document tab (the second icon)
> **Manga Enhanced**, while a comic is open. Smart crop, Steady crop and Dark
borders apply when Page crop is set to **auto** (bottom menu, crop icon).

## Install

### From the App Store plugin

If you use the [App Store](https://github.com/omer-faruq/appstore.koplugin)
plugin, search for **Manga Enhanced** and install it. Updates show up there too.

### By hand

1. Download `mangaenhanced.koplugin.zip` from the
   [latest release](../../releases/latest).
2. Unzip it and copy the `mangaenhanced.koplugin` folder into KOReader's
   `plugins` folder:
   - PocketBook: `applications/koreader/plugins/`
   - Kobo: `.adds/koreader/plugins/`
   - Kindle: `koreader/plugins/`
3. Check `main.lua` is directly inside `plugins/mangaenhanced.koplugin/`.
   Some unzip tools add an extra folder level
   (`mangaenhanced.koplugin/mangaenhanced.koplugin/`), and KOReader won't find
   the plugin then.
4. Restart KOReader.

## Tips

- **Smart crop threshold:** area is width × height, so content at 90% of the
  width and 90% of the height covers 81% of the area. If normal pages with
  wide margins stop being cropped, lower the threshold to 60 or 70%.
- **ComicReader:** Manga Enhanced works with
  [ComicReader](https://github.com/KORComic/comicreader.koplugin). If you turn
  on spread rotation, switch off ComicReader's automatic two-page view in
  landscape, or the spread will be shown next to another page.
- **Something looks wrong?** Each feature can be switched off on its own from
  the menu. Please open an issue with a photo of the page.

## How it works

KOReader's auto crop (`KoptInterface:getAutoBBox`) renders each page once,
finds the content box with k2pdfopt, and caches it. Manga Enhanced replaces
that function with one that runs the same detection, then adjusts the box for
dark borders, Smart crop and Steady crop. If anything fails, it falls back to
KOReader's original function.

## Development

Run the tests with LuaJIT from the repo root:

```sh
for f in spec/*_spec.lua; do luajit "$f"; done
```

To release, bump `version` in `mangaenhanced.koplugin/_meta.lua`, then publish
a GitHub release with a matching tag (for example `v0.3.0`). GitHub Actions
checks the version, builds `mangaenhanced.koplugin.zip` and attaches it.

## Licence

AGPL-3.0, the same as KOReader.
