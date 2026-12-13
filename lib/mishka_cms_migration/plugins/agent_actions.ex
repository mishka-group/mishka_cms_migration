# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_migration/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsMigration.Plugins.AgentActions do
  @moduledoc """
  Every action of the migration an agent may call, on the core's `"agent:actions"` event
  (`MishkaCmsCore.Agent.Actions`): each action of `MishkaCmsMigration` becomes one plain map named
  `migration:<resource>:<action>`, paired with its `master_` twin, in the `content` group, with
  its own description as the summary, unless it is skipped below with the reason why. The CMS hub
  reads the maps and runs them as the person the agent acts for, so the resources' own policies
  decide what that person may do, as they do on the Migration page.

      MishkaCmsCore.Agent.Actions.lookup("migration:migration_run:start_import")
      #=> %{name: "migration:migration_run:start_import", resource: MishkaCmsMigration.MigrationRun,
      #     action: :start_import, master_action: nil, type: :update, group: "content",
      #     open_to: :staff, rule: :ask, ...}

  ## A run, the way an admin makes one

  An agent takes the steps the New import window and the Runs table take, each an action:

    1. `migration:migration_run:import_choices` — the installed sources with the connection keys
       each asks for or the export file it reads, what to bring, the choices for the run with
       their defaults, and the site's languages (`MishkaCmsMigration.Resources.Actions.ImportChoices`);
    2. `migration:migration_run:create` — the run, with its source, connection, secret, `bring`,
       `options` and `language`; a source that reads a file is handed it by `file_address` or
       `file_content`, held to the window's upload (`MishkaCmsMigration.Resources.Changes.SourceFile`);
    3. `migration:migration_run:start_dry_run` — the dry run, which writes nothing on the site;
    4. `migration:migration_run:read` and `migration:migration_item:read` — what it found, and
       `migration:migration_item:waiting_for_decision` — what waits for the admin;
    5. `migration:migration_run:start_import` — the import, once the dry run has reported.

  ## Rules

  A rule is the least a reader of the event asks before the action runs; a site may ask for more,
  never for less.

    * `:person` — only a person runs it, never an agent alone:
      * every answer to a conflict an import met, an item that waits as "needs your decision":
        an item's `choose` (its decision, or the CMS record it is mapped to), `decide_keep`,
        `decide_import` and `decide` (one answer for every item waiting on a conflict). An agent
        reads what waits and the admin decides, so an import never picks for the admin;
      * a run's `cancel`, which cannot be undone: it deletes the run's export file and its sealed
        secret, and the run never runs again.
    * `:ask` — a person says yes first:
      * a run's `start_import` and `import_items`, which write into the site;
      * a run's `create`, which signs in to another site with the secret it is given, or downloads
        an export file from the address it is given;
      * an item's `leave_out`, one of the answers a waiting item takes; `bring_back` undoes it and
        runs alone.

  Everything else is a read, a dry run (`start_dry_run`, `dry_run_items`), which writes nothing on
  the site, or what the choices for a new run are, and runs alone.

  ## Skipped

  The steps of a run's own jobs and the rows they write, which every actor is refused and only
  AshOban, or the job it runs, passes (`AshOban.Checks.AshObanInteraction`); each skip says which.
  `MishkaCmsMigration.Plugins.AgentActionsTest` fails when an action is neither declared nor
  skipped.
  """

  alias MishkaCmsMigration.{MigrationItem, MigrationLog, MigrationRun}

  use MishkaCmsCore.Agent.Actions,
    domains: [MishkaCmsMigration],
    prefix: "migration",
    group: "content",
    skip: [
      {MigrationRun, [:run_dry_run, :run_import],
       "the dry run's and the import's own jobs, queued by start_dry_run, start_import, dry_run_items and import_items"},
      {MigrationRun, [:finish_dry_run, :finish_import, :finish_items, :record_progress, :fail],
       "saved by a run's job as it walks the source and when it ends, refused to every actor"},
      {MigrationItem, [:record, :record_outcome, :record_plan],
       "written by a run's job for each item it walks, refused to every actor; an agent reads the items"},
      {MigrationItem, [:forget_plan, :forget_deleted_decision],
       "kept by a run's job as it walks the source, refused to every actor"},
      {MigrationLog, [:record],
       "written once each step of a run is saved, refused to every actor; an agent reads the log"}
    ],
    rules: [
      {MigrationRun, :create, :ask},
      {MigrationRun, :start_import, :ask},
      {MigrationRun, :import_items, :ask},
      {MigrationRun, :cancel, :person},
      {MigrationItem, :choose, :person},
      {MigrationItem, :decide_keep, :person},
      {MigrationItem, :decide_import, :person},
      {MigrationItem, :decide, :person},
      {MigrationItem, :leave_out, :ask}
    ]
end
