# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_migration/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsMigration.Html.Nesting do
  @moduledoc """
  Whether a page's nesting is within the limits of `MishkaCmsMigration.Html`, told from its bytes in one walk.

  The walk keeps the elements that are open, by the rules of the HTML standard
  (https://html.spec.whatwg.org/multipage/parsing.html): an end tag that may be left out, a `<b>` that goes on in
  the next paragraph, a table's cells. Where the standard has a case this walk does not follow, an element stays open
  here, so a page with many faults is mostly counted a little deeper than a parser makes it.

  An entry of the stack is `{name, kind}`. The kinds:

    * `:part` a part of a table in its place, and `:cell` a cell of one: only these close each other;
    * `{:mark, tag}` a formatting element. It stays until its own end tag, or its cell's. One that outlived what it
      stood in is `{:again, tag}`: a parser opens it again with the next word;
    * `:svg` the root of a drawing or a formula, and inside one `:drawn`, or `:page` where it may hold HTML again;
    * `:unsure` one that may be closed already, such as a paragraph before a table. What is opened in it stays;
    * `:other` everything else.
  """

  @deepest 1_000
  @most 1_000_000_000

  # What each costs, in nanoseconds of a slow machine.
  @a_tag 300
  @a_level 25
  @a_look 60
  @a_stray 1_200
  @a_mark_again 1_000
  @an_attribute_pair 3

  @roots ~w(html head body frame)
  @void ~w(area base basefont bgsound br col embed hr image img input keygen link meta param source track wbr)
  @texts ~w(script style title textarea xmp iframe noembed noframes)
  @marks ~w(a b big code em font i nobr s small strike strong tt u)
  @headings ~w(h1 h2 h3 h4 h5 h6)
  @sections ~w(tbody thead tfoot)
  @rows ~w(tr tbody thead tfoot table)
  @cells ~w(td th)
  @parts ~w(caption colgroup) ++ @sections ++ ["tr" | @cells]
  @drawings ~w(svg math)

  @closes_p ~w(address article aside blockquote center details dialog dir div dl fieldset figcaption figure footer form
               header hgroup hr listing main menu nav ol p plaintext pre search section summary ul xmp li dd dt) ++
              @headings
  @scope ~w(applet caption frameset table td th marquee object select template)
  @around_p ["button" | @scope]
  @objects ~w(applet caption marquee object template)
  @apart ~w(template frameset)
  @left_out ~w(p li dd dt option optgroup rb rp rt rtc)
  @special ~w(address applet article aside blockquote button caption center colgroup dd details dir div dl dt fieldset
              figcaption figure footer form frameset header hgroup li listing main marquee menu nav noscript object ol p
              plaintext pre search section select summary table tbody td template tfoot th thead tr ul) ++
             @headings
  @before_li @special -- ~w(address div p li)
  @before_dd @special -- ~w(address div p dd dt)
  @scoped ~w(address article aside blockquote button center details dialog dir div dl fieldset figcaption figure footer
             header hgroup listing main menu nav ol pre search section summary ul applet marquee object select template
             p li dd dt)

  # Inside a drawing these end it, and HTML goes on.
  @ends_drawing ~w(b big blockquote body br center code dd div dl dt em embed font h1 h2 h3 h4 h5 h6 head hr i img li
                   listing menu meta nobr ol p pre ruby s small span strong strike sub sup table tt u ul var)
  @pages %{"svg" => ~w(foreignobject desc title), "math" => ~w(mi mo mn ms mtext)}

  @start %{
    stack: [],
    depth: 0,
    spent: 0,
    drawings: 0,
    form: nil,
    ended?: false,
    lost?: false,
    again?: false,
    root_attributes: 0
  }

  @doc """
  Whether a parser reads `html` in a moment.

      iex> MishkaCmsMigration.Html.Nesting.allowed?("<ul><li>One<li>Two</ul>")
      true
      iex> MishkaCmsMigration.Html.Nesting.allowed?(String.duplicate("<ul><li>", 2_000))
      false
  """
  @spec allowed?(binary()) :: boolean()
  def allowed?(html), do: deepest(html) != :over

  @doc """
  The most elements that are open at once, or `:over` for a page over a limit.

      iex> MishkaCmsMigration.Html.Nesting.deepest("<div><p>One<p>Two</div><p>Three")
      2
  """
  @spec deepest(binary()) :: non_neg_integer() | :over
  def deepest(html) do
    signs = :binary.compile_pattern(["<", <<0>>])
    walk(html, signs, @start, 0)
  end

  defp walk(_html, _signs, %{depth: depth, spent: spent}, _deepest)
       when depth > @deepest or spent > @most,
       do: :over

  defp walk(html, signs, state, deepest) do
    deepest = max(deepest, state.depth)

    case :binary.match(html, signs) do
      :nomatch ->
        deepest

      {at, 1} ->
        <<_text::binary-size(^at), sign, rest::binary>> = html

        case sign(sign, rest, state) do
          {rest, state} -> walk(rest, signs, state, deepest)
          :done -> deepest
          :over -> :over
        end
    end
  end

  defp sign(?<, <<letter, _rest::binary>> = rest, state)
       when letter in ?a..?z or letter in ?A..?Z do
    with {name, attributes, closed?, after_tag} <- tag(rest) do
      raw = binary_part(rest, 0, byte_size(rest) - byte_size(after_tag))
      state = state |> spend(@a_tag + @a_level * state.depth) |> attributes(name, attributes)
      start(name, raw, closed?, after_tag, state)
    end
  end

  defp sign(?<, <<"/", letter, _rest::binary>> = rest, state)
       when letter in ?a..?z or letter in ?A..?Z do
    <<"/", named::binary>> = rest

    with {name, attributes, _closed?, after_tag} <- tag(named) do
      state = state |> spend(@a_tag + @a_level * state.depth) |> attributes(name, attributes)
      {after_tag, finish(name, state)}
    end
  end

  defp sign(?<, <<"!--", rest::binary>>, state), do: comment(rest, state)

  defp sign(?<, <<"![CDATA[", rest::binary>>, %{drawings: drawings} = state) when drawings > 0 do
    case cut(rest, "]]>") do
      :done -> if rest =~ "<", do: :over, else: :done
      {said, rest} -> if said =~ "<", do: :over, else: {rest, state}
    end
  end

  defp sign(?<, <<sign, rest::binary>>, state) when sign in [?!, ??, ?/],
    do: with({_gone, rest} <- cut(rest, ">", sign), do: {rest, spend(state, @a_stray)})

  defp sign(_sign, rest, state), do: {rest, spend(state, @a_stray)}

  # "</>" and "<!>" end at once.
  defp cut(rest, pattern, _sign), do: cut(rest, pattern)

  defp cut(text, pattern) do
    case :binary.split(text, pattern) do
      [said, rest] -> {said, rest}
      [_no_end] -> :done
    end
  end

  defp comment(<<">", rest::binary>>, state), do: {rest, spend(state, @a_tag)}
  defp comment(<<"->", rest::binary>>, state), do: {rest, spend(state, @a_tag)}

  defp comment(rest, state) do
    case :binary.match(rest, ["-->", "--!>"]) do
      {at, size} ->
        <<_said::binary-size(^at + ^size), rest::binary>> = rest
        {rest, spend(state, @a_tag)}

      :nomatch ->
        :done
    end
  end

  defp spend(state, cost), do: %{state | spent: state.spent + cost}

  # A parser looks each attribute up among those before it. Each `<body>` adds its own to the first.
  defp attributes(state, _name, 0), do: state

  defp attributes(state, name, count) when name in ["html", "body"] do
    all = state.root_attributes + count
    spend(%{state | root_attributes: all}, @an_attribute_pair * all * count)
  end

  defp attributes(state, _name, count), do: spend(state, @an_attribute_pair * count * count)

  # A tag

  # The name of a tag in small letters, the number of its attributes, whether it ends in "/>" and what is after it.
  defp tag(text) do
    size = name_size(text, 0)
    <<name::binary-size(^size), rest::binary>> = text

    with {count, closed?, rest} <- before(rest, 0),
         do: {String.downcase(name, :ascii), count, closed?, rest}
  end

  defguardp is_space(sign) when sign in [?\s, ?\t, ?\n, ?\r, ?\f]

  defp name_size(<<sign, _rest::binary>>, size) when is_space(sign) or sign in [?/, ?>], do: size
  defp name_size(<<_sign, rest::binary>>, size), do: name_size(rest, size + 1)
  defp name_size(<<>>, size), do: size

  defp before(<<sign, rest::binary>>, count) when is_space(sign), do: before(rest, count)
  defp before(<<"/>", rest::binary>>, count), do: {count, true, rest}
  defp before(<<"/", rest::binary>>, count), do: before(rest, count)
  defp before(<<">", rest::binary>>, count), do: {count, false, rest}
  defp before(<<_sign, rest::binary>>, count), do: named(rest, count + 1)
  defp before(<<>>, _count), do: :done

  defp named(<<sign, rest::binary>>, count) when is_space(sign), do: after_name(rest, count)
  defp named(<<"=", rest::binary>>, count), do: before_value(rest, count)
  defp named(<<sign, _rest::binary>> = rest, count) when sign in [?/, ?>], do: before(rest, count)
  defp named(<<_sign, rest::binary>>, count), do: named(rest, count)
  defp named(<<>>, _count), do: :done

  defp after_name(<<sign, rest::binary>>, count) when is_space(sign), do: after_name(rest, count)
  defp after_name(<<"=", rest::binary>>, count), do: before_value(rest, count)
  defp after_name(rest, count), do: before(rest, count)

  defp before_value(<<sign, rest::binary>>, count) when is_space(sign),
    do: before_value(rest, count)

  defp before_value(<<quote, rest::binary>>, count) when quote in [?", ?'],
    do: with({_value, rest} <- cut(rest, <<quote>>), do: before(rest, count))

  defp before_value(rest, count), do: value(rest, count)

  defp value(<<sign, rest::binary>>, count) when is_space(sign), do: before(rest, count)
  defp value(<<">", _rest::binary>> = rest, count), do: before(rest, count)
  defp value(<<_sign, rest::binary>>, count), do: value(rest, count)
  defp value(<<>>, _count), do: :done

  # A start tag

  defp start("plaintext", _raw, _closed?, rest, %{drawings: 0} = state),
    do: if(framed?(state), do: {rest, push(state, {"plaintext", :other})}, else: :done)

  defp start(name, _raw, closed?, rest, state) when name in @texts do
    drawn? = state.drawings > 0

    cond do
      drawn? and closed? and drawing?(state) -> {rest, state}
      drawn? or (name != "noframes" and framed?(state)) -> text(name, rest, state)
      name == "script" -> script(rest, :code, state)
      true -> with {_said, rest} <- until_end(rest, name), do: {rest, make_room(name, state)}
    end
  end

  # Its modes leave out what stands between the columns, so nothing tells where a text begins.
  defp start(name, _raw, _closed?, _rest, %{stack: [{"template", _kind} | _stack]})
       when name in ["col", "colgroup"],
       do: :over

  defp start(name, raw, closed?, rest, state), do: {rest, open(name, raw, closed?, state)}

  defp in_template?(%{stack: stack}), do: List.keymember?(stack, "template", 0)
  defp framed?(%{stack: stack}), do: List.keymember?(stack, "frameset", 0)

  # In a drawing and between frames a text is read as markup. With none in it, both readings are the same.
  defp text(name, rest, state) do
    {said, rest} = with :done <- until_end(rest, name), do: {rest, ""}

    case said |> String.replace(["<![CDATA[", "]]>"], "") |> String.contains?("<") do
      true -> :over
      false -> {rest, state}
    end
  end

  defp until_end(rest, name, from \\ 0) do
    case :binary.match(rest, "</", scope: {from, byte_size(rest) - from}) do
      :nomatch ->
        :done

      {at, 2} ->
        case ends?(rest, at + 2, name) do
          true -> {binary_part(rest, 0, at), after_end(rest, at + 2)}
          false -> until_end(rest, name, at + 2)
        end
    end
  end

  defp ends?(text, at, name) do
    size = byte_size(name)

    case text do
      <<_before::binary-size(^at), named::binary-size(^size), sign, _rest::binary>>
      when is_space(sign) or sign in [?/, ?>] ->
        String.downcase(named, :ascii) == name

      _other ->
        false
    end
  end

  defp after_end(text, at) do
    <<_before::binary-size(^at), rest::binary>> = text

    case tag(rest) do
      {_name, _count, _closed?, rest} -> rest
      :done -> ""
    end
  end

  # A script may hold "<!--" and then another "<script>", whose end is not its own.
  defp script(rest, mode, state) do
    case Regex.run(~r/<!(?=--)|-->|<\/?script(?=[\s\/>])/i, rest, return: :index) do
      nil ->
        :done

      [{at, size}] ->
        <<_said::binary-size(^at), sign::binary-size(^size), after_sign::binary>> = rest

        case {String.downcase(sign, :ascii), mode} do
          {"</script", :twice} ->
            script(after_sign, :comment, state)

          {"</script", _mode} ->
            {after_end(rest, at + 2), state}

          {"<!", :code} ->
            script(after_sign, :comment, state)

          {"-->", _mode} ->
            script(after_sign, :code, state)

          {"<script", :comment} ->
            script(after_sign, :twice, state)

          _nothing ->
            script(after_sign, mode, state)
        end
    end
  end

  defp open(name, _raw, closed?, %{drawings: drawings} = state) when drawings > 0,
    do: draw(name, closed?, state)

  defp open(name, _raw, _closed?, state) when name in @roots, do: state

  defp open("hr", _raw, _closed?, state),
    do: state |> leave(["p"], @around_p) |> maybe_ended()

  # A parser opens one form at a time and passes over the next, but not in a template.
  defp open("form", _raw, _closed?, state) do
    cond do
      in_template?(state) ->
        state |> maybe_no_paragraph() |> push({"form", :other})

      state.form ->
        state

      true ->
        form = state.spent
        state |> leave(["p"], @around_p) |> Map.put(:form, form) |> push({"form", form})
    end
  end

  defp open("input", _raw, _closed?, state), do: leave(state, ["select"], @scope)
  defp open(name, _raw, _closed?, state) when name in @void, do: state
  defp open(name, _raw, true, state) when name in @drawings, do: state
  defp open(name, _raw, _closed?, state) when name in @drawings, do: push(state, {name, :svg})

  # A second `<select>` ends the first and opens none.
  defp open("select", _raw, _closed?, state) do
    case leave(state, ["select"], @scope) do
      %{depth: depth} = left when depth < state.depth -> left
      _no_other -> push(state, {"select", :other})
    end
  end

  defp open(name, raw, _closed?, state) when name in @marks do
    state = if name in ["a", "nobr"], do: state |> unmark(name) |> doubt(name), else: state
    push(%{state | stack: thrice(state.stack, raw)}, {name, {:mark, raw}})
  end

  defp open("table", _raw, _closed?, state) do
    {inside, place, state} =
      split(state, fn {name, kind} -> kind in [:part, :cell] or name in @apart end)

    case place do
      [{name, :part} | _stack] when name != "caption" ->
        state |> leave(["table"], @apart) |> push({"table", :part})

      # A row with no table around it, as a template may hold: a parser may pass over this table.
      _not_in_a_table ->
        kind = if Enum.any?(inside, &(elem(&1, 0) in @parts)), do: :other, else: :part
        state |> maybe_no_paragraph() |> push({"table", kind})
    end
  end

  defp open(name, _raw, _closed?, state) when name in @parts do
    above = above(name)
    here? = fn {held, kind} -> held in @apart or (kind == :part and held in above) end
    kind = if name in @cells, do: :cell, else: :part

    case split(state, here?) do
      {inside, [{_name, :part} | _stack] = stack, state} ->
        state |> keep(inside, stack) |> push({name, kind})

      {_inside, _stack, state} ->
        alone(name, state)
    end
  end

  defp open(name, _raw, _closed?, state) do
    push(make_room(name, state), {name, :other})
  end

  # What a part of a table stands in.
  defp above(name) when name in @cells, do: @rows
  defp above("tr"), do: ["table" | @sections]
  defp above(_section), do: ["table"]

  # Outside a table a parser passes over a part of one; in a template it may stand alone.
  defp alone(name, state) do
    if in_template?(state) or List.keymember?(state.stack, "table", 0),
      do: push(state, {name, :other}),
      else: state
  end

  # What the start of `name` closes.
  defp make_room("li", state), do: state |> leave(["li"], @before_li) |> leave(["p"], @around_p)

  defp make_room(name, state) when name in ["dd", "dt"],
    do: state |> leave(["dd", "dt"], @before_dd) |> leave(["p"], @around_p)

  defp make_room("button", state), do: leave(state, ["button"], @scope)

  defp make_room(name, state) when name in @headings,
    do: state |> leave(["p"], @around_p) |> end_top(@headings)

  defp make_room(name, state) when name in @closes_p, do: leave(state, ["p"], @around_p)

  defp make_room(name, state) when name in ["option", "optgroup"],
    do: state |> end_top(["option"]) |> maybe_ended()

  defp make_room(name, state) when name in ~w(rb rp rt rtc), do: maybe_ended(state)
  defp make_room(_name, state), do: state

  # Ends the last one opened when it is of `names`. A mark that goes on may stand in it again, then it is not the last.
  defp end_top(%{stack: [{top, _kind} | stack]} = state, names) do
    cond do
      top not in names ->
        state

      state.again? and Enum.any?(stack, &match?({_name, {:again, _tag}}, &1)) ->
        %{state | stack: [{top, :unsure} | stack]}

      true ->
        %{state | stack: stack, depth: state.depth - 1, again?: false}
    end
  end

  defp end_top(state, _names), do: state

  # Only some pages let a table close the paragraph before it, by their doctype.
  defp maybe_no_paragraph(state) do
    case split(state, fn {name, _kind} -> name == "p" or name in @around_p end) do
      {inside, [{"p", _kind} | stack], state} ->
        %{state | stack: inside ++ [{"p", :unsure} | stack]}

      {_inside, _stack, state} ->
        state
    end
  end

  # Some tags end what is open at the top, when they are where they belong.
  defp maybe_ended(%{stack: stack} = state) do
    {top, stack} = Enum.split_while(stack, fn {name, _kind} -> name in @left_out end)
    %{state | stack: Enum.map(top, fn {name, _kind} -> {name, :unsure} end) ++ stack}
  end

  defp push(state, {_name, kind} = entry) do
    drawings = if kind == :svg, do: state.drawings + 1, else: state.drawings
    %{state | stack: [entry | state.stack], depth: state.depth + 1, drawings: drawings}
  end

  # Of the same mark more than three times, a parser carries on three.
  defp thrice(stack, raw) do
    case Enum.count(stack, &match?({_name, {_mark, ^raw}}, &1)) do
      count when count < 3 ->
        stack

      _more ->
        {newer, [{name, _mark} | older]} =
          stack
          |> Enum.with_index()
          |> Enum.filter(&match?({{_name, {_mark, ^raw}}, _at}, &1))
          |> Enum.at(2)
          |> then(fn {_entry, at} -> Enum.split(stack, at) end)

        newer ++ [{name, :other} | older]
    end
  end

  # An end tag

  # It ends the form that was opened last, wherever that stands, and no other.
  defp finish("form", %{drawings: 0, stack: stack} = state) do
    template? = in_template?(state)

    case stack do
      [{"form", form} | stack] when template? or form == state.form ->
        %{state | stack: stack, depth: state.depth - 1, form: if(template?, do: state.form)}

      _not_the_last ->
        %{state | form: if(template?, do: state.form)} |> maybe_ended() |> stray()
    end
  end

  defp finish(name, %{stack: [{name, kind} | stack]} = state) do
    drawings = if kind == :svg, do: state.drawings - 1, else: state.drawings

    %{
      state
      | stack: stack,
        depth: state.depth - 1,
        drawings: drawings,
        ended?: state.ended? and drawings > 0
    }
  end

  defp finish(name, %{drawings: drawings} = state) when drawings > 0, do: drawn(name, state)
  defp finish(name, state) when name in @roots, do: state
  defp finish(name, state) when name in @marks, do: unmark(state, name)
  # Any word between the columns ends them already.
  defp finish("colgroup", state), do: stray(state)
  defp finish("template", state), do: leave(state, ["template"], [])
  defp finish("table", state), do: leave(state, ["table"], @apart, [:part])

  defp finish(name, state) when name in @parts,
    do: leave(state, [name], ["table" | @apart], [:part, :cell])

  defp finish(name, state) when name in @headings, do: leave(state, @headings, @scope)

  defp finish(name, state) when name in @scoped do
    more = %{"p" => ["button"], "li" => ["ol", "ul"]}
    leave(state, [name], @scope ++ Map.get(more, name, []))
  end

  defp finish(name, state) when name in @special, do: stray(state)
  defp finish(name, state), do: leave(state, [name], @special)

  defp stray(state), do: spend(state, @a_stray)

  # Closes the nearest of `names` and all inside it, unless one of `walls` stands before it.
  defp leave(state, names, walls, kinds \\ nil) do
    case Enum.any?(names, &List.keymember?(state.stack, &1, 0)) do
      true -> nearest(state, names, walls, kinds)
      false -> stray(state)
    end
  end

  defp nearest(state, names, walls, kinds) do
    here? = fn {name, kind} -> name in names and (kinds == nil or kind in kinds) end

    {inside, rest, state} = split(state, &(here?.(&1) or elem(&1, 0) in walls))

    with [{_name, kind} = entry | stack] <- rest, true <- here?.(entry) do
      if kind == :unsure,
        do: %{state | stack: in_doubt(inside) ++ stack, depth: state.depth - 1},
        else: keep(state, inside ++ [entry], stack)
    else
      _behind_a_wall -> stray(state)
    end
  end

  # What stays open by guess: its end tag closes it alone, and nothing that was opened in it later.
  defp in_doubt(inside) do
    Enum.map(inside, fn
      {name, :other} -> {name, :unsure}
      entry -> entry
    end)
  end

  defp split(state, here?) do
    {inside, rest} = Enum.split_while(state.stack, &(not here?.(&1)))
    {inside, rest, spend(state, @a_look * length(inside))}
  end

  # Of what was open above `stack` only the marks go on. A cell ends its own, unless an object in it stands between.
  defp keep(state, inside, stack) do
    {marks, _object?} =
      Enum.reduce(inside, {[], false}, fn
        {_name, :cell}, {_marks, false} -> {[], false}
        {name, _kind}, {marks, _object?} when name in @objects -> {marks, true}
        entry, {marks, object?} -> {if(mark?(entry), do: [entry | marks], else: marks), object?}
      end)

    lost? =
      state.lost? or (match?([_inner, _closed | _more], inside) and unclosed_object?(inside))

    go_on(%{state | lost?: lost?}, Enum.reverse(marks), stack)
  end

  # An object that another tag closed still keeps a parser from the marks before it.
  defp unclosed_object?(inside),
    do: inside |> Enum.drop(-1) |> Enum.any?(&(elem(&1, 0) in ~w(applet marquee object)))

  defp go_on(state, stays, stack) do
    stays =
      Enum.map(stays, fn
        {name, {_mark, tag}} -> {name, {:again, tag}}
        block -> block
      end)

    stack = stays ++ stack

    spend(
      %{state | stack: stack, depth: length(stack), again?: state.again? or stays != []},
      @a_mark_again * length(stays)
    )
  end

  # A mark ends where it stands. The blocks and marks opened in it stay. Over more than a few blocks a parser leaves it.
  defp unmark(%{lost?: true} = state, _name), do: stray(state)

  defp unmark(state, name) do
    if List.keymember?(state.stack, name, 0), do: end_mark(state, name), else: stray(state)
  end

  defp end_mark(state, name) do
    case split(state, fn {held, _kind} -> held == name or held in @scope end) do
      {inside, [{^name, {:again, _tag}} | stack], state} ->
        go_on(state, inside, stack)

      {inside, [{^name, _mark} | stack], state} ->
        stays = Enum.filter(inside, &(mark?(&1) or block?(&1)))

        if Enum.count(stays, &block?/1) < 7,
          do: go_on(state, stays, stack),
          else: state |> stray() |> doubt(name)

      {_inside, _stack, state} ->
        stray(state)
    end
  end

  # Such marks may be closed by now.
  defp doubt(state, name) do
    case List.keymember?(state.stack, name, 0) do
      true ->
        stack =
          Enum.map(state.stack, fn
            {^name, {:mark, tag}} -> {name, {:again, tag}}
            entry -> entry
          end)

        %{spend(state, @a_look * state.depth) | stack: stack, again?: true}

      false ->
        state
    end
  end

  defp mark?({_name, {_mark, _tag}}), do: true
  defp mark?(_entry), do: false
  defp block?({name, _kind}), do: name in @special

  # A drawing

  defp draw(name, _closed?, state) when name in ~w(br embed hr img meta), do: end_drawing(state)

  defp draw(name, _closed?, state) when name in @ends_drawing,
    do: state |> end_drawing() |> push({name, :other})

  defp draw("frameset", _closed?, state), do: push(state, {"frameset", :other})

  defp draw(name, closed?, state) do
    case {drawing?(state), closed?} do
      {true, true} ->
        state

      {false, _closed?} when name in @drawings ->
        push(state, {name, :svg})

      {_drawing?, _closed?} when name == "annotation-xml" ->
        push(%{state | ended?: true}, {name, :other})

      {true, false} ->
        push(state, {name, if(name in @pages[root(state)], do: :page, else: :drawn)})

      {false, _closed?} ->
        push(state, {name, :other})
    end
  end

  defp end_drawing(state), do: %{state | ended?: state.ended? or drawing?(state)}

  defp drawing?(%{ended?: true}), do: false

  defp drawing?(%{stack: stack}),
    do: match?({_name, :svg}, Enum.find(stack, fn {_name, kind} -> kind in [:svg, :page] end))

  defp root(%{stack: stack}),
    do: Enum.find_value(stack, fn {name, kind} -> kind == :svg && name end)

  # The end of what is open around a drawing may end the drawing too.
  defp drawn(name, %{stack: stack} = state) do
    {drawn, rest} =
      Enum.split_while(stack, &(match?({_name, :drawn}, &1) and elem(&1, 0) != name))

    case rest do
      [{^name, kind} | stack] when kind in [:svg, :drawn] and not state.ended? ->
        drawings = if kind == :svg, do: state.drawings - 1, else: state.drawings
        %{state | stack: stack, depth: state.depth - length(drawn) - 1, drawings: drawings}

      _outside ->
        out? = name in ["p", "br", "form" | @headings] or List.keymember?(stack, name, 0)
        stray(if out?, do: end_drawing(state), else: state)
    end
  end
end
