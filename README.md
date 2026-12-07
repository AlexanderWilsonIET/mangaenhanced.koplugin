# Manga Enhanced

A [KOReader](https://github.com/koreader/koreader) plugin that makes reading
manga and comics (CBZ, CBR, PDF) on e-readers smoother.

## Features

### Smart crop

KOReader's "Page crop: auto" is great for filling the screen, until it reaches
a near-blank page, like a chapter break with a small drawing in one corner. It
then zooms that small drawing to fill the screen, which looks odd and is slow
to render on e-ink devices.

Smart crop checks how much of the page the detected content covers. If it's
less than a threshold (80% of the page area by default), the page is shown
uncropped instead.

### Coming next

- **Steady crop size**: one crop box across nearby pages, so the art doesn't
  change size from page to page.
- **Auto manga setup**: read `ComicInfo.xml` and switch on right-to-left page
  turns, auto crop and fit-to-page for manga automatically.
- **Blank page handling**, **spread detection** and **manga-aware e-ink refresh**.

## Install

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

## Use

Open a comic, then go to the top menu's document tab (the second icon) >
**Manga Enhanced**. Page crop must be set to **auto** in the bottom menu's
crop settings for Smart crop to apply.

| Setting | Default | What it does |
| --- | --- | --- |
| Skip cropping small content | On | Turns Smart crop on or off |
| Threshold | 80% | Pages whose content covers less than this share of the page area aren't cropped |

Area is width × height, so content at 90% of the width and 90% of the height
covers 81% of the area. If normal pages with wide margins stop being cropped,
lower the threshold to 60 or 70%.

## Works with

Manga Enhanced only changes how auto crop decides its crop box, so it works
alongside ComicReader, panel zoom plugins and others that use KOReader's normal
page rendering.

## Development

Run the tests with LuaJIT from the repo root:

```sh
luajit spec/smartcrop_spec.lua
```

To release, bump `version` in `mangaenhanced.koplugin/_meta.lua`, then push a
matching tag (for example `v0.1.0`). GitHub Actions builds the zip and publishes
the release.

## Licence

AGPL-3.0, the same as KOReader.
