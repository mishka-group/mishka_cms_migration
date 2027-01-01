# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_migration/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsMigration.Workers.Helpers.Writer do
  @moduledoc """
  What happens to one item once it is decided (`MishkaCmsMigration.Workers.Helpers.Decision`), and
  its entry in the report (`call/3`, answering `MishkaCmsMigration.Report.entry/5`).

  In an import an item to create or update has its content converted (`migration:content:convert`),
  is offered to the plugins (`migration:item:before_import`), is handed to its target's `prepare/3`
  (`MishkaCmsMigration.Target`), which may fetch what the write needs from the source or skip it,
  is written through its target's create or update action (`MishkaCmsMigration.Target`'s
  `writes_to/2` names the resource and the actions) as the admin who pressed Import (a create
  that is a generic action, such as the core Media's `:upload`, is run as one, and an update that is
  an upserting create, such as the core Setting's `:set`, is run as that create), and is recorded
  (`MishkaCmsMigration.MigrationItem`'s `:record`) with the CMS record it was written to, in one
  transaction (`Ash.transact/3`): either the CMS record and its item are both there, or neither is,
  so a retry never meets a CMS record no item remembers. An action's `before_transaction` hook, such
  as the Tailwind check a stylesheet's write runs, so runs inside that transaction by design, and Ash
  is told so (`warn_on_transaction_hooks?: false`). An item skipped or failed is recorded with
  its reason (`:record_outcome`), which keeps what the last write recorded; when even that cannot be
  recorded, the item's entry says it failed, with why. A dry run writes nothing in the CMS: it
  reports the plan and records it on each item (`:record_plan`, its outcome and reason as the
  item's `plan` and `plan_reason`), which leaves alone what an import recorded. An item it would
  create or update is first handed to its target's `waiting/2`, the dry run's stand-in for
  `prepare/3`: one the import's `prepare/3` would leave waiting for a decision, or skip, is planned
  so.

  An item written otherwise than the source has it has its entry and its record say so: its
  target's note (`MishkaCmsMigration.Target`'s `note/2`), then the parts of its content that are left
  out because they weren't read (`"unread_parts: heading"`, the source's `"unread_parts"`), then the
  pieces no plugin converted, kept as escaped text, joined by `"; "`, as in
  `"draft_from_pending; unconverted: acme/callout, gallery"`. A dry run asks no plugin, so it names
  every piece the source left to convert.

  An item whose CMS record an admin archived, and decided to restore
  (`MishkaCmsMigration.Workers.Helpers.Decision`'s `{:restored, …}`), is reported and recorded as
  updated, its note led by `"restored"`. In an import the record is restored as the admin
  (`MishkaCmsMigration.Workers.Helpers.Archived.restore/2`) in the item's own transaction: before
  the write, for an item the source changed, or alone, recording the restored record's
  `updated_at` for an item it did not, so the restore is not mistaken for an admin's edit, and
  keeping the one it had for a record an admin changed before archiving it, or one the CMS already
  held.

  An item that is given a CMS record again after an admin decided on the one deleted for good
  (`"deleted_in_cms"`, `MishkaCmsMigration.Workers.Helpers.Decision`) forgets that decision right
  after it is recorded, in the item's transaction where it has one
  (`MishkaCmsMigration.MigrationItem`'s `:forget_deleted_decision`), one more write for that item
  alone: Import it again holds once, and a later deletion asks again.

  An item connected to a record the CMS already held (`MishkaCmsMigration.Target`'s `existing/2`),
  or mapped to one by an admin, is not written: in an import it is recorded against that record,
  with no `target_updated_at`, as skipped, `"connected"`; a dry run reports it so. An item the
  target's `prepare/3` finds to be a record the CMS holds (`{:connected, record, reason}`) is
  recorded the same way, as skipped with `reason`. What the target's `recorded/2` answers is
  recorded on the item of a record written. An item whose
  conflict waits for an admin's decision is not written either: it is recorded as `:undecided`,
  with the conflict as its reason, and the next run asks again.

  The target is handed the item's decisions (`MishkaCmsMigration.Target`'s context, `decisions`),
  so what an admin decided on a conflict holds for its note and its write, and what its
  `existing/2` found for the item's write in its read of the page (`prepared`), so its note and its
  write need not read it again.

  An item with a parent (`MishkaCmsMigration.Source.Item`'s `parent`), which the walk settles
  first, is written under the CMS record its parent's item recorded: the target is handed that
  record's id as its context's `parent_id`. When the parent has none — it waits for a decision,
  failed, was never written, or the source never listed it — the item is skipped with a reason that
  names the parent and what unblocks it (`MishkaCmsMigration.Workers.Helpers.Needs.parent/2`), read
  from the parent's item this lookup already found, so it is not written out of its place, and the
  run that writes the parent writes it too. A dry run asks the same of an item it would write, once
  its target's `waiting/2` finds nothing the item waits on itself (so every item's own conflict is
  planned, for the admin to decide all of them at once), a parent its walk plans to create or update
  counting as written: it plans the child as the import leaves it. An item an admin decided to import anyway
  (`MishkaCmsMigration.MigrationItem.without_parent?/1`) is written then with no parent, at the
  top level, and its note says so first (`"without_parent: <parent>"`).

  A plugin, a target or the CMS action that raises or exits while an item is converted, offered or
  written fails that item alone, with the exception's message as its reason. One the CMS's policies
  refuse the admin fails as `"forbidden: <kind>"`, "You may not change <kinds> on this site".
  """

  alias Ash.Resource.Info
  alias MishkaCmsMigration.{Events, MigrationItem, Report}
  alias MishkaCmsMigration.Source.Item
  alias MishkaCmsMigration.Targets.Helpers.LanguageUrls
  alias MishkaCmsMigration.Workers.Helpers.{Archived, Needs}

  @restored "restored"
  @deleted "deleted_in_cms"

  @doc """
  Settles `item` by `plan` and answers its entry in the report:

    * `{:created, target, nil, decisions}` or `{:updated, target, record, decisions}` — written
      in an import, reported and recorded as the item's plan in a dry run, with its target's note
      and the pieces of its content left unconverted as its reason, or as what its target's
      `waiting/2` answers instead; `{:created, target, nil, decisions, prepared}` is settled the
      same way, with `prepared`, what the target's `existing/2` found for the write, as its
      context's `prepared`;
    * `{:restored, target, record, decisions, then}` — `record` restored and the item settled as
      `then` says, reported and recorded as updated, with `"restored"` leading its note;
    * `{:connected, target, record}` or `{:mapped, target, record}` — recorded against `record`
      in an import, never written, and reported as skipped, `"connected"`;
    * `{:skipped, reason}`, `{:failed, reason}` or `{:undecided, conflict}` — recorded with its
      reason, as what an import did or as a dry run's plan; an item whose row could not be read
      has only its kind and, when the row named one, its source id, and is recorded only with one;
    * `:duplicate` — the source listed its id before: reported, never recorded.
  """
  @spec call(map(), Item.t(), term()) :: Report.entry()
  def call(_state, %Item{} = item, :duplicate),
    do: Report.entry(item.kind, item.source_id, item.title, :skipped, "duplicate_in_source")

  def call(state, %Item{} = item, {outcome, reason})
      when outcome in [:skipped, :failed, :undecided],
      do: entry(state, item, outcome, reason)

  def call(state, %Item{} = item, {:mapped, target, record}),
    do: call(state, item, {:connected, target, record})

  def call(%{mode: :dry_run} = state, %Item{} = item, {:connected, _target, _record}),
    do: entry(state, item, :skipped, "connected")

  def call(%{mode: :import} = state, %Item{} = item, {:connected, _target, record}) do
    state
    |> recorded(item, %{record | updated_at: nil}, {:skipped, "connected"}, %{})
    |> stored()
    |> entered(item, :skipped, "connected")
  end

  def call(state, %Item{} = item, {outcome, target, record, decisions}),
    do: call(state, item, {outcome, target, record, decisions, nil})

  def call(
        %{mode: :dry_run} = state,
        %Item{} = item,
        {:restored, target, record, decisions, :written}
      ) do
    context = item_context(state, item, record, decisions, nil)
    item |> target.waiting(context) |> planned(state, item, {:restored, target, context})
  end

  def call(
        %{mode: :dry_run} = state,
        %Item{} = item,
        {:restored, _target, _record, _decided, _then}
      ),
      do: entry(state, item, :updated, @restored)

  def call(
        %{mode: :import} = state,
        %Item{} = item,
        {:restored, target, record, decisions, :written}
      ) do
    context = item_context(state, item, record, decisions, nil)
    state |> written(item, {:restored, target, record}, context) |> settled(state, item, :updated)
  end

  def call(%{mode: :import} = state, %Item{} = item, {:restored, target, record, _decided, then}) do
    Ash.transact(target.resources() ++ [MigrationItem], fn ->
      with {:ok, restored} <- Archived.restore(record, state.context),
           do: restored_as(then, state, item, restored)
    end)
    |> stored()
    |> entered(item, :updated, @restored)
  end

  def call(
        %{mode: :dry_run} = state,
        %Item{} = item,
        {outcome, target, record, decisions, prepared}
      ) do
    context = item_context(state, item, record, decisions, prepared)
    item |> target.waiting(context) |> planned(state, item, {outcome, target, context})
  end

  def call(
        %{mode: :import} = state,
        %Item{} = item,
        {outcome, target, record, decisions, prepared}
      ) do
    context = item_context(state, item, record, decisions, prepared)
    state |> written(item, {outcome, target, record}, context) |> settled(state, item, outcome)
  end

  defp planned(nil, state, item, {outcome, target, context}),
    do: state |> parented(item, context) |> parent_planned(state, item, {outcome, target})

  defp planned({waiting, reason}, state, item, _write) when waiting in [:skipped, :undecided],
    do: entry(state, item, waiting, reason)

  defp parent_planned({:ok, context, unparented}, state, item, {outcome, target}),
    do:
      entry(
        state,
        item,
        reported(outcome),
        noted([unparented, note(target, item, context, to_convert(item), outcome)])
      )

  defp parent_planned({:skipped, reason}, state, item, _plan),
    do: entry(state, item, :skipped, reason)

  defp parent_planned({:error, error}, state, item, _plan),
    do: entry(state, item, :failed, Report.reason(error))

  defp settled({:ok, _record, note}, _state, item, outcome),
    do: Report.entry(item.kind, item.source_id, item.title, outcome, note)

  defp settled({:connected, record, reason}, state, item, _outcome),
    do:
      state
      |> recorded(item, %{record | updated_at: nil}, {:skipped, reason}, %{})
      |> stored()
      |> entered(item, :skipped, reason)

  defp settled({:skipped, reason}, state, item, _outcome),
    do: entry(state, item, :skipped, reason)

  defp settled({:undecided, conflict}, state, item, _outcome),
    do: entry(state, item, :undecided, conflict)

  defp settled({:error, %Ash.Error.Forbidden{}}, state, item, _outcome),
    do: entry(state, item, :failed, "forbidden: " <> item.kind)

  defp settled({:error, error}, state, item, _outcome),
    do: entry(state, item, :failed, Report.reason(error))

  defp entry(state, item, outcome, reason),
    do: state |> noted(item, outcome, reason) |> entered(item, outcome, reason)

  defp entered(:ok, item, outcome, reason),
    do: Report.entry(item.kind, item.source_id, item.title, outcome, reason)

  defp entered({:error, error}, item, _outcome, _reason),
    do: Report.entry(item.kind, item.source_id, item.title, :failed, Report.reason(error))

  defp written(state, source_item, {outcome, target, _record} = plan, context) do
    with {:ok, context, unparented} <- parented(state, source_item, context),
         {:ok, item, kept} <- convert(state, source_item),
         {:ok, item} <- Events.before_import(item, reported(outcome), state.run, state.actor),
         note = noted([unparented, note(target, item, context, kept, outcome)]),
         {:ok, written} <-
           target.prepare(item, context, &transacted(state, {source_item, item}, plan, &1, note)) do
      {:ok, written, note}
    end
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, {:exit, reason}}
  end

  defp transacted(state, items, {_outcome, target, _record} = plan, context, note),
    do:
      Ash.transact(target.resources() ++ [MigrationItem], fn ->
        store(state, items, plan, context, note)
      end)

  defp store(state, items, {:restored, target, record}, context, note) do
    with {:ok, restored} <- Archived.restore(record, context),
         do:
           store(
             state,
             items,
             {:updated, target, restored},
             Map.put(context, :record, restored),
             note
           )
  end

  defp store(state, {source_item, item}, {outcome, target, record}, context, note) do
    with {:ok, written} <- write(target, item, record, context),
         {:ok, _item} <-
           recorded(state, source_item, written, {outcome, note}, target.recorded(item, context)) do
      {:ok, written}
    end
  end

  defp stored({:ok, _item}), do: :ok
  defp stored({:error, error}), do: {:error, error}

  defp restored_as(:unchanged, state, item, restored),
    do: recorded(state, item, restored, {:updated, @restored}, %{})

  defp restored_as(:kept, state, item, _restored),
    do: state |> noted(item, :updated, @restored) |> kept_noted()

  defp kept_noted(:ok), do: {:ok, nil}
  defp kept_noted(error), do: error

  defp reported(:restored), do: :updated
  defp reported(outcome), do: outcome

  defp parented(_state, %Item{parent: nil}, context), do: {:ok, context, nil}

  defp parented(state, %Item{kind: kind, parent: parent} = item, context) do
    state.run.source_host
    |> MishkaCmsMigration.items_by_sources(kind, [parent], scope: state.scope)
    |> parent_record(
      parent,
      context,
      MigrationItem.without_parent?(context.decisions[item.source_id])
    )
  end

  defp parent_record({:ok, [%MigrationItem{target_id: id}]}, _parent, context, _without)
       when is_binary(id),
       do: {:ok, %{context | parent_id: id}, nil}

  defp parent_record(
         {:ok, [%MigrationItem{plan: plan, left_out: false}]},
         _parent,
         %{mode: :dry_run} = context,
         _without
       )
       when plan in [:created, :updated],
       do: {:ok, context, nil}

  defp parent_record({:ok, items}, parent, context, true),
    do: {:ok, context, "without_parent: " <> Needs.parent_name(List.first(items), parent)}

  defp parent_record({:ok, items}, parent, _context, false),
    do: {:skipped, items |> List.first() |> Needs.parent(parent)}

  defp parent_record({:error, error}, _parent, _context, _without), do: {:error, error}

  defp write(target, item, record, context) do
    {resource, actions} = target.writes_to(item, context)
    write(resource, actions, target.attrs(item, context), record, context)
  end

  defp write(resource, actions, attrs, nil, context),
    do: resource |> Info.action(actions.create) |> create(resource, attrs, context)

  defp write(resource, actions, attrs, record, context),
    do: resource |> Info.action(actions.update) |> update(record, attrs, context)

  defp update(%{type: :create} = upsert, %resource{}, attrs, context),
    do: create(upsert, resource, attrs, context)

  defp update(%{name: name}, record, attrs, context),
    do: record |> Ash.Changeset.for_update(name, attrs, as(context)) |> Ash.update()

  defp create(%{type: :action, name: name}, resource, attrs, context),
    do: resource |> Ash.ActionInput.for_action(name, attrs, as(context)) |> Ash.run_action()

  defp create(%{name: name}, resource, attrs, context),
    do: resource |> Ash.Changeset.for_create(name, attrs, as(context)) |> Ash.create()

  defp as(context),
    do: [
      actor: context.actor,
      tenant: context.site_id,
      context: %{warn_on_transaction_hooks?: false}
    ]

  defp recorded(
         state,
         item,
         %resource{id: id, updated_at: updated_at},
         {outcome, note},
         added
       ) do
    MishkaCmsMigration.record_item(
      Map.merge(
        %{
          source_host: state.run.source_host,
          source_kind: item.kind,
          source_id: item.source_id,
          run_id: state.run.id,
          title: item.title,
          source_slug: source_slug(item),
          source_parent: item.parent,
          source_modified_at: item.modified_at,
          content_hash: LanguageUrls.hash(item, state.run.site_id),
          target_resource: inspect(resource),
          target_id: id,
          target_updated_at: updated_at,
          outcome: outcome,
          reason: note,
          extra: item.extra
        },
        added
      ),
      scope: state.scope
    )
    |> forgotten(state)
  end

  defp forgotten({:ok, %MigrationItem{decisions: decisions} = item}, state)
       when is_map_key(decisions, @deleted),
       do: MishkaCmsMigration.forget_item_deleted_decision(item, scope: state.scope)

  defp forgotten(recorded, _state), do: recorded

  defp noted(%{mode: :import} = state, %Item{source_id: source_id} = item, outcome, reason)
       when is_binary(source_id) do
    with {:ok, _item} <-
           MishkaCmsMigration.record_item_outcome(
             %{
               source_host: state.run.source_host,
               source_kind: item.kind,
               source_id: source_id,
               run_id: state.run.id,
               title: item.title,
               source_slug: source_slug(item),
               source_parent: item.parent,
               outcome: outcome,
               reason: reason
             }
             |> Map.merge(left_out(reason)),
             scope: state.scope
           ),
         do: :ok
  end

  defp noted(%{mode: :dry_run} = state, %Item{source_id: source_id} = item, plan, reason)
       when is_binary(source_id) do
    with {:ok, _item} <-
           MishkaCmsMigration.record_item_plan(
             %{
               source_host: state.run.source_host,
               source_kind: item.kind,
               source_id: source_id,
               title: item.title,
               source_slug: source_slug(item),
               source_parent: item.parent,
               plan: plan,
               plan_reason: reason
             }
             |> Map.merge(left_out(reason)),
             scope: state.scope
           ),
         do: :ok
  end

  defp noted(_state, _item, _outcome, _reason), do: :ok

  defp left_out("left_out_by_admin"), do: %{left_out: true}
  defp left_out(_reason), do: %{}

  defp source_slug(%Item{attrs: %{"slug" => slug}}) when is_binary(slug) and slug != "", do: slug
  defp source_slug(_item), do: nil

  defp convert(state, %Item{content: [_ | _] = content} = item),
    do: state |> convert_pieces(item, content, {[], []}) |> converted(item)

  defp convert(_state, item), do: {:ok, item, []}

  defp converted({:ok, pieces, kept}, item), do: {:ok, %{item | content: pieces}, kept}
  defp converted(:cannot_run, _item), do: {:skipped, "plugins_cannot_run"}
  defp converted(:failed, _item), do: {:skipped, "plugins_failed"}

  defp convert_pieces(_state, _item, [], {done, kept}),
    do: {:ok, Enum.reverse(done), Enum.reverse(kept)}

  defp convert_pieces(state, item, [%{html: html} = piece | rest], {done, kept})
       when is_binary(html),
       do: convert_pieces(state, item, rest, {[piece | done], kept})

  defp convert_pieces(state, item, [piece | rest], pieces) do
    with {:ok, pieces} <-
           piece |> Events.convert(item, state.run, state.actor) |> with_html(piece, pieces) do
      convert_pieces(state, item, rest, pieces)
    end
  end

  defp with_html({:ok, html}, piece, {done, kept}),
    do: {:ok, {[%{piece | html: html} | done], kept}}

  defp with_html(:unconverted, piece, {done, kept}),
    do: {:ok, {[%{piece | html: escaped(piece.raw)} | done], [piece.name | kept]}}

  defp with_html(failed, _piece, _pieces), do: failed

  defp to_convert(%Item{content: content}),
    do: for(%{html: nil, name: name} <- content || [], do: name)

  defp note(target, item, context, unconverted, outcome),
    do:
      noted([
        restored_note(outcome),
        target.note(item, context),
        unread_parts(item),
        unconverted(unconverted)
      ])

  defp unread_parts(%Item{attrs: %{"unread_parts" => [_ | _] = names}}),
    do: "unread_parts: " <> Enum.join(names, ", ")

  defp unread_parts(_item), do: nil

  defp restored_note(:restored), do: @restored
  defp restored_note(_outcome), do: nil

  defp noted(notes), do: notes |> Enum.reject(&is_nil/1) |> joined()

  defp joined([]), do: nil
  defp joined(notes), do: notes |> Enum.join("; ") |> Report.reason()

  defp unconverted(names), do: names |> Enum.reject(&is_nil/1) |> Enum.uniq() |> names()

  defp names([]), do: nil
  defp names(names), do: "unconverted: " <> Enum.join(names, ", ")

  defp escaped(nil), do: ""
  defp escaped(raw), do: raw |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()

  defp item_context(state, item, record, decisions, prepared),
    do: %{
      state.context
      | record: record,
        prepared: prepared,
        decisions: %{item.source_id => decisions}
    }
end
