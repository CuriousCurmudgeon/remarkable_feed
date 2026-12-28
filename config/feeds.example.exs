# The reading list. Copy this file to config/feeds.exs, which git ignores, and
# make it your own. Without that file, this example is used.
#
#   name:      shown in the issue; also the feed's identity in the history
#   url:       RSS, Atom or JSON Feed
#   weight:    higher is picked more often (default 1)
#   full_text: :auto uses the feed body when it looks complete (default),
#              :always_fetch always reads the article page
#   backlog:   whether posts older than the fresh window may be picked
#              (default true; set to false for news)

[
  %{name: "Dan Luu", url: "https://danluu.com/atom.xml", weight: 3},
  %{name: "Hillel Wayne", url: "https://www.hillelwayne.com/post/index.xml", weight: 3},
  %{name: "Elixir Blog", url: "https://elixir-lang.org/atom.xml", weight: 2},
  %{name: "Irrational Exuberance", url: "https://lethain.com/feeds.xml", weight: 2},
  %{name: "A Collection of Unmitigated Pedantry", url: "https://acoup.blog/feed/"},
  %{name: "The Digital Antiquarian", url: "https://www.filfre.net/feed/"}
]
