local _ = require("gettext")
return {
    name = "mangaenhanced",
    fullname = _("Manga Enhanced"),
    description = _([[Improvements for reading manga and comics in KOReader. Smart crop: skips auto page crop when the content is only a small part of the page, so near-blank chapter-break pages aren't slowly enlarged.]]),
    version = "0.1.0",
}
