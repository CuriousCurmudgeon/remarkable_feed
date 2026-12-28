# remarkable_feed

Picks 2-3 long articles a day from your RSS feeds, typesets them as one PDF for
the reMarkable 2, and uploads it to the tablet.

- The page matches the tablet's screen, with a wide right margin and a blank
  page after each article for handwritten notes.
- Fresh posts come first, then each feed's backlog fills the gaps. Feeds take
  turns, and no article is sent twice.
- Runs as a daily job on your own computer. No server.

[docs/design.md](docs/design.md) explains how it works and why.

## Requirements

- Elixir 1.19 or later
- [`rmapi`](https://github.com/ddvk/rmapi) v0.0.35 or later, to upload. Use this
  fork; the original `juruen/rmapi` is archived.
- Linux with systemd, for the daily schedule
- `pdftotext` (poppler-utils), only to run the tests

`rmapi` is unofficial, and pairing gives it access to your whole reMarkable
cloud account. This project only creates its folder and adds files to it, and
never overwrites or deletes anything.

## Setup

    mix deps.get
    cp config/feeds.example.exs config/feeds.exs    # then add your own feeds
    mix feed.check                                  # do they all work?
    mix feed.build --dry-run                        # writes a sample PDF

To deliver, run `rmapi` once to pair it with your account, then:

    mix feed.daily

The issue appears in `/Daily` on the tablet. To send one every day at 05:30:

    systemd/install.sh

A run missed while the computer was off happens at the next boot. For that to
work before you log in, run `loginctl enable-linger`. Logs are in
`journalctl --user -u remarkable-feed`.

## Commands

    mix feed.check              # each feed's health and number of long articles
    mix feed.build --dry-run    # write a sample PDF; marks nothing as used
    mix feed.simulate           # the articles the next 30 days would bring
    mix feed.daily              # build today's issue and upload it
    mix test

## Configuration

`config/config.exs` sets the tablet folder, the number of articles, the minimum
length and the word limit per issue. The database and PDFs are kept in
`~/.local/share/remarkable_feed`.

Issues contain other people's writing. They are meant for your own reading, not
for passing on.

## License

[MIT](LICENSE)
