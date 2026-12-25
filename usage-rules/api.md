# Code interfaces, plugin contracts and routes

## Code interfaces of `MishkaCmsMigration`

Each takes `actor:` and, for a site, `tenant:`.

| Function | Does |
|---|---|
| `import_choices/1`, `master_import_choices/1` | what a new run can be given |
| `create_run/2` | a run: `source`, `source_host`, `connection`, `secret`, `options` and more |
| `start_dry_run/2`, `start_import/2` | queue the job |
| `dry_run_items/3`, `import_items/3` | the same for picked items, at most 100 ids |
| `cancel_run/2` | ends a run and clears its secret and file |
| `leave_out_item/2`, `bring_back_item/2`, `map_item/3`, `decide_item/3` | an admin's choices on an item |

The `record_*`, `finish_*` and `fail_run` interfaces are the jobs' own.

## Plugin contracts

`MishkaCmsMigration.Source` and `MishkaCmsMigration.Target`: `use` them, and read their moduledocs.

## Telemetry

Events under `[:mishka_cms_migration, …]`, listed with their measurements in `MishkaCmsMigration.Workers`.

## Routes

Admin only: `/admin/dashboard/migration` and `/admin/dashboard/migration/runs/:run/items`.
