# Design

Each day, pick 2-3 long articles worth learning from out of a list of RSS feeds,
typeset them as one PDF for the reMarkable 2, and upload it. Reading and pen
notes come first; it is not a news digest.

## Choices

- **PDF, not EPUB.** The layout stays fixed, so handwriting stays beside its text.
- **Typst for rendering**, in-process through the `typst` package. No headless
  browser, so sites that need JavaScript to show their text don't work.
- **A one-shot `mix` task** on a systemd user timer. No server, web UI or job queue.
- **`rmapi` for upload**, behind the `RemarkableFeed.Uploader` behaviour. It is
  unofficial and can break when reMarkable changes its cloud.

## The daily run

1. **Fetch** the feeds, 8 at a time. A failing feed is logged and skipped.
2. **Parse** RSS, Atom and JSON Feed into one shape, including non-UTF-8 feeds,
   relative links, and full text kept in `description` or `summary`.
3. **Store** new entries in SQLite, unique by normalised URL. The first run
   imports each feed's backlog.
4. **Retry** any issue that was built but never uploaded. If that fails again,
   stop, so a broken upload doesn't pile up new issues.
5. **Select** up to 3 articles by fixed rules, described in
   `RemarkableFeed.Selection`. Full text is extracted only for entries that
   could be picked, and the result is cached. Too few good candidates means a
   shorter issue, not weaker articles.
6. **Render** the PDF.
7. **Upload** it, then mark the issue delivered.

Fresh long articles alone rarely fill 2-3 slots a day, which is why the backlog
matters and why feeds rotate.

## Rendering

- The page is 447 x 596 pt, which matches the reMarkable 2 screen, with a 100 pt
  right margin for notes and a blank notes page after each article.
- **Article text is untrusted.** It only ever enters the Typst source as escaped
  string literals. `eex: false` is always passed, because the library's default
  evaluates `<%= %>` as Elixir code.
- Each image is typeset alone first, and so is each article, so one bad file
  can't sink the issue. Images are shrunk to the screen and made greyscale.

## Footnotes

Turning pages on the tablet is slow, so notes are printed at the bottom of the
page that mentions them, with the author's own numbering. A note over 250 words,
or with an image, table or code block, would crowd out the article. It goes under
"Longer notes" at the end instead, with links and page numbers both ways.

`RemarkableFeed.Footnotes` recognises notes by their links, whatever the site's
markup, plus two special cases: Easy Footnotes, which leaves its list out of
feeds but keeps the text in each link's `title`, and plain `[1]` markers with a
matching `[1] ...` paragraph. When notes can't be told apart, they stay where the
author put them. Like code blocks, they are taken out before `readability` runs.

## Code blocks

Floki's default parser drops the newlines in highlighted `<pre>` blocks, and
`readability` collapses the remaining spaces. So pages are parsed with LazyHTML,
each `<pre>` is swapped for a placeholder paragraph while `readability` runs, and
the originals are put back afterwards.

## Upload safety

- `--force` and `--content-only` are never passed to `rmapi`, and nothing is ever
  deleted: either could cost handwritten notes.
- A document that is already on the tablet counts as uploaded.

## Ideas

- Pull annotated PDFs back to archive the notes.
- A "skip" or "more like this" signal per feed.
