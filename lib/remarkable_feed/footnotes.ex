defmodule RemarkableFeed.Footnotes do
  @moduledoc """
  Finds an article's footnotes and puts each one where it will be read.

  Extraction uses `take/2` and `put/2`. Sites mark footnotes up in many ways, so
  they are stored in one form: each marker is a `doc-noteref` link, and the
  notes are a list in a `doc-endnotes` section at the end. Between the two calls
  a marker is a word in the text, which survives Readability.

  Typesetting uses `place/1`, which moves each note into its marker's position.
  """

  alias RemarkableFeed.{Html, Url}

  # Longer notes would push the article off the page.
  @max_words 250

  @label ~r/\A\s*[\[(]?\s*(\d{1,3}|[a-z]|[ivx]{1,5}|[*†‡§]{1,4})(?::\d+)?\s*[\])]?\s*\z/iu
  @evidence ~r/foot|fn|note|cite/i
  @back_link ~r/\A[^\p{L}\p{N}]*\d*[^\p{L}\p{N}]*\z|\A\W*(return|back|jump|top|go back)\b.{0,25}\z/iu
  @list_heading ~r/\A\W*((foot|end|side)?notes?|references)\W*\z/iu
  @headings ~w(h1 h2 h3 h4 h5 h6)
  @containers ~w(li p div dd aside)
  @code ~w(pre code kbd samp tt)

  ## Extraction

  @doc """
  Takes the notes out of a parsed article and swaps their markers for
  placeholder words. Pass `notes` to `put/2` afterwards.
  """
  def take(tree, url) do
    {tree, _} = number(tree, 0)
    elements = tree |> elements([]) |> Enum.reverse()
    found = linked(elements, url)
    found = if found.notes == %{}, do: plain(elements), else: found

    notes =
      Map.new(found.notes, fn {id, note} ->
        {id, note.content |> rewrite(found, note.label, url) |> prune() |> drop_label(note.label)}
      end)

    body = tree |> rewrite(found, nil, url) |> prune()
    markers = found.markers |> Map.values() |> Enum.concat() |> Map.new(&{&1.id, &1})
    {body, %{markers: markers, notes: notes}}
  end

  @doc """
  Turns the placeholders back into markers. Returns the body and the section of
  notes separately. A note whose marker is gone is dropped.
  """
  def put(tree, %{markers: markers, notes: notes}) do
    {body, used} = restore(tree, markers)
    {body, section(used, [], markers, notes)}
  end

  defp section([], [], _, _), do: []

  defp section([], done, _, _) do
    items = for {id, content} <- Enum.reverse(done), do: {"li", [{"id", "fn-#{id}"}], content}
    [{"section", [{"role", "doc-endnotes"}], [{"ol", [], items}]}]
  end

  defp section([id | rest], done, markers, notes) do
    if List.keymember?(done, id, 0) do
      section(rest, done, markers, notes)
    else
      {content, used} = restore(notes[id], markers)
      section(rest ++ used, [{id, content} | done], markers, notes)
    end
  end

  defp restore(nodes, markers) do
    {nodes, used} =
      Enum.flat_map_reduce(nodes, [], fn
        text, used when is_binary(text) ->
          {nodes, more} = restore_text(text, markers)
          {nodes, used ++ more}

        {tag, attrs, children}, used ->
          {children, more} = restore(children, markers)
          {[{tag, attrs, children}], used ++ more}

        other, used ->
          {[other], used}
      end)

    {nodes, used}
  end

  defp restore_text(text, markers) do
    ~r/FNREF\d+X/
    |> Regex.split(text, include_captures: true, trim: true)
    |> Enum.flat_map_reduce([], fn part, used ->
      with [_, id] <- Regex.run(~r/\AFNREF(\d+)X\z/, part),
           %{note: note, label: label} <- markers[id] do
        link = {"a", [{"role", "doc-noteref"}, {"href", "#fn-#{note}"}], [label]}
        {[link], used ++ [note]}
      else
        _ -> {[part], used}
      end
    end)
  end

  # Each element gets the range of positions it covers, so that order and
  # nesting are simple comparisons.
  defp number(nodes, from) when is_list(nodes), do: Enum.map_reduce(nodes, from, &number/2)

  defp number({tag, attrs, children}, from) do
    {children, to} = number(children, from + 1)
    {{tag, [{:range, {from, to}} | attrs], children}, to}
  end

  defp number(other, from), do: {other, from + 1}

  defp range({_, [{:range, range} | _], _}), do: range
  defp start(node), do: node |> range() |> elem(0)

  defp inside?(inner, outer) do
    {from, to} = range(inner)
    {outer_from, outer_to} = range(outer)
    from >= outer_from and to <= outer_to
  end

  # Every element with its ancestors, nearest first; the result is reversed.
  defp elements(nodes, parents, found \\ []) do
    Enum.reduce(nodes, found, fn
      {_, _, children} = node, found ->
        elements(children, [node | parents], [{node, parents} | found])

      _, found ->
        found
    end)
  end

  ## Notes that are linked from their markers

  defp linked(elements, url) do
    targets =
      for {{tag, _, _} = node, parents} <- elements,
          id <- [Html.attr(node, "id"), if(tag == "a", do: Html.attr(node, "name"))],
          id not in [nil, ""],
          reduce: %{},
          do: (targets -> Map.put_new(targets, id, {node, parents}))

    links =
      for {{"a", _, children} = node, parents} <- elements,
          fragment = fragment(node, url),
          label = label(Html.text(children)),
          evidence?(node, parents, fragment),
          do: %{node: node, label: label, fragment: fragment, target: targets[fragment]}

    # A marker comes before its note; the note's link back points the other way.
    notes =
      for %{target: {_, _} = target} = link <- links,
          note = container(target),
          start(note) > start(link.node),
          uniq: true,
          do: note

    # An element around several notes is not a note.
    notes =
      Enum.reject(notes, fn note ->
        Enum.any?(notes, &(start(&1) != start(note) and inside?(&1, note)))
      end)

    by_start = Map.new(notes, &{start(&1), &1})

    links
    |> Enum.flat_map(fn link ->
      note = link.target && container(link.target)

      cond do
        note && by_start[start(note)] && not inside?(link.node, note) ->
          {_, _, content} = note
          [{start(link.node), link.label, start(note), content}]

        # Easy Footnotes leaves its list out of feeds, but the text is in the title.
        link.target == nil and link.fragment =~ ~r/\Aeasy-footnote-bottom/ ->
          case Html.attr(link.node, "title") do
            title when title in [nil, ""] -> []
            title -> [{start(link.node), link.label, link.fragment, Html.parse(title)}]
          end

        true ->
          []
      end
    end)
    |> collect(shared(links))
  end

  # When one element holds several notes they can't be told apart.
  defp shared(links) do
    pairs =
      for %{target: {_, _} = target} = link <- links,
          note = container(target),
          start(note) > start(link.node),
          uniq: true,
          do: {link.fragment, start(note)}

    pairs
    |> Enum.frequencies_by(&elem(&1, 1))
    |> Enum.filter(fn {_, count} -> count > 1 end)
    |> MapSet.new(&elem(&1, 0))
  end

  defp collect(uses, shared) do
    uses = Enum.reject(uses, fn {_, _, note, _} -> note in shared end)
    ids = uses |> Enum.map(&elem(&1, 2)) |> Enum.uniq() |> Enum.with_index(1) |> Map.new()

    %{
      markers:
        uses
        |> Enum.with_index(1)
        |> Enum.group_by(
          fn {{at, _, _, _}, _} -> at end,
          fn {{_, label, note, _}, id} -> %{id: "#{id}", label: label, note: ids[note]} end
        ),
      notes:
        for({_, label, note, content} <- Enum.reverse(uses), into: %{}) do
          {ids[note], %{label: label, content: content}}
        end,
      removed: ids |> Map.keys() |> MapSet.new()
    }
  end

  defp label(text) do
    case Regex.run(@label, text) do
      [_, label] -> label
      nil -> nil
    end
  end

  # A number that links down the page could also be a table of contents.
  defp evidence?({_, _, children} = node, parents, fragment) do
    near = Enum.take(parents, 2)

    Html.find(children, ["sup"]) != [] or Enum.any?(near, &(elem(&1, 0) == "sup")) or
      Enum.any?([fragment | Enum.map(~w(class id role rel), &Html.attr(node, &1))], fn value ->
        is_binary(value) and value =~ @evidence
      end)
  end

  # The link's fragment, if it points into this same article.
  defp fragment(link, url) do
    with href when is_binary(href) <- Html.attr(link, "href"),
         [page, fragment] when fragment != "" <- String.split(String.trim(href), "#", parts: 2),
         true <- page == "" or same_page?(page, url) do
      decode(fragment)
    else
      _ -> nil
    end
  end

  defp same_page?(page, url) do
    resolved = Url.resolve(page, url)
    resolved != nil and Url.key(resolved) == Url.key(url)
  end

  defp decode(fragment) do
    decoded = URI.decode(fragment)
    if String.valid?(decoded), do: decoded, else: fragment
  rescue
    _ -> fragment
  end

  # The element that holds the whole note, given the one its marker links to.
  defp container({node, parents}) do
    near = Enum.take([node | parents], 4)
    written? = &(Html.word_count([&1]) > 0)

    if not Enum.any?(near, &(elem(&1, 0) in @headings)) do
      Enum.find(near, &(elem(&1, 0) == "li" and written?.(&1))) ||
        Enum.find(near, &(elem(&1, 0) in @containers and written?.(&1)))
    end
  end

  ## Notes written as plain text: "[1]" in the article, "[1] ..." at the end

  defp plain(elements) do
    definitions =
      for {{tag, _, children} = node, _} <- elements,
          tag in ["p", "li", "div"],
          Html.find(children, ["p", "li", "div"]) == [],
          [_, label] <- [Regex.run(~r/\A\s*\[(\d{1,2})\]\s*\S/u, Html.text(children))],
          do: {label, node}

    labels = Enum.map(definitions, &elem(&1, 0))

    # Repeated numbers mean several texts in one, such as a mail thread.
    if labels == Enum.uniq(labels) do
      uses =
        for {{tag, _, children} = node, parents} <- elements,
            tag not in ["a" | @code] and not Enum.any?(parents, &(elem(&1, 0) in ["a" | @code])),
            text <- children,
            is_binary(text),
            [_, label] <- Regex.scan(~r/\[(\d{1,2})\]/, text),
            {_, note} <- [List.keyfind(definitions, label, 0)],
            start(node) < start(note),
            uniq: true,
            do: {{start(node), label}, label, start(note), elem(note, 2)}

      collect(uses, MapSet.new())
    else
      collect([], MapSet.new())
    end
  end

  ## Rewriting the tree

  # Swaps markers for placeholders, and notes for `:gone`. `label` is set inside
  # a note, where links back to the marker go too.
  defp rewrite(nodes, found, label, url, parent \\ nil) do
    Enum.map(nodes, fn
      {tag, [{:range, {at, _}} | attrs], children} = node ->
        cond do
          markers = found.markers[at] -> placeholder(hd(markers))
          at in found.removed -> :gone
          label && tag == "a" && back_link?(node, url) -> back_link(node, label)
          true -> {tag, attrs, rewrite(children, found, label, url, at)}
        end

      text when is_binary(text) and parent != nil ->
        Regex.replace(~r/\[(\d{1,2})\]/, text, fn whole, number ->
          case found.markers[{parent, number}] do
            [marker] -> placeholder(marker)
            nil -> whole
          end
        end)

      other ->
        other
    end)
  end

  defp placeholder(marker), do: "FNREF#{marker.id}X"

  defp back_link?({_, _, children} = link, url) do
    text = Html.text(children)
    fragment(link, url) != nil and (text =~ @back_link or label(text) != nil)
  end

  # A note may start with its number as the link back; `drop_label/2` removes it.
  defp back_link({_, _, children}, label),
    do: if(label(Html.text(children)) == label, do: label, else: "")

  # Removes what the notes leave behind: empty lists, rules and "Footnotes" headings.
  defp prune(nodes) do
    nodes
    |> prune_list()
    |> Enum.reject(&(&1 == :gone))
  end

  defp prune_list(nodes) do
    nodes
    |> Enum.map(fn
      {tag, attrs, children} ->
        children = prune_list(children)

        if :gone in children and Enum.all?(children, &leftover?/1),
          do: :gone,
          else: {tag, attrs, Enum.reject(children, &(&1 == :gone))}

      other ->
        other
    end)
    |> Enum.reduce([], fn
      :gone, done -> [:gone | Enum.drop_while(done, &leftover?/1)]
      node, done -> [node | done]
    end)
    |> Enum.reverse()
  end

  defp leftover?(:gone), do: true
  defp leftover?({"hr", _, _}), do: true

  defp leftover?({tag, _, children}) when tag in @headings,
    do: Html.text(children) =~ @list_heading

  defp leftover?({_, _, _}), do: false
  defp leftover?(text) when is_binary(text), do: String.trim(text) == ""
  defp leftover?(_), do: true

  # The number is printed anyway, so "1. ", "[1] " and the like are dropped.
  defp drop_label(nodes, label) do
    escaped = Regex.escape(label)
    leaf = nodes |> leaves() |> Enum.find("", &(String.trim(&1) != ""))
    text = nodes |> leaves() |> Enum.join()

    pattern =
      if String.trim(leaf) == label,
        do: ~r/\A\s*#{escaped}\s*[.:)]?\s*/u,
        else: ~r/\A\s*([\[(]\s*#{escaped}\s*[\])][.:]?|#{escaped}[.:)](?=\s))\s*/u

    case Regex.run(pattern, text) do
      [match | _] -> nodes |> drop_text(String.length(match)) |> elem(0)
      nil -> nodes
    end
  end

  defp leaves(nodes) do
    Enum.flat_map(nodes, fn
      text when is_binary(text) -> [text]
      {_, _, children} -> leaves(children)
      _ -> []
    end)
  end

  defp drop_text(nodes, count) do
    Enum.map_reduce(nodes, count, fn
      node, 0 ->
        {node, 0}

      text, count when is_binary(text) ->
        {String.slice(text, count..-1//1), max(0, count - String.length(text))}

      {tag, attrs, children}, count ->
        {children, count} = drop_text(children, count)
        {{tag, attrs, children}, count}

      other, count ->
        {other, count}
    end)
  end

  ## Typesetting

  @doc """
  Replaces the stored form with nodes for `RemarkableFeed.Markup`:

    * `:footnote` holds a note, to be printed at the bottom of the page
    * `:footnote_again` is a later marker for the same note
    * `:endnote_marker` links to a note that is too big for that
    * `:endnotes` holds those notes, at the end of the article

  The tags are atoms, which HTML can't produce.
  """
  def place(tree) do
    {body, notes} = split(tree)
    {body, state} = place(body, %{notes: notes, seen: MapSet.new(), queue: []})
    {items, state} = place_queue(state, [])

    # Notes whose marker is missing are still worth printing.
    lost = for {id, content} <- Enum.sort(notes), id not in state.seen, do: {id, "•", content}
    seen = MapSet.new(notes, &elem(&1, 0))
    {lost, _} = place_queue(%{state | seen: seen, queue: Enum.reverse(lost)}, [])

    case items ++ lost do
      [] -> body
      items -> body ++ [{:endnotes, [], items}]
    end
  end

  defp split(tree) do
    {sections, body} = Enum.split_with(tree, &section?/1)

    notes =
      for {_, _, [{"ol", _, items}]} <- sections,
          {"li", [{"id", "fn-" <> id}], content} <- items,
          into: %{},
          do: {String.to_integer(id), content}

    {body, notes}
  end

  defp section?({"section", _, _} = node), do: Html.attr(node, "role") == "doc-endnotes"
  defp section?(_), do: false

  defp place(nodes, state) do
    {nodes, state} = Enum.map_reduce(nodes, state, &place_node/2)
    {List.flatten(nodes), state}
  end

  # Code is printed exactly as written, so its markers follow it.
  defp place_node({tag, attrs, children}, state) when tag in @code do
    {children, markers} = lift_markers(children)
    {markers, state} = place(markers, state)
    {[{tag, attrs, children} | markers], state}
  end

  defp place_node({tag, attrs, children} = node, state) do
    case marker(node, state.notes) do
      nil ->
        {children, state} = place(children, state)
        {{tag, attrs, children}, state}

      {id, label} ->
        place_marker(id, label, state)
    end
  end

  defp place_node(other, state), do: {other, state}

  defp place_marker(id, label, state) do
    content = state.notes[id]
    first? = id not in state.seen
    state = update_in(state.seen, &MapSet.put(&1, id))
    attrs = [{"id", "#{id}"}, {"label", label}]

    cond do
      big?(content) ->
        queue = if first?, do: [{id, label, content} | state.queue], else: state.queue
        {{:endnote_marker, [{"first", first?} | attrs], []}, %{state | queue: queue}}

      first? ->
        {content, state} = place(content, state)
        {{:footnote, attrs, content}, state}

      true ->
        {{:footnote_again, attrs, []}, state}
    end
  end

  # Big notes may hold markers for more notes, which join the queue.
  defp place_queue(%{queue: []} = state, done), do: {Enum.reverse(done), state}

  defp place_queue(%{queue: queue} = state, done) do
    {items, state} =
      queue
      |> Enum.reverse()
      |> Enum.map_reduce(%{state | queue: []}, fn {id, label, content}, state ->
        {content, state} = place(content, state)
        {{:endnote, [{"id", "#{id}"}, {"label", label}], content}, state}
      end)

    place_queue(state, Enum.reverse(items) ++ done)
  end

  defp big?(content),
    do: Html.word_count(content) > @max_words or Html.find(content, ~w(img table pre)) != []

  defp marker({"a", _, children} = node, notes) do
    with "doc-noteref" <- Html.attr(node, "role"),
         "#fn-" <> id <- Html.attr(node, "href"),
         {id, ""} <- Integer.parse(id),
         true <- is_map_key(notes, id) do
      {id, Html.text(children)}
    else
      _ -> nil
    end
  end

  defp marker(_, _), do: nil

  defp lift_markers(nodes) do
    Enum.flat_map_reduce(nodes, [], fn
      {"a", _, _} = node, markers ->
        if Html.attr(node, "role") == "doc-noteref",
          do: {[], markers ++ [node]},
          else: {[node], markers}

      {tag, attrs, children}, markers ->
        {children, more} = lift_markers(children)
        {[{tag, attrs, children}], markers ++ more}

      other, markers ->
        {[other], markers}
    end)
  end
end
