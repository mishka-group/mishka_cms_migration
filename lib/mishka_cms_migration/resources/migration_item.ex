# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_migration/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsMigration.MigrationItem do
  @moduledoc """
  What the migration remembers about one item of a source on a site: what the last dry run would
  do with it (`plan`, `plan_reason`), the CMS record the last import wrote (`target_resource`,
  `target_id`), when that record last changed as the import left it (`target_updated_at`), what the
  source said about the item then (`title`, `source_slug`, `source_modified_at`, `content_hash`, and
  the fields the CMS has no home for, `extra`), the SHA-256 of the file an import downloaded for a
  media item (`file_hash`, which finds a second attachment of the same bytes), and what the last import that met it did
  (`outcome`, `reason`, `run_id`). `outcome` is `nil` for an item no import has met yet, so a run's
  counts (`MishkaCmsMigration.MigrationRun`'s `created_count` and the rest) count what its import
  did alone. The item's content and its other fields, such as a post's status and author, are not
  kept: every run reads them from the source again.

  An item is one per site, source host, kind and source id (`:unique_source_item`). That is what
  makes running again safe: a second run finds the record the first one wrote and updates it, leaves
  it when the source has not changed it, and never overwrites one an admin changed in the CMS since
  (`MishkaCmsMigration.Workers.Helpers.Decision`).

  The source host is part of it so several sources can move into one site: two hosts' items never
  meet, the same id on both is two items, and re-running one host touches only its own. When two
  sources ask the CMS for the same thing (the same address, say), the target's action refuses the
  second and that item is recorded as failed with the CMS's reason; the first is never
  overwritten.

  Written by the jobs alone, which AshOban's context lets through where every actor is refused
  (`AshOban.Checks.AshObanInteraction`), as upserts on that identity: a dry run's `:record_plan`
  for every item it meets, which sets its title and plan and nothing an import recorded, and, once a
  dry run of a whole source has walked it all, `:forget_plan` on each item it did not meet, so an
  item the source no longer lists has no plan; an import's `:record` after its CMS record was written, and
  `:record_outcome` after an item was skipped or failed, which keeps what the last write recorded.
  No import write touches the plan,
  so an item shows what the last dry run would do beside what the last import did, and none of them
  touches an admin's choices (below) but one: once `:record` gives an item a CMS record again, an
  admin's decision on the one deleted for good (`"deleted_in_cms"`) is forgotten
  (`:forget_deleted_decision`, right after it), so Import it again holds once and a later
  deletion of the new record asks again. Read by whoever may read the site's runs
  (`MishkaCmsMigration.MigrationRun`).

  ## An admin's choices

  Before an import, an admin decides what it brings, item by item. `:leave_out` sets `left_out`:
  every later dry run and import skips the item as `"left_out_by_admin"`, whatever the source
  changed, and leaves the CMS record an earlier import wrote for it as it is, never deleting it.
  `:bring_back` clears it, so the next run plans the item again. Each makes that one change.

  `:choose` with a `mapped_id` sets it to a record of the CMS resource the item's kind is written
  to, on its site (`MishkaCmsMigration.Resources.Validations.MappedRecord`), and brings the item
  back: every later run connects the item to that record and never writes it, whatever the source
  changed, what an earlier import wrote and what the target would find by its slug; what sits
  under it in the source goes under that record. Two of the source's terms are merged by mapping both to one
  record, which the admin makes first. A record deleted since leaves the item skipped as
  `"mapped_missing"`. `nil` imports the item as its own again, and an item an import connected
  through its mapping forgets that record (`unmapped/2`). A mapping made after an import does not
  link again the posts that import wrote and the source has not changed since.

  An item the import cannot place safely on its own, such as a setting the site already has a
  value of its own for, waits for a decision: a dry run plans it, and an import records it, as
  `:undecided`, with the conflict as the reason (`MishkaCmsMigration.Report`), and writes nothing
  for it. `:choose` with a `decision` answers that conflict (`conflict/1`) with one of the choices
  it offers (`choices/1`): `"keep"`, the site stays as it is (its own is kept, the item is
  connected to the record the site has, or it waits); `"import"`, the item is written the import's
  way; or `"leave_out"`, where the conflict offers it. The answer is kept in `decisions`, by
  conflict, brings the item back, and holds for every later dry run and import, whose target reads
  it (`MishkaCmsMigration.Target.decision/3`). Once an import has written the item by it, or
  connected it to the site's record, the decision took effect (`settled?/1`) and stays: `:choose`
  refuses another, in words, and the item keeps the record it has. `:decide_keep` and
  `:decide_import` give the same answer for the rows an admin picks, and leave the rows whose
  conflict does not offer it, or whose decision took effect, as they are.

  An item that waits for its parent, which has no CMS record (`waits_for_parent/1`), has one more
  open conflict, `"parent_missing"` (`conflicts/1`): Import anyway (`"import"`) has every later
  import write it without its parent while the parent has none, at the top level, and Wait for its
  parent (`"keep"`) takes that back. `:choose` answers the conflict its `conflict` argument names.

  `:decide` answers one conflict with one choice on every item of a query that waits for that
  decision (`waits_for_decision`, of that `waiting_conflict`), in one atomic update, and leaves the
  others as they are: what the Items page's Decisions panel runs for a whole group of what waits
  (`:waiting_for_decision`, read grouped by `waiting_groups/3`, decided by `decide_waiting/5`). It
  checks once, not per item, that no run of the site is running.

  The master actions (`:master_leave_out`, `:master_bring_back`, `:master_choose`,
  `:master_decide_keep`, `:master_decide_import`) do the same on any site.

  A left-out item takes what hangs on it along (`MishkaCmsMigration.Workers.Helpers.Pipeline`): the
  items under it in the source, such as a category's categories, a page's pages and a comment's
  replies, are skipped as `"parent_left_out"`; a post is written without a left-out category, tag
  or author; a left-out post's redirect and comments are skipped as `"post_missing"`; and the links
  other posts have to it keep their old address, found by its `source_slug`
  (`:left_out_by_slugs`).

  A choice takes the same permission and the same site as reading the items, and is refused while
  one of the site's runs is dry running or importing
  (`MishkaCmsMigration.Resources.Validations.SiteIdle`). Each one is broadcast on
  `"migration_item:<site_id>:updated"`, for the Items table to draw the item again. What a job of
  picked items records is broadcast there too (`picked?/1`), so the rows it settled are drawn again;
  what a whole run's job records is never broadcast.

  ## In the admin

  The Items page (`MishkaCmsMigrationWeb.Live.Admin.Dashboard.Item.Index`), reached from a run's
  row, lists as a Gervaz table every item of the run's source host on the run's site, whichever
  run met it last; its "Imported by this run" filter narrows them to the ones this run's import met
  last. Each row shows the item's kind (`MishkaCmsMigration.MigrationRun.kind_label/1`), its title
  with its source id under it, its Plan (`plan_cell/1`): what the last dry run would do with it,
  or what it planned once an import met the item, as a pill with its reason in words (`MishkaCmsMigration.MigrationRun.reason_label/2`), its Last
  import (`last_import_cell/1`): what the last import did with it, the same way, or Not imported,
  links to its CMS record (`record_paths`, below) and when a run or a choice last changed it. It
  filters by kind, plan and last import, searches the title and the source id, and keeps them and
  the view it shows in the address under `items`. A row expands to what is kept of the item, as
  JSON.

  A row's Dry run this item and Import this item (Gervaz's `:event` row actions, Import once the
  admin confirms), on an item not left out of a run that still holds what its source connects with
  (`MishkaCmsMigration.MigrationRun.connectable?/1`), run the run's own job for that item alone, and Import
  the picked items (Gervaz's `:event` bulk action) for the rows picked with the checkboxes
  (`MishkaCmsMigration.MigrationRun`'s "Picked items"); the page runs them
  (`MishkaCmsMigrationWeb.Live.Admin.Dashboard.Item.Index`).

  A row's Leave out or Bring back makes that choice (Gervaz's `:update` row actions), and so do the
  bulk actions of the same names (Gervaz's `:update` bulk actions) for the rows picked with the
  checkboxes, Leave out once the admin confirms; picking every row picks what the table's filters
  find, of the run's site and source host alone. A flash says how many they changed
  (`chosen/2`). A category's or a tag's Map to… (Gervaz's `:edit` row action, which shows the
  page's modal first) opens this resource's Gervaz form on the item, one `mapped_id` field whose
  choices are the site's records of that kind in the language it leads with, and Import as its own
  (`map_options/1`). An item with a conflict has Decide… instead while the conflict is open
  (`conflict/1`), which opens the same form with
  one `decision` field, the conflict's choices in words (`decision_options/1`), under a notice that
  says why the item waits, in its Plan cell's words (`decision_reason/1`); the Plan filter's
  Needs your decision lists them all, and Keep the site as it is and Import anyway decide the
  picked rows together (for two attachments of the same file, `"same_file"`, Keep both and Use the
  original). The Plan cell shows the choice before the plan, and the record a mapped
  item is connected to (`mapped_paths`). The table's other view, Map, draws the items as the source
  nests them (`MishkaCmsMigrationWeb.Live.Admin.Dashboard.Item.Tree`), from the rows it keeps
  loaded.

  `ancestors` is a calculation: the items above the item at the source, the top one first, read
  for a page of items in one query (`MishkaCmsMigration.Resources.Calculations.Ancestors`). The
  Plan and Last import cells of an item that waits for its parent show them, each a button that
  opens the row, whose Where it sits draws the branch with what can be done on each item; the Map
  view places an item under parents the table has not loaded.

  `record_paths` is a calculation: where the item's CMS record is in the admin and on the site
  (`MishkaCmsMigration.MigrationRun.record_paths/2`), with its name, `nil` for an item with no
  record or whose record is gone; `mapped_paths` is the same for the record an admin mapped it to.
  Each reads the records of a page together, as the reader.
  """

  use Ash.Resource,
    otp_app: :mishka_cms_migration,
    domain: MishkaCmsMigration,
    data_layer: AshPostgres.DataLayer,
    extensions: [GuardedStruct.AshResource, MishkaGervaz.Resource],
    notifiers: [Ash.Notifier.PubSub],
    authorizers: [Ash.Policy.Authorizer]

  use Gettext, backend: MishkaCmsCore.Gettext

  import Phoenix.Component, only: [sigil_H: 2]

  require Ash.Expr
  require Ash.Query

  alias MishkaCmsCore.Accounts.Checks.AccessPermissions
  alias MishkaCmsCore.Runtime.Languages
  alias MishkaCmsCore.Runtime.Resources.Validations.TenantContext
  alias MishkaCmsMigration.{MigrationRun, Target}
  alias MishkaCmsMigration.Resources.Calculations.{Ancestors, RecordPaths}
  alias MishkaCmsMigration.Resources.Changes.Decided
  alias MishkaCmsMigration.Resources.Validations.{MappedRecord, SiteIdle}
  alias MishkaCmsMigration.Targets.Helpers.Read
  alias MishkaCmsMigration.Workers.Helpers.Needs
  alias MishkaGervaz.Errors
  alias MishkaGervaz.Table.Web.Events.{BulkActionHooks, BulkActionResult}

  @outcomes MishkaCmsMigration.Report.outcomes()
  @planned_keys Enum.map(@outcomes -- [:undecided], &Atom.to_string/1)
  @mappable ["category", "tag"]
  @choices %{
    "site_has_own" => ["keep", "import"],
    "header_has_links" => ["keep", "import"],
    "footer_has_links" => ["keep", "import"],
    "menu_goes_to" => ["header", "footer", "component", "leave_out"],
    "component_name_taken" => ["keep", "leave_out"],
    "slug_taken" => ["keep", "import"],
    "address_taken" => ["import", "leave_out"],
    "redirect_edited" => ["import", "keep"],
    "same_file" => ["keep", "import"],
    "blog_missing" => ["keep", "leave_out"],
    "unread" => ["keep", "leave_out"],
    "player_not_allowed" => ["keep", "import"],
    "draft_pages" => ["keep", "import"],
    "language_urls" => ["keep", "import"],
    "unsupported_widgets" => ["import", "leave_out"],
    "scripts" => ["import", "trust"],
    "language_missing" => ["import", "leave_out"],
    "language_unknown" => ["import", "keep"],
    "archived_in_cms" => ["import", "leave_out"],
    "deleted_in_cms" => ["import", "keep"],
    "parent_missing" => ["import", "keep"]
  }
  @carried ["language_urls", "unsupported_widgets", "player_not_allowed", "component_name_taken"]
  @parent_conflict "parent_missing"
  @parent_waits ["parent_undecided", "parent_missing", "parent_not_listed"]
  @holding [:undecided, :failed, :decided, :not_imported, :not_listed]
  @bulk_choices %{decide_keep: "keep", decide_import: "import"}
  @map_modal "migration-item-map-modal"
  @items_table "#migration-items-table"
  @source [:source_host, :source_kind, :source_id]
  @written [
    :run_id,
    :title,
    :source_slug,
    :source_parent,
    :source_modified_at,
    :content_hash,
    :file_hash,
    :target_resource,
    :target_id,
    :target_updated_at,
    :outcome,
    :reason,
    :extra
  ]

  postgres do
    table "mishka_cms_migration_items"
    repo Application.compile_env!(:mishka_cms_core, :repo)

    references do
      reference :site, on_delete: :delete
      reference :run, on_delete: :nilify
    end

    custom_indexes do
      index [:run_id]
      index [:site_id, :file_hash], where: "file_hash IS NOT NULL"
    end
  end

  guardedstruct do
    auto_wire true

    field :source_kind, :string, derives: "sanitize(trim) validate(string, not_empty, max_len=64)"
    field :source_id, :string, derives: "sanitize(trim) validate(string, not_empty, max_len=255)"

    field :title, :string,
      derives: "sanitize(trim, no_control) validate(optional=[string, max_len=1000])"

    field :source_slug, :string,
      derives: "sanitize(trim, no_control) validate(optional=[string, max_len=1000])"

    field :source_parent, :string,
      derives: "sanitize(trim) validate(optional=[string, max_len=255])"

    field :reason, :string,
      derives: "sanitize(trim, no_control) validate(optional=[string, max_len=2000])"

    field :plan_reason, :string,
      derives: "sanitize(trim, no_control) validate(optional=[string, max_len=2000])"

    field :extra, :map, derives: "validate(optional=[map])"
  end

  mishka_gervaz do
    table do
      identity do
        name :migration_items
        route "/admin/dashboard/migration/runs/:run/items"
        stream_name :migration_items
      end

      source do
        preload do
          always [:record_paths, :mapped_paths, :ancestors]
        end
      end

      layout do
        notice :one_language_run do
          position :after_filters
          type :info
          icon "hero-language"
          show_when fn state -> is_binary(state.path_params[:one_language]) end

          content fn state ->
            MigrationRun.one_language_words(state.path_params[:one_language])
          end
        end

        notice :cancelled_run do
          position :after_filters
          type :warning
          icon "hero-exclamation-triangle"
          show_when fn state -> state.path_params[:cancelled] == true end

          content fn state ->
            MigrationRun.cancelled_words(state.path_params[:file_source] == true)
          end
        end
      end

      columns do
        default_sort updated_at: :desc, id: :asc

        column :source_kind do
          label fn -> dgettext("mishka_gervaz", "Kind") end
          sortable true

          ui do
            width "minmax(126px,0.8fr)"
            class "flex min-w-0 items-center px-[12px] text-sm text-foreground"

            header_class "min-w-0 cursor-pointer text-start px-[12px] text-[11px] font-bold tracking-[0.03em] text-[#8a877f]"
          end

          render fn kind ->
            assigns = %{
              kind: kind,
              label: MigrationRun.kind_label(kind),
              icon: MigrationRun.kind_icon(kind)
            }

            ~H"""
            <span data-role="item-kind" data-kind={@kind} class="inline-flex min-w-0 items-center gap-[6px]">
              <span class="grid size-[24px] flex-none place-items-center rounded-[7px] bg-[#eeedfb] text-[#5b57d6]">
                <MishkaCmsCore.CoreComponents.icon name={@icon} class="size-[13px]" />
              </span>
              <span class="min-w-0 text-[12px] font-semibold text-[#3a382f]">{@label}</span>
            </span>
            """
          end
        end

        column :title do
          static true
          requires [:title, :source_id]
          label fn -> dgettext("mishka_gervaz", "Title") end
          sortable true
          sort_field [:title]

          ui do
            width "minmax(108px,1.6fr)"
            class "flex min-w-0 items-center px-[12px] text-sm text-foreground"

            header_class "min-w-0 cursor-pointer text-start px-[12px] text-[11px] font-bold tracking-[0.03em] text-[#8a877f]"
          end

          render fn item ->
            assigns = %{title: item.title, source_id: item.source_id}

            ~H"""
            <div class="min-w-0">
              <div
                data-role="item-title"
                title={@title}
                class="truncate text-[13px] font-semibold text-[#17161a]"
              >
                {@title || dgettext("mishka_gervaz", "Untitled")}
              </div>
              <div
                data-role="item-source-id"
                class="mt-[2px] font-['Space_Grotesk'] text-[11px] font-medium text-[#a8a5a0]"
              >
                {"#" <> @source_id}
              </div>
            </div>
            """
          end
        end

        column :planned do
          static true

          requires [
            :id,
            :source_kind,
            :plan,
            :plan_reason,
            :outcome,
            :reason,
            :left_out,
            :mapped_id,
            :mapped_paths,
            :decisions,
            :target_id,
            :ancestors
          ]

          label fn -> dgettext("mishka_gervaz", "Plan") end

          ui do
            width "minmax(104px,1.3fr)"
            class "flex min-w-0 items-center px-[12px] text-sm text-foreground"

            header_class "min-w-0 text-start px-[12px] text-[11px] font-bold tracking-[0.03em] text-[#8a877f]"
          end

          render fn item -> MishkaCmsMigration.MigrationItem.plan_cell(item) end
        end

        column :result do
          static true

          requires [
            :id,
            :source_kind,
            :outcome,
            :reason,
            :plan,
            :plan_reason,
            :left_out,
            :mapped_id,
            :mapped_paths,
            :decisions,
            :target_id,
            :ancestors
          ]

          label fn -> dgettext("mishka_gervaz", "Last import") end

          ui do
            width "minmax(116px,1.3fr)"
            class "flex min-w-0 items-center px-[12px] text-sm text-foreground"

            header_class "min-w-0 text-start px-[12px] text-[11px] font-bold tracking-[0.03em] text-[#8a877f]"
          end

          render fn item -> MishkaCmsMigration.MigrationItem.last_import_cell(item) end
        end

        column :record do
          static true
          requires [:target_id, :record_paths]
          label fn -> dgettext("mishka_gervaz", "CMS record") end

          ui do
            width "minmax(90px,0.6fr)"
            class "flex min-w-0 items-center px-[12px] text-sm text-foreground"

            header_class "min-w-0 text-start px-[12px] text-[11px] font-bold tracking-[0.03em] text-[#8a877f]"
          end

          render fn item ->
            assigns = %{paths: item.record_paths}

            ~H"""
            <MigrationRun.record_links paths={@paths} />
            <span :if={!@paths} class="text-[12px] text-[#bcb9b2]">—</span>
            """
          end
        end

        column :last_run do
          static true
          requires [:updated_at]
          label fn -> dgettext("mishka_gervaz", "Updated") end
          sortable true
          sort_field [:updated_at]

          ui do
            width "minmax(102px,0.7fr)"
            class "flex min-w-0 items-center px-[12px] text-sm text-foreground"

            header_class "min-w-0 cursor-pointer text-start px-[12px] text-[11px] font-bold tracking-[0.03em] text-[#8a877f]"
          end

          render fn item ->
            assigns = %{
              date: MishkaCmsCore.Localized.date(item.updated_at, :yMMMd),
              time: MishkaCmsCore.Localized.time(item.updated_at, :Hm)
            }

            ~H"""
            <div class="min-w-0">
              <div class="text-[12.5px] font-semibold text-[#3a382f]">{@date}</div>
              <div class="mt-[2px] text-[11px] font-medium text-[#a8a5a0]">{@time}</div>
            </div>
            """
          end
        end
      end

      filters do
        filter :search, :text do
          fields [:title, :source_id]

          apply fn query, value, _assigns ->
            MishkaCmsMigration.MigrationItem.searched(query, value)
          end

          ui do
            label fn -> dgettext("mishka_gervaz", "Search") end
            placeholder fn -> dgettext("mishka_gervaz", "Search titles...") end
          end
        end

        filter :source_kind, :select do
          options fn -> MigrationRun.kind_options() end

          ui do
            prompt dgettext_noop("mishka_gervaz", "Any kind")
            label fn -> dgettext("mishka_gervaz", "Kind") end
          end
        end

        filter :plan, :select do
          virtual true
          options fn -> MishkaCmsMigration.MigrationItem.plan_options() end

          apply fn query, value, _assigns ->
            MishkaCmsMigration.MigrationItem.planned_as(query, value)
          end

          ui do
            prompt dgettext_noop("mishka_gervaz", "Any plan")
            label fn -> dgettext("mishka_gervaz", "Plan") end
          end
        end

        filter :outcome, :select do
          options fn -> MigrationRun.outcome_options() end

          ui do
            prompt dgettext_noop("mishka_gervaz", "Any outcome")
            label fn -> dgettext("mishka_gervaz", "Last import") end
          end
        end

        filter :this_run, :boolean do
          virtual true

          apply fn
            query, true, %{path_params: %{run: id}} -> Ash.Query.filter(query, run_id == ^id)
            query, _value, _assigns -> query
          end

          ui do
            label fn -> dgettext("mishka_gervaz", "Imported by this run") end
          end
        end
      end

      presentation do
        template MishkaGervaz.Table.Templates.Table

        switchable_templates [
          MishkaGervaz.Table.Templates.Table,
          MishkaCmsMigrationWeb.Live.Admin.Dashboard.Item.Tree
        ]

        keep_loaded_records true
      end

      row do
        selectable true
      end

      row_actions do
        actions_layout do
          width "minmax(164px,max-content)"
        end

        action :expand, type: :accordion

        action :dry_run_item do
          type :event
          event "dry_run_item"

          visible fn item, state ->
            not item.left_out and state.path_params[:connectable] == true
          end

          ui do
            label fn -> dgettext("mishka_gervaz", "Dry run this item") end
            icon "hero-play"
          end
        end

        action :import_item do
          type :event
          event "import_item"

          confirm fn _item ->
            dgettext(
              "mishka_gervaz",
              "Import this item now? It writes this item alone into the CMS."
            )
          end

          visible fn item, state ->
            not item.left_out and state.path_params[:connectable] == true
          end

          ui do
            label fn -> dgettext("mishka_gervaz", "Import this item") end
            icon "hero-arrow-down-tray"
          end
        end

        action :map_to do
          type :edit
          js fn _item -> MishkaCmsCore.CoreComponents.show_modal(@map_modal) end

          visible fn item, _state ->
            MishkaCmsMigration.MigrationItem.mappable?(item) and
              MishkaCmsMigration.MigrationItem.conflict(item) in [nil, "parent_missing"]
          end

          ui do
            label fn -> dgettext("mishka_gervaz", "Map to…") end
            icon "hero-link"
          end
        end

        action :decide do
          type :edit
          js fn _item -> MishkaCmsCore.CoreComponents.show_modal(@map_modal) end
          visible fn item, _state -> MishkaCmsMigration.MigrationItem.conflict(item) != nil end

          ui do
            label fn -> dgettext("mishka_gervaz", "Decide…") end
            icon "hero-hand-raised"
          end
        end

        action :leave_out do
          type :update
          action {:master_leave_out, :leave_out}
          visible fn item, _state -> not item.left_out end

          ui do
            label fn -> dgettext("mishka_gervaz", "Leave out") end
            icon "hero-eye-slash"
          end
        end

        action :bring_back do
          type :update
          action {:master_bring_back, :bring_back}
          visible fn item, _state -> item.left_out end

          ui do
            label fn -> dgettext("mishka_gervaz", "Bring back") end
            icon "hero-arrow-uturn-left"
          end
        end
      end

      bulk_actions do
        action :import_items do
          type :event
          visible fn state -> state.path_params[:connectable] == true end

          confirm dgettext_noop(
                    "mishka_gervaz",
                    "Import {count} items now? Each is written alone, the rest left as they are."
                  )

          ui do
            label fn -> dgettext("mishka_gervaz", "Import the picked items") end
            icon "hero-arrow-down-tray"
          end
        end

        action :leave_out do
          type :update
          action {:master_leave_out, :leave_out}

          confirm dgettext_noop(
                    "mishka_gervaz",
                    "Leave out {count} items? Import will not write them."
                  )

          ui do
            label fn -> dgettext("mishka_gervaz", "Leave out") end
            icon "hero-eye-slash"
          end
        end

        action :bring_back do
          type :update
          action {:master_bring_back, :bring_back}

          ui do
            label fn -> dgettext("mishka_gervaz", "Bring back") end
            icon "hero-arrow-uturn-left"
          end
        end

        action :decide_keep do
          type :update
          action {:master_decide_keep, :decide_keep}

          ui do
            label fn -> dgettext("mishka_gervaz", "Keep the site as it is") end
            icon "hero-shield-check"
          end
        end

        action :decide_import do
          type :update
          action {:master_decide_import, :decide_import}

          confirm dgettext_noop(
                    "mishka_gervaz",
                    "Import {count} items anyway? Each is written the import's way."
                  )

          ui do
            label fn -> dgettext("mishka_gervaz", "Import anyway") end
            icon "hero-arrow-down-tray"
          end
        end
      end

      hooks do
        on_bulk_action_success [:leave_out, :bring_back, :decide_keep, :decide_import],
                               fn summary, _state, socket ->
                                 MishkaCmsMigration.MigrationItem.chosen(summary, socket)
                               end

        on_bulk_action_error [:leave_out, :bring_back, :decide_keep, :decide_import],
                             fn summary, _state, socket ->
                               MishkaCmsMigration.MigrationItem.refused_bulk(summary, socket)
                             end

        on_row_action_success [:leave_out, :bring_back], fn item, _state, socket ->
          MishkaCmsMigration.MigrationItem.chosen_row(item, socket)
        end

        on_row_action_error :leave_out, fn reason, _state, socket ->
          MishkaCmsMigration.MigrationItem.refused(:leave_out, reason, socket)
        end

        on_row_action_error :bring_back, fn reason, _state, socket ->
          MishkaCmsMigration.MigrationItem.refused(:bring_back, reason, socket)
        end

        on_row_action_error :decide_keep, fn reason, _state, socket ->
          MishkaCmsMigration.MigrationItem.refused(:decide_keep, reason, socket)
        end

        on_row_action_error :decide_import, fn reason, _state, socket ->
          MishkaCmsMigration.MigrationItem.refused(:decide_import, reason, socket)
        end
      end

      realtime do
        prefix "migration_item"

        visible fn item, user ->
          is_nil(user.site_id) or item.site_id == user.site_id
        end
      end

      url_sync do
        mode :bidirectional
        params [:filters, :sort, :page, :template]
        prefix "items"
        max_filter_length 500
      end

      empty_state message: dgettext_noop("mishka_gervaz", "No items found"),
                  icon: "hero-list-bullet"
    end

    form do
      identity do
        name :migration_item_map_form
      end

      source do
        access :create, false

        actions do
          update {:master_choose, :choose}
          read {:master_get, :read}
        end
      end

      fields do
        field :mapped_id, :relation do
          mode :search
          options fn state -> MishkaCmsMigration.MigrationItem.map_options(state) end
          visible fn state -> MishkaCmsMigration.MigrationItem.decision_options(state) == [] end

          ui do
            label fn -> dgettext("mishka_gervaz", "Map to") end

            description fn ->
              dgettext(
                "mishka_gervaz",
                "Pick a record the site already has, in the language it leads with, and the import links to it and writes nothing; what sits under the item goes under it. Import as its own writes the item as the source has it."
              )
            end
          end
        end

        field :decision, :relation do
          virtual true
          mode :search
          options fn state -> MishkaCmsMigration.MigrationItem.decision_options(state) end
          visible fn state -> MishkaCmsMigration.MigrationItem.decision_options(state) != [] end
          derive_value fn item -> MishkaCmsMigration.MigrationItem.current_decision(item) end

          ui do
            label fn -> dgettext("mishka_gervaz", "Your decision") end

            description fn ->
              dgettext(
                "mishka_gervaz",
                "The import cannot place this item on its own. What you pick holds for every later dry run and import."
              )
            end
          end
        end
      end

      layout do
        notice :why_decide do
          position :before_fields
          type :info
          icon "hero-information-circle"
          show_when fn state -> MishkaCmsMigration.MigrationItem.decision_reason(state) != nil end
          content fn state -> MishkaCmsMigration.MigrationItem.decision_reason(state) end
        end
      end

      submit do
        update label: fn -> dgettext("mishka_gervaz", "Save") end
        cancel label: fn -> dgettext("mishka_gervaz", "Cancel") end
        position :bottom
      end

      presentation do
        ui_adapter MishkaCmsCoreWeb.UIAdapters.Admin
      end

      hooks do
        on_cancel fn state -> state end
      end
    end
  end

  actions do
    read :read do
      description "A site's items"
      primary? true

      pagination offset?: true,
                 keyset?: true,
                 default_limit: 20,
                 max_page_size: 100,
                 countable: true,
                 required?: false
    end

    read :master_read do
      description "Every site's items (masters)"
      multitenancy :bypass

      pagination offset?: true,
                 keyset?: true,
                 default_limit: 20,
                 max_page_size: 100,
                 countable: true,
                 required?: false

      validate {TenantContext, require_master: true}
    end

    read :master_get do
      description "One item of any site (masters)"
      multitenancy :bypass
      get? true

      validate {TenantContext, require_master: true}
    end

    read :by_sources do
      argument :source_host, :string, allow_nil?: false
      argument :source_kind, :string, allow_nil?: false
      argument :source_ids, {:array, :string}, allow_nil?: false

      filter expr(
               source_host == ^arg(:source_host) and source_kind == ^arg(:source_kind) and
                 source_id in ^arg(:source_ids)
             )

      description "The items of a source host and kind with any of the given source ids"
    end

    read :by_file_hash do
      argument :file_hash, :string, allow_nil?: false

      filter expr(file_hash == ^arg(:file_hash) and not is_nil(target_id) and left_out == false)
      prepare build(sort: [inserted_at: :asc], limit: 1)

      description "The earliest item of the site whose file has these bytes (a SHA-256), if any"
    end

    read :waiting_for_decision do
      argument :source_host, :string, allow_nil?: false

      pagination keyset?: true, required?: false

      filter expr(source_host == ^arg(:source_host) and waits_for_decision)

      description "The items of a source host that wait for a decision no admin has made"
    end

    read :left_out_by_slugs do
      argument :source_host, :string, allow_nil?: false
      argument :source_kind, :string, allow_nil?: false
      argument :source_slugs, {:array, :string}, allow_nil?: false

      filter expr(
               left_out and source_host == ^arg(:source_host) and
                 source_kind == ^arg(:source_kind) and source_slug in ^arg(:source_slugs)
             )

      description "The items of a source host and kind an admin left out, with any of the given slugs"
    end

    create :record do
      accept @source ++ @written
      upsert? true
      upsert_identity :unique_source_item
      upsert_fields @written ++ [:updated_at]

      change &Ash.Changeset.force_change_attribute(&1, :site_id, &2.tenant)

      description "System-internal: an item whose CMS record an import wrote"
    end

    create :record_outcome do
      accept @source ++
               [:run_id, :title, :source_slug, :source_parent, :outcome, :reason, :left_out]

      upsert? true
      upsert_identity :unique_source_item

      upsert_fields [
        :run_id,
        :title,
        :source_slug,
        :source_parent,
        :outcome,
        :reason,
        :updated_at
      ]

      change &Ash.Changeset.force_change_attribute(&1, :site_id, &2.tenant)

      description "System-internal: an item an import skipped or failed, keeping what was last written"
    end

    update :leave_out do
      accept []
      require_atomic? false

      validate {TenantContext, require_master: false}
      validate SiteIdle, before_action?: true

      change set_attribute(:left_out, true)

      description "Leaves the item out of every later dry run and import, keeping its CMS record"
    end

    update :master_leave_out do
      accept []
      multitenancy :bypass
      require_atomic? false

      validate {TenantContext, require_master: true}
      validate SiteIdle, before_action?: true

      change set_attribute(:left_out, true)

      description "Leaves an item of any site out of every later dry run and import (masters)"
    end

    update :bring_back do
      accept []
      require_atomic? false

      validate {TenantContext, require_master: false}
      validate SiteIdle, before_action?: true

      change set_attribute(:left_out, false)

      description "Brings a left out item back into the next dry run and import"
    end

    update :master_bring_back do
      accept []
      multitenancy :bypass
      require_atomic? false

      validate {TenantContext, require_master: true}
      validate SiteIdle, before_action?: true

      change set_attribute(:left_out, false)

      description "Brings a left out item of any site back (masters)"
    end

    update :choose do
      accept [:mapped_id]
      require_atomic? false

      argument :decision, :string do
        allow_nil? true
        description "The answer to the conflict the item waits on: keep, import or leave_out"
      end

      argument :conflict, :string do
        allow_nil? true

        description "Which of the item's open conflicts the decision answers, its first when nil"
      end

      validate {TenantContext, require_master: false}
      validate SiteIdle, before_action?: true
      validate MappedRecord, before_action?: true, where: [changing(:mapped_id)]

      change set_attribute(:left_out, false)
      change &MishkaCmsMigration.MigrationItem.unmapped/2
      change Decided

      description "Maps the item to a record the CMS holds or back (nil), or decides its conflict"
    end

    update :master_choose do
      accept [:mapped_id]
      multitenancy :bypass
      require_atomic? false

      argument :decision, :string do
        allow_nil? true
        description "The answer to the conflict the item waits on: keep, import or leave_out"
      end

      argument :conflict, :string do
        allow_nil? true

        description "Which of the item's open conflicts the decision answers, its first when nil"
      end

      validate {TenantContext, require_master: true}
      validate SiteIdle, before_action?: true
      validate MappedRecord, before_action?: true, where: [changing(:mapped_id)]

      change set_attribute(:left_out, false)
      change &MishkaCmsMigration.MigrationItem.unmapped/2
      change Decided

      description "Maps an item of any site, or decides its conflict (masters)"
    end

    update :decide_keep do
      accept []
      require_atomic? false

      validate {TenantContext, require_master: false}
      validate SiteIdle, before_action?: true

      change {Decided, choice: "keep"}

      description "Answers the item's conflict with the site as it is: its own kept, connected, or waiting"
    end

    update :master_decide_keep do
      accept []
      multitenancy :bypass
      require_atomic? false

      validate {TenantContext, require_master: true}
      validate SiteIdle, before_action?: true

      change {Decided, choice: "keep"}

      description "Answers the conflict of an item of any site with the site as it is (masters)"
    end

    update :decide_import do
      accept []
      require_atomic? false

      validate {TenantContext, require_master: false}
      validate SiteIdle, before_action?: true

      change {Decided, choice: "import"}

      description "Answers the item's conflict by writing it the import's way"
    end

    update :master_decide_import do
      accept []
      multitenancy :bypass
      require_atomic? false

      validate {TenantContext, require_master: true}
      validate SiteIdle, before_action?: true

      change {Decided, choice: "import"}

      description "Answers the conflict of an item of any site by writing it the import's way (masters)"
    end

    update :decide do
      accept []

      argument :conflict, :string, allow_nil?: false
      argument :decision, :string, allow_nil?: false

      validate {TenantContext, require_master: false}
      validate SiteIdle

      change filter(expr(waits_for_decision and waiting_conflict == ^arg(:conflict)))
      change {Decided, bulk: true}

      description "Answers one conflict with one choice on every item that waits for it, in one update"
    end

    create :record_plan do
      accept @source ++
               [:title, :source_slug, :source_parent, :plan, :plan_reason, :left_out]

      upsert? true
      upsert_identity :unique_source_item
      upsert_fields [:title, :source_slug, :source_parent, :plan, :plan_reason, :updated_at]

      change &Ash.Changeset.force_change_attribute(&1, :site_id, &2.tenant)

      description "System-internal: what a dry run would do with an item, keeping what imports recorded"
    end

    update :forget_deleted_decision do
      accept []
      require_atomic? false

      change fn changeset, _context ->
        Ash.Changeset.force_change_attribute(
          changeset,
          :decisions,
          Map.delete(changeset.data.decisions, "deleted_in_cms")
        )
      end

      description "System-internal: forgets the decision on a deleted CMS record once the item has a record again"
    end

    update :forget_plan do
      accept []

      change set_attribute(:plan, nil)
      change set_attribute(:plan_reason, nil)

      description "System-internal: empties the plan of an item a dry run of its whole source did not meet"
    end
  end

  policies do
    bypass AshOban.Checks.AshObanInteraction do
      authorize_if always()
    end

    policy action_type(:create) do
      forbid_if always()
    end

    policy action([:forget_plan, :forget_deleted_decision]) do
      forbid_if always()
    end

    policy action_type([:read, :update]) do
      access_type :strict

      authorize_if {AccessPermissions,
                    permissions: ["admin:dashboard:migration", "admin:api:migration"]}
    end

    policy action_type([:read, :update]) do
      authorize_if actor_attribute_equals(:site_id, nil)
      authorize_if expr(site_id == ^actor(:site_id))
    end
  end

  pub_sub do
    module Application.compile_env!(:mishka_cms_core, :endpoint)
    prefix "migration_item"

    publish_all :update, [[nil, :site_id], "updated"]

    publish_all :create, [[nil, :site_id], "updated"],
      filter: &MishkaCmsMigration.MigrationItem.picked?/1
  end

  multitenancy do
    strategy :attribute
    attribute :site_id
    global? false
  end

  attributes do
    uuid_primary_key :id

    attribute :source_host, :string do
      allow_nil? false
      public? true
      constraints max_length: 255
      description "The host the item was read from (the run's source_host)"
    end

    attribute :source_kind, :string do
      allow_nil? false
      public? true
      constraints max_length: 64
      description "What the item is on the source, such as post or user"
    end

    attribute :source_id, :string do
      allow_nil? false
      public? true
      constraints max_length: 255
      description "The item's id on the source"
    end

    attribute :title, :string do
      allow_nil? true
      public? true
      constraints max_length: 1000
      description "What the source calls the item (Source.Item's title), as of the last write"
    end

    attribute :source_slug, :string do
      allow_nil? true
      public? true
      constraints max_length: 1000

      description "The item's slug at the source (Source.Item's attrs slug), as of the last run that met it"
    end

    attribute :source_parent, :string do
      allow_nil? true
      public? true
      constraints max_length: 255

      description "The source id of the item of its kind it sits under at the source (Source.Item's parent)"
    end

    attribute :source_modified_at, :utc_datetime_usec do
      allow_nil? true
      public? true
      description "When the source last changed the item, as of the last write"
    end

    attribute :content_hash, :string do
      allow_nil? true
      public? true
      description "MishkaCmsMigration.Source.Item.hash/1 of the item, as of the last write"
    end

    attribute :file_hash, :string do
      allow_nil? true
      public? true

      description "The SHA-256 of the file the import downloaded for a media item, as hex; nil for any other item"
    end

    attribute :target_resource, :string do
      allow_nil? true
      public? true
      description "The CMS resource the item was written to"
    end

    attribute :target_id, :uuid do
      allow_nil? true
      public? true
      description "The CMS record the item was written to"
    end

    attribute :target_updated_at, :utc_datetime_usec do
      allow_nil? true
      public? true

      description "The CMS record's updated_at as the last write left it; any other value is an edit in the CMS"
    end

    attribute :outcome, :atom do
      allow_nil? true
      public? true
      constraints one_of: @outcomes
      description "What the last import that met the item did with it; nil before any import did"
    end

    attribute :left_out, :boolean do
      allow_nil? false
      public? true
      default false

      description "Whether an admin left the item out: no dry run or import writes it until brought back"
    end

    attribute :mapped_id, :uuid do
      allow_nil? true
      public? true

      description "The record of the kind's CMS resource an admin mapped the item to, nil to import it as its own"
    end

    attribute :decisions, :map do
      allow_nil? false
      public? true
      default %{}

      description "An admin's answers to the conflicts the import met for the item, by conflict: keep or import"
    end

    attribute :plan, :atom do
      allow_nil? true
      public? true
      constraints one_of: @outcomes
      description "What the last dry run that met the item would do with it"
    end

    attribute :plan_reason, :string do
      allow_nil? true
      public? true
      constraints max_length: 2000

      description "Why the last dry run would skip or fail the item, or what it would write otherwise"
    end

    attribute :extra, :map do
      allow_nil? false
      public? true
      default %{}

      description "The source's fields the CMS has no home for, as of the last write (Source.Item's extra)"
    end

    attribute :reason, :string do
      allow_nil? true
      public? true
      constraints max_length: 2000

      description "Why the last import skipped or failed the item, or what its write left unconverted"
    end

    create_timestamp :inserted_at, public?: true
    update_timestamp :updated_at, public?: true
  end

  relationships do
    belongs_to :site, MishkaCmsCore.Runtime.Site do
      read_action :read_any
      allow_nil? false
      public? true
      description "The site the item was moved into"
    end

    belongs_to :run, MishkaCmsMigration.MigrationRun do
      allow_nil? true
      attribute_writable? true
      public? true
      description "The last import that met the item"
    end
  end

  calculations do
    calculate :record_paths, :map, RecordPaths do
      public? true

      description "Where the item's CMS record is in the admin and on the site, nil when it has none"
    end

    calculate :mapped_paths, :map, {RecordPaths, field: :mapped_id} do
      public? true

      description "Where the record an admin mapped the item to is, with its name, nil when none"
    end

    calculate :ancestors, {:array, :struct}, Ancestors do
      public? true
      constraints items: [instance_of: __MODULE__]

      description "The items above the item at the source, the top one first, nil for one with no parent"
    end

    calculate :waits_for_decision,
              :boolean,
              expr(
                not left_out and is_nil(mapped_id) and
                  ((plan == :undecided and not is_nil(plan_reason)) or
                     ((is_nil(plan) or plan in [:created, :updated]) and outcome == :undecided and
                        not is_nil(reason))) and
                  not fragment("jsonb_exists(?, ?)", decisions, waiting_conflict)
              ) do
      public? true

      description "Whether the item waits for a decision no admin has made, as `undecided?/1` says it"
    end

    calculate :decided_waiting,
              :boolean,
              expr(
                not left_out and is_nil(mapped_id) and
                  ((plan == :undecided and not is_nil(plan_reason)) or
                     (is_nil(plan) and outcome == :undecided and not is_nil(reason))) and
                  fragment("jsonb_exists(?, ?)", decisions, waiting_conflict)
              ) do
      public? true

      description "Whether the item waits on a conflict an admin has answered, as its Plan cell says Decided"
    end

    calculate :waiting_conflict,
              :string,
              expr(
                if plan == :undecided do
                  fragment("split_part(?, ': ', 1)", plan_reason)
                else
                  fragment("split_part(?, ': ', 1)", reason)
                end
              ) do
      public? true

      description "The conflict the item waits on, as its plan or its last import names it"
    end
  end

  identities do
    identity :unique_source_item, [:site_id, :source_host, :source_kind, :source_id] do
      description "One item per source host, kind and id on a site"
      all_tenants? true
      nils_distinct? false
    end
  end

  @doc """
  The item `id` as `user` may read it: a master's on any site, a site admin's on their own site
  alone, with what `load` names loaded, such as `:ancestors`. `{:ok, nil}` for an item that is not
  there or that `user` may not read.
  """
  @spec fetch(String.t(), map(), list()) :: {:ok, struct() | nil} | {:error, term()}
  def fetch(id, user, load \\ [])

  def fetch(id, %{site_id: nil} = user, load),
    do:
      Ash.get(__MODULE__, id,
        action: :master_get,
        actor: user,
        load: load,
        not_found_error?: false
      )

  def fetch(id, %{site_id: site_id} = user, load),
    do: Ash.get(__MODULE__, id, actor: user, tenant: site_id, load: load, not_found_error?: false)

  @doc """
  Whether a notification of this resource is of an item a job of picked items recorded
  (`MishkaCmsMigration.Workers.Helpers.Pipeline`), whose actions' shared context says
  `picked_items?`: the `pub_sub`'s filter on the jobs' creates, so only those are broadcast.
  """
  @spec picked?(Ash.Notifier.Notification.t()) :: boolean()
  def picked?(%Ash.Notifier.Notification{changeset: %{context: %{picked_items?: true}}}), do: true
  def picked?(_notification), do: false

  @doc """
  Whether `item` has a Map to…: a category or a tag, the kinds whose CMS records an admin may
  pick from (`map_options/1`).
  """
  @spec mappable?(map()) :: boolean()
  def mappable?(%{source_kind: kind}), do: kind in @mappable

  @doc """
  The conflict `item` waits on for an admin's decision, such as `"site_has_own"`, while it is open:
  the reason of its last dry run's plan when that plan is `:undecided`, else of its last import
  when that left it `:undecided` after a plan to write it, or with no plan, else the conflict an
  admin decided (the first, for an item that met several) until the decision took effect
  (`settled?/1`), so a decision can be changed until an import wrote or connected the item by it.
  A menu no import has written yet always has one, `"menu_goes_to"`, so the main menu, which goes
  to the header unless an admin says otherwise, can be moved: Decide… marks its current place.
  A reason that names what the conflict is about after `": "`, as `"draft_pages: Team, Leadership"`
  does, is the conflict before it. `nil` for an item that never met one, and for one whose decision
  took effect: Decide… is shown only while it is not `nil`, and Map to… comes back.
  """
  @spec conflict(map()) :: String.t() | nil
  def conflict(item),
    do: code(waits_on(item)) || open_decision(item) || parent_conflict(item) || movable(item)

  @doc """
  Every conflict an admin may answer on `item` now: the one it waits on (`conflict/1`), and
  `"parent_missing"` while it waits for its parent (`waits_for_parent/1`), which Import anyway
  answers with `"import"`: the import writes it without its parent while the parent has no CMS
  record, and Wait for its parent (`"keep"`) undoes that, also once an import wrote the item so
  (`without_parent?/1`). `:choose` answers the one its `conflict` names, the first when it names
  none.
  """
  @spec conflicts(map()) :: [String.t()]
  def conflicts(item),
    do:
      [conflict(item), parent_conflict(item), parent_decided(item.decisions)]
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()

  @doc """
  Why `item` waits for its parent, which has no CMS record, such as
  `"parent_undecided: Team (#25)"`; `nil` for an item that has a CMS record, that an admin left out
  or mapped, and for one nothing holds for its parent.

  Whether it waits is what its last dry run or import said
  (`MishkaCmsMigration.Workers.Helpers.Needs.parent/2`); what holds it is read from its parents as
  they are now when its `:ancestors` are loaded, so it never goes stale once a parent is decided or
  imported after the item was skipped: the top one of them that is not imported or connected
  (`standing/1`), named as `Needs.parent/2` names the parent, or as `Needs.ancestor/2` names one
  higher up, such as `"ancestor_undecided: About (#24)"`. Once every one of them has a record, it
  waits for nothing. Without its ancestors the stored reason is the answer.
  """
  @spec waits_for_parent(map()) :: String.t() | nil
  def waits_for_parent(%{left_out: true}), do: nil
  def waits_for_parent(%{mapped_id: id}) when is_binary(id), do: nil
  def waits_for_parent(%{target_id: id}) when is_binary(id), do: nil

  def waits_for_parent(item), do: item |> stored_wait() |> waits_now(item)

  defp stored_wait(item), do: parent_part(item.plan_reason) || parent_part(item.reason)

  defp waits_now(nil, _item), do: nil

  defp waits_now(_stored, %{ancestors: [_ | _] = ancestors}),
    do:
      ancestors
      |> Enum.with_index(1)
      |> Enum.find(fn {above, _depth} -> standing(above) in @holding end)
      |> held_by(length(ancestors))

  defp waits_now(stored, _item), do: stored

  defp held_by(nil, _parent_depth), do: nil
  defp held_by({above, depth}, depth), do: Needs.parent(listed(above), above.source_id)
  defp held_by({above, _depth}, _parent_depth), do: Needs.ancestor(listed(above), above.source_id)

  defp listed(%{id: nil}), do: nil
  defp listed(item), do: item

  @doc """
  Whether an admin decided that the item is imported without its parent while the parent has no
  CMS record (Import anyway, `"parent_missing"` answered with `"import"`), given its `decisions`.
  """
  @spec without_parent?(map()) :: boolean()
  def without_parent?(%{@parent_conflict => "import"}), do: true
  def without_parent?(_decisions), do: false

  @doc """
  The choices of `conflict` in words, the recommended one first, as `{words, choice}` pairs: what
  the Decisions panel and Where it sits offer. A conflict whose choices name what the item is about,
  such as Add French to the site, says them for any item (Add its language to the site).
  """
  @spec choice_options(String.t()) :: [{String.t(), String.t()}]
  def choice_options(conflict),
    do: for(choice <- choices(conflict), do: {choice_word(conflict, choice), choice})

  @doc """
  Where `item` stands, as Where it sits shows each item of a branch: `:not_listed` for one the
  source does not list (an ancestor with no `id`, `MishkaCmsMigration.Resources.Calculations.Ancestors`),
  `:left_out`, `:connected` (mapped by an admin), `:imported` (it has a CMS record), `:undecided`
  (it waits for a decision no admin has made, `undecided?/1`), `:decided` (an admin decided on it,
  and it is ready to import, also when its last import failed, since the next import follows the
  decision; Where it sits says under it why that import failed), `:failed` (its last import failed,
  and nothing on it is decided) or `:not_imported`.
  """
  @spec standing(map()) :: atom()
  def standing(%{id: nil}), do: :not_listed
  def standing(%{left_out: true}), do: :left_out
  def standing(%{mapped_id: id}) when is_binary(id), do: :connected
  def standing(%{target_id: id}) when is_binary(id), do: :imported

  def standing(item), do: item |> undecided?() |> unsettled(item)

  defp unsettled(true, _item), do: :undecided
  defp unsettled(false, %{decisions: decisions}) when decisions != %{}, do: :decided
  defp unsettled(false, %{outcome: :failed}), do: :failed
  defp unsettled(false, _item), do: :not_imported

  @doc "What `standing/1` says, in words, such as Needs your decision."
  @spec standing_word(atom()) :: String.t()
  def standing_word(:not_listed), do: dgettext("mishka_gervaz", "Not in the source")
  def standing_word(:left_out), do: dgettext("mishka_gervaz", "Left out by you")
  def standing_word(:connected), do: dgettext("mishka_gervaz", "Connected")
  def standing_word(:imported), do: dgettext("mishka_gervaz", "Imported")
  def standing_word(:undecided), do: plan_word(:undecided)
  def standing_word(:failed), do: dgettext("mishka_gervaz", "Import failed")
  def standing_word(:decided), do: dgettext("mishka_gervaz", "Decided: ready to import")
  def standing_word(:not_imported), do: dgettext("mishka_gervaz", "Not imported yet")

  @doc """
  Whether the admin's decision on `item` took effect: an import wrote the item by it, or connected
  it to the site's record, so it has a CMS record (`target_id`), and nothing on it waits for a
  decision now. Changing it then could only move a record written as new onto the site's own
  address, or leave one connected unwritten, so it stays
  (`MishkaCmsMigration.Resources.Changes.Decided`).
  """
  @spec settled?(map()) :: boolean()
  def settled?(%{decisions: decisions, target_id: id, outcome: outcome} = item)
      when decisions != %{} and is_binary(id) and outcome != :undecided,
      do: is_nil(waits_on(item))

  def settled?(_item), do: false

  @doc """
  Whether `item` waits for a decision no admin has made yet, as its Plan cell's Needs your decision
  says (`plan_cell/1`): it is not left out or mapped, and the conflict it waits on is not one an
  admin decided. What sits under it waits for that decision too
  (`MishkaCmsMigration.Workers.Helpers.Needs.parent/2`).
  """
  @spec undecided?(map()) :: boolean()
  def undecided?(%{left_out: true}), do: false
  def undecided?(%{mapped_id: id}) when is_binary(id), do: false
  def undecided?(item), do: item |> waits_on() |> code() |> undecided_on(item.decisions)

  defp undecided_on(nil, _decisions), do: false
  defp undecided_on(conflict, decisions), do: not is_map_key(decisions, conflict)

  @doc """
  What an admin may answer `conflict` with: `"keep"` and `"import"`, `"keep"` and `"leave_out"`,
  `"import"` and `"leave_out"`, or, for scripts, `"import"` (remove them) and `"trust"` (keep
  them), which no bulk choice makes; none for `nil` or a conflict this extension does not know. A
  record deleted for good in the CMS (`"deleted_in_cms"`) offers Import it again (`"import"`) and
  Leave it out (`"keep"`): the site stays as it is, and the item is skipped as deleted on every
  later run, not left out by the admin, so it is not asked again.
  """
  @spec choices(String.t() | nil) :: [String.t()]
  def choices(conflict), do: Map.get(@choices, conflict, [])

  @doc """
  Every conflict an admin may answer (`choices/1`), as the Decisions panel groups items by it and
  names each by `MishkaCmsMigration.MigrationRun.reason_label/2`.
  """
  @spec conflict_codes() :: [String.t()]
  def conflict_codes, do: Map.keys(@choices)

  @doc """
  The choice an item's earlier decisions carry to `conflict`, one a later run found on it that no
  admin has answered yet (`MishkaCmsMigration.Target.decision/3`): the choice the admin made on
  the item's other conflicts, when they all agree, and `conflict` offers it (`choices/1`). Only a
  conflict whose answer touches the item alone takes one: how its links are written
  (`"language_urls"`), the fallback for its widgets, a player it embeds and its component's name.
  A conflict whose answer changes something else, such as the site's own header, setting or
  language, a record an admin archived or deleted in the CMS, other pages or the item's place, is
  asked again, and so is a slug, whose answer a target reads also where no conflict was found, and
  any conflict while the item's decisions disagree. `nil` then.
  """
  @spec carried(%{String.t() => String.t()}, String.t()) :: String.t() | nil
  def carried(decisions, conflict) when conflict in @carried,
    do: decisions |> Map.values() |> Enum.uniq() |> offered(choices(conflict))

  def carried(_decisions, _conflict), do: nil

  defp offered([choice], choices), do: Enum.find(choices, &(&1 == choice))
  defp offered(_choices, _offered), do: nil

  @doc """
  The Decide… form's choices (`decision`'s `options`): the choices of the conflict the item the
  form has loaded waits on (`conflict/1`), in words, such as Keep the site's own and Use the
  WordPress one. None before the item is loaded, and for an item with no conflict, whose form
  shows Map to… instead.
  """
  @spec decision_options(map()) :: [{String.t(), String.t()}]
  def decision_options(%{form: %Phoenix.HTML.Form{data: %__MODULE__{} = item}}) do
    conflict = conflict(item)
    current = current_choice(conflict, item)
    reason = waits_on(item)

    for choice <- choices(conflict),
        do: {marked(choice_word(conflict, choice, reason), choice == current), choice}
  end

  def decision_options(_state), do: []

  @doc """
  The choice the Decide… form opens with for `item`: the one its options mark as current
  (`decision_options/1`), `nil` for an item no admin decided yet.
  """
  @spec current_decision(map()) :: String.t() | nil
  def current_decision(item), do: item |> conflict() |> current_choice(item)

  @doc """
  Why the item the Decide… form has loaded waits for a decision, shown above its choices: the
  reason its Plan cell gives, in the same words (`MishkaCmsMigration.MigrationRun.reason_label/2`),
  such as "This tag was deleted in Mishka CMS after it was imported", or the conflict an admin
  decided while the decision has not taken effect. `nil` before the item is loaded and for an item
  with no conflict, whose form shows Map to… instead.
  """
  @spec decision_reason(map()) :: String.t() | nil
  def decision_reason(%{form: %Phoenix.HTML.Form{data: %__MODULE__{} = item}}) do
    conflict = conflict(item)
    conflict_words(conflict, waited_on(conflict, item), item.source_kind)
  end

  def decision_reason(_state), do: nil

  defp waited_on(@parent_conflict, item), do: waits_for_parent(item)
  defp waited_on(_conflict, item), do: waits_on(item)

  defp conflict_words(nil, _reason, _kind), do: nil
  defp conflict_words(conflict, nil, kind), do: MigrationRun.reason_label(conflict, kind)
  defp conflict_words(_conflict, reason, kind), do: MigrationRun.reason_label(reason, kind)

  defp current_choice(conflict, %{decisions: decisions}) when is_map_key(decisions, conflict),
    do: Map.fetch!(decisions, conflict)

  defp current_choice("menu_goes_to", %{plan: plan}) when plan in [:created, :updated],
    do: "header"

  defp current_choice(_conflict, _item), do: nil

  defp marked(word, true), do: dgettext("mishka_gervaz", "%{choice} (current)", choice: word)
  defp marked(word, false), do: word

  @doc """
  The Map to… form's choices (`mapped_id`'s `options`): Import as its own, then the records of the
  item's kind's CMS resource (`MishkaCmsMigration.Target`) on its site, in the language the site
  leads with (`MishkaCmsCore.Runtime.Languages.primary/1`), by name, read as the admin. The kind
  and the site are the item's, the record the form has loaded to update (`state.form.data`); a
  form with no item loaded yet, a kind with no Map to… (`mappable?/1`) or one no target writes has
  Import as its own alone.
  """
  @spec map_options(map()) :: [{String.t(), String.t()}]
  def map_options(%{
        form: %Phoenix.HTML.Form{data: %__MODULE__{source_kind: kind, site_id: site_id}},
        current_user: user
      })
      when kind in @mappable do
    [{dgettext("mishka_gervaz", "Import as its own"), "__nil__"} | records(kind, site_id, user)]
  end

  def map_options(_state), do: [{dgettext("mishka_gervaz", "Import as its own"), "__nil__"}]

  @doc """
  What `:choose` does to the record an item was connected to when its mapping is taken away: an
  item an import connected (it recorded no `target_updated_at`) forgets that record, so the next
  run creates it, or meets it by its slug, as an item never written. An item an import wrote keeps
  its own record.
  """
  @spec unmapped(Ash.Changeset.t(), map()) :: Ash.Changeset.t()
  def unmapped(%{data: %{mapped_id: was, target_updated_at: nil}} = changeset, _context)
      when is_binary(was) do
    case Ash.Changeset.get_attribute(changeset, :mapped_id) do
      nil -> Ash.Changeset.force_change_attributes(changeset, target_id: nil, content_hash: nil)
      _mapped -> changeset
    end
  end

  def unmapped(changeset, _context), do: changeset

  @doc """
  What the Items table says when a row's Leave out, Bring back, Keep the site as it is or Import
  anyway (Gervaz's `on_row_action_error`) is refused only because a dry run or an import of the
  site is running (`MishkaCmsMigration.MigrationRun.refused_while_running?/1`): an info notice,
  "Not done. …" or "Not decided. …", in place of Gervaz's "… failed", answered `{:halt, socket}` so
  Gervaz puts none. Any other error is left to Gervaz.
  """
  @spec refused(atom(), term(), Phoenix.LiveView.Socket.t()) ::
          Phoenix.LiveView.Socket.t() | {:halt, Phoenix.LiveView.Socket.t()}
  def refused(action, reason, socket) do
    case MigrationRun.refused_while_running?(reason) do
      true ->
        words = not_done_words(action, Errors.extract_error_message(reason, MigrationRun))
        {:halt, BulkActionHooks.put_flash(socket, :info, words)}

      false ->
        socket
    end
  end

  @doc """
  `refused/3` for the bulk actions (`on_bulk_action_error`): every error of `summary` must be that
  refusal for the notice to replace Gervaz's flash.
  """
  @spec refused_bulk(BulkActionResult.t(), Phoenix.LiveView.Socket.t()) ::
          Phoenix.LiveView.Socket.t() | {:halt, Phoenix.LiveView.Socket.t()}
  def refused_bulk(
        %BulkActionResult{action_name: action, failed_errors: [_ | _] = errors},
        socket
      ),
      do: refused(action, Ash.Error.to_error_class(errors), socket)

  def refused_bulk(_summary, socket), do: socket

  defp not_done_words(action, why) when action in [:decide_keep, :decide_import, :decide],
    do: dgettext("mishka_gervaz", "Not decided. %{why}", why: why)

  defp not_done_words(_action, why), do: dgettext("mishka_gervaz", "Not done. %{why}", why: why)

  @doc """
  What the Items table says after its bulk Leave out, Bring back, Keep the site as it is or Import
  anyway changed the rows `summary` names (Gervaz's
  `MishkaGervaz.Table.Web.Events.BulkActionResult`): how many items it left out, brought back or
  decided, in a flash, and for a decision how many it left as they were, having no conflict that
  choice answers.
  """
  @spec chosen(BulkActionResult.t(), Phoenix.LiveView.Socket.t()) :: Phoenix.LiveView.Socket.t()
  def chosen(%BulkActionResult{action_name: action, succeeded_records: records}, socket)
      when is_map_key(@bulk_choices, action) do
    choice = Map.fetch!(@bulk_choices, action)
    decided = Enum.count(records, &(Map.get(&1.decisions, conflict(&1)) == choice))
    left = length(records) - decided
    kind = if left > 0, do: :warning, else: :success
    BulkActionHooks.put_flash(socket, kind, decided_words(decided, left))
  end

  def chosen(%BulkActionResult{action_name: action, succeeded_count: count}, socket),
    do: BulkActionHooks.put_flash(socket, :success, chosen_words(action, count))

  @doc """
  What the Items table says after a row's Leave out or Bring back changed `item`: Left out: or
  Brought back: and the item's title, in a flash, as the bulk ones say how many (`chosen/2`).
  """
  @spec chosen_row(map(), Phoenix.LiveView.Socket.t()) :: Phoenix.LiveView.Socket.t()
  def chosen_row(item, socket),
    do: BulkActionHooks.put_flash(socket, :success, chosen_row_words(item))

  defp chosen_row_words(%{left_out: true, title: title}) when is_binary(title) and title != "",
    do: dgettext("mishka_gervaz", "Left out: %{title}.", title: title)

  defp chosen_row_words(%{left_out: true}), do: chosen_words(:leave_out, 1)

  defp chosen_row_words(%{title: title}) when is_binary(title) and title != "",
    do: dgettext("mishka_gervaz", "Brought back: %{title}.", title: title)

  defp chosen_row_words(_item), do: chosen_words(:bring_back, 1)

  @doc """
  The Items table's Plan cell for `item`: what the last dry run would do with it, such as Would
  create, or, once an import met the item, what it planned, such as Planned: create
  (`planned_word/1`), as a pill (`data-role="item-plan"`, its `data-plan` the plan, or `connected` for an item the dry run
  connected to a record the CMS already held), the reason in words under it
  (`data-role="item-plan-reason"`, `MishkaCmsMigration.MigrationRun.reason_label/2`, which names
  the item's kind where the reason is about the item itself). A dash before
  the item's first dry run. An admin's choice is shown before the plan: Left out by you
  (`left_out`) for an item left out, Brought back for one brought back since the last dry run
  left it out, and Decided (`data-plan="decided"`), with the choice in words, for an item whose
  conflict an admin decided since the last run that met it. An item that waits for a decision reads
  Needs your decision, with the conflict in words, also when only its last import met it.
  """
  @spec plan_cell(map(), keyword()) :: Phoenix.LiveView.Rendered.t()
  def plan_cell(item, opts \\ []),
    do:
      item
      |> planned()
      |> Map.merge(%{
        role: "item-plan",
        reason_role: "item-plan-reason",
        chain: opts[:chain] != false && waits_chain(item, :plan_reason),
        item_id: item.id
      })
      |> pill()

  @doc """
  The Items table's Last import cell for `item`: what the last import did with it, as a pill
  (`data-role="item-outcome"`, its `data-outcome` the outcome), the reason in words under it
  (`data-role="item-reason"`), or Not imported (an empty `data-outcome`) for an item no import has
  met.

  An import that waited for a decision reads Needs your decision while the item still waits for
  it (`undecided?/1`). Once an admin answered that conflict, or nothing on the item waits any more,
  it reads Waited for your decision, with what holds now in its Plan cell's words
  (`plan_cell/1`), such as "Now decided: Header links: they show in the top bar" or "Now: Left
  out by you". It reads nothing more than the row holds.
  """
  @spec last_import_cell(map()) :: Phoenix.LiveView.Rendered.t()
  def last_import_cell(item),
    do:
      item
      |> imported()
      |> Map.merge(%{
        role: "item-outcome",
        reason_role: "item-reason",
        chain: waits_chain(item, :reason),
        item_id: item.id
      })
      |> pill()

  @doc """
  What waits for a decision no admin has made among the items of `run`'s source host on its site
  (`:waiting_for_decision`, `undecided?/1`), read as `user`: `%{kind: kind, conflict: conflict,
  count: count}` for each kind and conflict, the largest first. `search` narrows them to the items
  whose title holds it, whatever its case, or whose source id it is, with or without a leading `#`. One query, whatever the number
  of items: each kind and conflict is one row, with its count.
  """
  @spec waiting_groups(map(), map(), String.t() | nil) :: {:ok, [map()]} | {:error, term()}
  def waiting_groups(run, user, search \\ nil) do
    run
    |> waiting_query(user, search)
    |> Ash.Query.distinct([:source_kind, :waiting_conflict])
    |> Ash.Query.calculate(
      :waiting_count,
      :integer,
      Ash.Expr.expr(fragment("count(*) OVER (PARTITION BY ?, ?)", source_kind, waiting_conflict))
    )
    |> Ash.Query.select([:source_kind])
    |> Ash.Query.load(:waiting_conflict)
    |> Ash.read()
    |> grouped()
  end

  @doc """
  Answers `conflict` with `choice` on every item of `run`'s source host that waits for that
  decision (`:waiting_for_decision`), as `user`, through `:decide` as one atomic update
  (`Ash.bulk_update/4`, each item as `:choose` would answer it): those of `opts[:kinds]` alone
  when given, of the ids `opts[:ids]` alone when given, and whose title holds `opts[:search]` or
  whose source id it is when given. Answers how many it decided.

  A few queries whatever the number of items: the check that no run of the site is running, the
  update, which answers the ids it changed, and one update of the source host's runs
  (`MishkaCmsMigration.MigrationRun.refresh_decisions/2`), so their Result chips are drawn again. The items are not broadcast one by one: the caller
  draws them again once, as the Items page does.
  """
  @spec decide_waiting(map(), map(), String.t(), String.t(), keyword()) ::
          {:ok, non_neg_integer()} | {:error, term()}
  def decide_waiting(run, user, conflict, choice, opts \\ []) do
    run
    |> waiting_query(user, opts[:search])
    |> Ash.Query.filter(waiting_conflict == ^conflict)
    |> narrowed(:kinds, opts[:kinds])
    |> narrowed(:ids, opts[:ids])
    |> MishkaCmsMigration.decide_items(conflict, choice,
      actor: user,
      tenant: run.site_id,
      bulk_options: [
        strategy: :atomic,
        notify?: false,
        return_records?: true,
        select: [:id],
        return_errors?: true
      ]
    )
    |> bulk_decided()
    |> refreshed(run, user)
  end

  defp refreshed({:ok, _count} = decided, run, user) do
    MigrationRun.refresh_decisions(run, user)
    decided
  end

  defp refreshed(failed, _run, _user), do: failed

  defp waiting_query(run, user, search),
    do:
      __MODULE__
      |> Ash.Query.for_read(:waiting_for_decision, %{source_host: run.source_host},
        actor: user,
        tenant: run.site_id
      )
      |> waiting_searched(search)

  @doc """
  The Items table's search: `query` narrowed to the items whose title holds `search`, in any case,
  or whose source id holds it. A leading `#` is dropped, as the rows show a source id as `#157`.
  No search leaves `query` as it is.
  """
  @spec searched(Ash.Query.t(), String.t() | nil) :: Ash.Query.t()
  def searched(query, search) when is_binary(search),
    do: search |> search_text() |> search_for(query)

  def searched(query, _search), do: query

  defp search_for("", query), do: query

  defp search_for(text, query) do
    lower = String.downcase(text)

    Ash.Query.filter(
      query,
      contains(string_downcase(title), ^lower) or contains(source_id, ^text)
    )
  end

  defp search_text(search),
    do: search |> String.trim() |> String.trim_leading("#") |> String.trim()

  defp waiting_searched(query, search) when search in [nil, ""], do: query

  defp waiting_searched(query, search) do
    text = search_text(search)
    lower = String.downcase(text)
    Ash.Query.filter(query, contains(string_downcase(title), ^lower) or source_id == ^text)
  end

  defp narrowed(query, _field, nil), do: query
  defp narrowed(query, :kinds, kinds), do: Ash.Query.filter(query, source_kind in ^kinds)
  defp narrowed(query, :ids, ids), do: Ash.Query.filter(query, id in ^ids)

  defp grouped({:ok, rows}),
    do:
      {:ok,
       rows
       |> Enum.map(
         &%{
           kind: &1.source_kind,
           conflict: &1.waiting_conflict,
           count: &1.calculations.waiting_count
         }
       )
       |> Enum.sort_by(&{-&1.count, &1.conflict, &1.kind})}

  defp grouped({:error, error}), do: {:error, error}

  defp bulk_decided(%Ash.BulkResult{status: :success, records: records}),
    do: {:ok, length(records || [])}

  defp bulk_decided(%Ash.BulkResult{errors: errors}),
    do: {:error, Ash.Error.to_error_class(errors)}

  @doc """
  Every plan as a `{words, plan}` pair, in the order the report counts outcomes, then Decided: the
  items whose waiting decision an admin answered (`decided_waiting`), which the Plan cell reads as
  Decided although the stored plan is still `:undecided`.
  """
  @spec plan_options() :: [{String.t(), atom()}]
  def plan_options,
    do:
      Enum.map(@outcomes, &{plan_word(&1), &1}) ++
        [{dgettext("mishka_gervaz", "Decided"), :decided}]

  @doc """
  The Plan filter: `query` narrowed to the items whose Plan cell reads as `value` says
  (`plan_cell/1`). `"undecided"` keeps the items that wait for a decision no admin has made
  (`waits_for_decision`), also those only their last import left waiting, `"decided"` those whose
  waiting decision an admin answered (`decided_waiting`), and any other plan the items of that plan
  that wait for nothing. No value leaves `query` as it is.
  """
  @spec planned_as(Ash.Query.t(), term()) :: Ash.Query.t()
  def planned_as(query, value) when value in [nil, ""], do: query

  def planned_as(query, value) when value in [:decided, "decided"],
    do: Ash.Query.filter(query, decided_waiting)

  def planned_as(query, value) when value in [:undecided, "undecided"],
    do: Ash.Query.filter(query, waits_for_decision)

  def planned_as(query, value) do
    plan = Enum.find(@outcomes, &(Atom.to_string(&1) == to_string(value)))
    Ash.Query.filter(query, plan == ^plan and not waits_for_decision)
  end

  defp pill(assigns) do
    assigns =
      assigns
      |> Map.put_new(:chain, nil)
      |> Map.put_new(:item_id, nil)
      |> Map.put(:items_table, @items_table)

    ~H"""
    <div class="min-w-0">
      <span
        data-role={@role}
        data-plan={@role == "item-plan" && @key}
        data-outcome={@role == "item-outcome" && @key}
        class={[
          "inline-flex w-fit max-w-full items-center gap-[5px] rounded-[20px] px-[10px] py-[3px] text-[10px] font-bold",
          @class
        ]}
      >
        <MishkaCmsCore.CoreComponents.icon :if={@icon} name={@icon} class="size-[10px]" />{@word}
      </span>
      <div
        :if={@reason}
        data-role={@reason_role}
        class="mt-[4px] text-[11px] font-medium leading-[1.5] text-[#a8a5a0] [overflow-wrap:anywhere]"
      >
        {@reason}
      </div>
      <div
        :if={@chain}
        data-role="item-waits-chain"
        class="mt-[5px] flex flex-wrap items-center gap-x-1 gap-y-1"
      >
        <%= for {node, index} <- Enum.with_index(@chain) do %>
          <span :if={index > 0} class="text-[10px] text-[#c9c6bf]" aria-hidden="true">›</span>
          <button
            type="button"
            data-role="item-waits-node"
            data-source-id={node.source_id}
            data-standing={standing(node)}
            title={standing_word(standing(node))}
            phx-click={
              Phoenix.LiveView.JS.push("expand_row", value: %{id: @item_id}, target: @items_table)
            }
            class="inline-flex max-w-[140px] items-center gap-1 rounded-[6px] border border-[#ecebe6] bg-white px-1.5 py-[1px] text-[10.5px] font-semibold text-[#3a382f] hover:border-[#c3c1f0]"
          >
            <span class={["size-[6px] flex-none rounded-full", standing_dot(standing(node))]}></span>
            <span class="truncate">{node.title || "#" <> node.source_id}</span>
          </button>
        <% end %>
      </div>
    </div>
    """
  end

  defp waits_chain(%{ancestors: [_ | _] = ancestors} = item, :plan_reason),
    do: item.reason |> parent_part() |> plan_chain(item, ancestors)

  defp waits_chain(%{ancestors: [_ | _] = ancestors} = item, :reason),
    do: item |> waits_for_parent() |> chained(parent_part(item.reason), ancestors)

  defp waits_chain(_item, _field), do: nil

  defp plan_chain(nil, item, ancestors),
    do: item |> waits_for_parent() |> chained(parent_part(item.plan_reason), ancestors)

  defp plan_chain(_import_says_it, _item, _ancestors), do: nil

  defp chained(nil, _part, _ancestors), do: nil
  defp chained(_waits, nil, _ancestors), do: nil
  defp chained(_waits, _part, ancestors), do: ancestors

  defp standing_dot(:undecided), do: "bg-[#d99a00]"
  defp standing_dot(:imported), do: "bg-[#177a53]"
  defp standing_dot(standing) when standing in [:connected, :decided], do: "bg-[#5b57d6]"
  defp standing_dot(standing) when standing in [:not_listed, :failed], do: "bg-[#c0473d]"
  defp standing_dot(_not_imported_or_left_out), do: "bg-[#bcb9b2]"

  defp chosen_words(:leave_out, count),
    do: dngettext("mishka_gervaz", "%{count} item left out.", "%{count} items left out.", count)

  defp chosen_words(:bring_back, count),
    do:
      dngettext(
        "mishka_gervaz",
        "%{count} item brought back.",
        "%{count} items brought back.",
        count
      )

  defp decided_words(decided, 0),
    do: dngettext("mishka_gervaz", "%{count} item decided.", "%{count} items decided.", decided)

  defp decided_words(decided, left),
    do:
      decided_words(decided, 0) <>
        " " <>
        dngettext(
          "mishka_gervaz",
          "%{count} left as it was: nothing on it takes this choice.",
          "%{count} left as they were: nothing on them takes this choice.",
          left
        )

  defp choice_word("language_missing", "import", "language_missing: " <> language),
    do:
      dgettext("mishka_gervaz", "Add %{language} to the site",
        language: Languages.name(language) || language
      )

  defp choice_word(conflict, choice, _reason), do: choice_word(conflict, choice)

  defp choice_word("language_missing", "import"),
    do: dgettext("mishka_gervaz", "Add its language to the site")

  defp choice_word("language_missing", "leave_out"),
    do: dgettext("mishka_gervaz", "Leave this translation out")

  defp choice_word("language_unknown", "import"),
    do: dgettext("mishka_gervaz", "Import it in the site's main language")

  defp choice_word("language_unknown", "keep"),
    do: dgettext("mishka_gervaz", "Wait, to import the site's export file instead")

  defp choice_word("scripts", "import"), do: dgettext("mishka_gervaz", "Remove them")

  defp choice_word("scripts", "trust"),
    do: dgettext("mishka_gervaz", "Keep them (I trust this content)")

  defp choice_word("archived_in_cms", "import"),
    do: dgettext("mishka_gervaz", "Restore it from the archive")

  defp choice_word("archived_in_cms", "leave_out"),
    do: dgettext("mishka_gervaz", "Leave it archived, and import what names it without it")

  defp choice_word("deleted_in_cms", "import"), do: dgettext("mishka_gervaz", "Import it again")
  defp choice_word("deleted_in_cms", "keep"), do: dgettext("mishka_gervaz", "Leave it out")

  defp choice_word("unsupported_widgets", "import"),
    do: dgettext("mishka_gervaz", "Import with the fallback HTML for those parts")

  defp choice_word("unsupported_widgets", "leave_out"),
    do: dgettext("mishka_gervaz", "Leave the page out")

  defp choice_word("site_has_own", "keep"), do: dgettext("mishka_gervaz", "Keep the site's own")

  defp choice_word("site_has_own", "import"),
    do: dgettext("mishka_gervaz", "Use the WordPress one")

  defp choice_word("header_has_links", "keep"),
    do: dgettext("mishka_gervaz", "Keep the site's own")

  defp choice_word("header_has_links", "import"),
    do: dgettext("mishka_gervaz", "Replace with the imported menu")

  defp choice_word("menu_goes_to", "header"),
    do: dgettext("mishka_gervaz", "Header links: they show in the top bar")

  defp choice_word("menu_goes_to", "footer"),
    do:
      dgettext(
        "mishka_gervaz",
        "Footer links: they show beside the footer's links, a nested menu listed flat in order"
      )

  defp choice_word("menu_goes_to", "component"),
    do:
      dgettext(
        "mishka_gervaz",
        "A component: it can be placed on any page or layout with its component name"
      )

  defp choice_word("component_name_taken", "keep"),
    do: dgettext("mishka_gervaz", "Use the existing component")

  defp choice_word("component_name_taken", "leave_out"),
    do: dgettext("mishka_gervaz", "Leave out")

  defp choice_word("menu_goes_to", "leave_out"), do: dgettext("mishka_gervaz", "Leave out")

  defp choice_word("footer_has_links", "keep"),
    do: dgettext("mishka_gervaz", "Keep the site's own")

  defp choice_word("footer_has_links", "import"),
    do: dgettext("mishka_gervaz", "Replace with the imported menu")

  defp choice_word("slug_taken", "keep"),
    do: dgettext("mishka_gervaz", "Connect to the existing record")

  defp choice_word("slug_taken", "import"),
    do: dgettext("mishka_gervaz", "Import as new with another slug")

  defp choice_word("address_taken", "import"),
    do: dgettext("mishka_gervaz", "Import with another slug, so its address is free")

  defp choice_word("address_taken", "leave_out"), do: dgettext("mishka_gervaz", "Leave out")

  defp choice_word("redirect_edited", "import"),
    do:
      dgettext(
        "mishka_gervaz",
        "Let the import fix it: archive it if it hides its post's address, else send it to the post"
      )

  defp choice_word("redirect_edited", "keep"),
    do: dgettext("mishka_gervaz", "Keep the redirect as I edited it")

  defp choice_word("same_file", "keep"), do: dgettext("mishka_gervaz", "Keep both")
  defp choice_word("same_file", "import"), do: dgettext("mishka_gervaz", "Use the original")

  defp choice_word("blog_missing", "keep"), do: dgettext("mishka_gervaz", "Wait for the Blog")
  defp choice_word("blog_missing", "leave_out"), do: dgettext("mishka_gervaz", "Leave out")

  defp choice_word("unread", "keep"),
    do: dgettext("mishka_gervaz", "Wait, to repair it at the source and read it again")

  defp choice_word("unread", "leave_out"), do: dgettext("mishka_gervaz", "Leave it out")

  defp choice_word("player_not_allowed", "keep"),
    do: dgettext("mishka_gervaz", "Wait for an admin")

  defp choice_word("player_not_allowed", "import"),
    do: dgettext("mishka_gervaz", "Import without the player")

  defp choice_word("language_urls", "keep"), do: dgettext("mishka_gervaz", "Wait")

  defp choice_word("language_urls", "import"),
    do: dgettext("mishka_gervaz", "Write links for the site's current mode")

  defp choice_word("draft_pages", "keep"),
    do: dgettext("mishka_gervaz", "Leave those links out of the menu")

  defp choice_word("parent_missing", "import"),
    do: dgettext("mishka_gervaz", "Import it without its parent, at the top level")

  defp choice_word("parent_missing", "keep"),
    do: dgettext("mishka_gervaz", "Wait until its parent is imported")

  defp choice_word("draft_pages", "import"),
    do: dgettext("mishka_gervaz", "Publish the linked pages")

  defp records(kind, site_id, user), do: kind |> Target.fetch() |> records_of(site_id, user)

  defp records_of({:ok, target}, site_id, user) do
    language = Languages.primary(site_id)

    target.resource()
    |> Ash.Query.filter(language == ^language)
    |> Ash.Query.sort(name: :asc)
    |> Read.call(%{actor: user, site_id: site_id})
    |> Enum.map(&{&1.name, &1.id})
  end

  defp records_of({:error, :not_installed}, _site_id, _user), do: []

  defp planned(%{left_out: true}),
    do: %{
      key: "left_out",
      word: dgettext("mishka_gervaz", "Left out by you"),
      class: "bg-[#f2f1ec] text-[#6d6a63]",
      icon: "hero-eye-slash",
      reason: nil
    }

  defp planned(%{mapped_id: id, mapped_paths: %{name: name}}) when is_binary(id),
    do: %{
      key: "mapped",
      word: dgettext("mishka_gervaz", "Connected"),
      class: "bg-[#eeedfb] text-[#5b57d6]",
      icon: "hero-link",
      reason: dgettext("mishka_gervaz", "Mapped by you to %{name}", name: name)
    }

  defp planned(%{mapped_id: id} = item) when is_binary(id),
    do: said(:skipped, plan_word(:skipped), "mapped_missing", item.source_kind)

  defp planned(item), do: item |> waits_on() |> waiting(item)

  defp waiting(nil, item), do: as_planned(item)
  defp waiting(reason, item), do: reason |> code() |> waiting(reason, item)

  defp waiting(conflict, reason, %{decisions: decisions}) when is_map_key(decisions, conflict),
    do: %{
      key: "decided",
      word: dgettext("mishka_gervaz", "Decided"),
      class: "bg-[#eeedfb] text-[#5b57d6]",
      icon: "hero-check",
      reason: choice_word(conflict, Map.fetch!(decisions, conflict), reason)
    }

  defp waiting(_conflict, reason, item),
    do: said(:undecided, plan_word(:undecided), reason, item.source_kind)

  defp waits_on(%{plan: :undecided, plan_reason: reason}) when is_binary(reason), do: reason

  defp waits_on(%{plan: nil, outcome: :undecided, reason: reason}) when is_binary(reason),
    do: reason

  defp waits_on(%{plan: plan, outcome: :undecided, reason: reason, decisions: decisions})
       when plan in [:created, :updated] and is_binary(reason),
       do: reason |> code() |> undecided(reason, decisions)

  defp waits_on(_item), do: nil

  defp undecided(conflict, _reason, decisions) when is_map_key(decisions, conflict), do: nil
  defp undecided(_conflict, reason, _decisions), do: reason

  defp movable(%{source_kind: "menu", target_id: nil}), do: "menu_goes_to"
  defp movable(_item), do: nil

  defp open_decision(item), do: item |> settled?() |> decided_conflict(item.decisions)

  defp decided_conflict(false, decisions), do: decisions |> Map.keys() |> Enum.min(fn -> nil end)
  defp decided_conflict(true, _decisions), do: nil

  defp parent_conflict(item), do: item |> waits_for_parent() |> parent_conflict_of()

  defp parent_conflict_of(nil), do: nil
  defp parent_conflict_of(_reason), do: @parent_conflict

  defp parent_decided(%{@parent_conflict => _choice}), do: @parent_conflict
  defp parent_decided(_decisions), do: nil

  defp parent_part(nil), do: nil

  defp parent_part(reason),
    do: reason |> String.split("; ") |> Enum.find(&(code(&1) in @parent_waits))

  defp code(nil), do: nil
  defp code(reason), do: reason |> String.split(": ", parts: 2) |> hd()

  defp as_planned(%{plan: :skipped, plan_reason: "left_out_by_admin"}),
    do: %{
      key: "brought_back",
      word: dgettext("mishka_gervaz", "Brought back"),
      class: "bg-[#f7f6f2] text-[#8a877f]",
      icon: "hero-arrow-uturn-left",
      reason: dgettext("mishka_gervaz", "Run a dry run again to see its plan")
    }

  defp as_planned(%{plan: nil}), do: none("", dgettext("mishka_gervaz", "No dry run yet"))

  defp as_planned(%{plan: :skipped, plan_reason: "connected"}),
    do: %{
      key: "connected",
      word: dgettext("mishka_gervaz", "Connected"),
      class: "bg-[#eeedfb] text-[#5b57d6]",
      icon: "hero-link",
      reason: nil
    }

  defp as_planned(%{plan: plan, plan_reason: reason, outcome: nil} = item),
    do: said(plan, plan_word(plan), reason, item.source_kind)

  defp as_planned(%{plan: plan, plan_reason: reason} = item),
    do: said(plan, planned_word(plan), reason, item.source_kind)

  defp imported(%{outcome: nil}), do: none("", dgettext("mishka_gervaz", "Not imported"))

  defp imported(%{outcome: :undecided, reason: reason} = item) when is_binary(reason),
    do: item |> waits_as_imported?(code(reason)) |> waited(item)

  defp imported(%{outcome: outcome} = item),
    do: said(outcome, MigrationRun.outcome_word(outcome), item.reason, item.source_kind)

  defp waits_as_imported?(%{decisions: decisions}, conflict) when is_map_key(decisions, conflict),
    do: false

  defp waits_as_imported?(item, _conflict), do: undecided?(item)

  defp waited(true, item),
    do: said(:undecided, MigrationRun.outcome_word(:undecided), item.reason, item.source_kind)

  defp waited(false, item),
    do: %{
      key: "undecided",
      word: dgettext("mishka_gervaz", "Waited for your decision"),
      class: "bg-[#eeedfb] text-[#5b57d6]",
      icon: "hero-check",
      reason: item |> planned() |> planned_now()
    }

  defp planned_now(%{key: "decided", reason: choice}),
    do: dgettext("mishka_gervaz", "Now decided: %{choice}", choice: choice)

  defp planned_now(%{key: key}) when key in @planned_keys,
    do: planned_now(%{word: key |> String.to_existing_atom() |> plan_word()})

  defp planned_now(%{word: word}), do: dgettext("mishka_gervaz", "Now: %{plan}", plan: word)

  defp said(key, word, reason, kind),
    do: %{
      key: to_string(key),
      word: word,
      class: MigrationRun.outcome_class(key),
      icon: MigrationRun.outcome_icon(key),
      reason: reason && MigrationRun.reason_label(reason, kind)
    }

  defp none(key, word),
    do: %{key: key, word: word, class: "bg-[#f7f6f2] text-[#bcb9b2]", icon: nil, reason: nil}

  @doc """
  What a plan says in words, as the Plan cell and the Plan filter say it, such as Would create for
  `:created`.
  """
  @spec plan_word(atom()) :: String.t()
  def plan_word(:created), do: dgettext("mishka_gervaz", "Would create")
  def plan_word(:updated), do: dgettext("mishka_gervaz", "Would update")
  def plan_word(:skipped), do: dgettext("mishka_gervaz", "Would skip")
  def plan_word(:failed), do: dgettext("mishka_gervaz", "Would fail")
  def plan_word(:undecided), do: dgettext("mishka_gervaz", "Needs your decision")

  @doc """
  What a plan says in words once an import has met the item, as history, such as Planned: create
  for `:created`: the Plan cell then shows what the last dry run planned, and the Last import cell
  what was done.
  """
  @spec planned_word(atom()) :: String.t()
  def planned_word(:created), do: dgettext("mishka_gervaz", "Planned: create")
  def planned_word(:updated), do: dgettext("mishka_gervaz", "Planned: update")
  def planned_word(:skipped), do: dgettext("mishka_gervaz", "Planned: skip")
  def planned_word(:failed), do: dgettext("mishka_gervaz", "Planned: fail")
  def planned_word(:undecided), do: plan_word(:undecided)
end
