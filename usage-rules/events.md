# Events

Fired through `MishkaInstaller.Event.Hook.call/3` during an import; a dry run fires none. Each payload carries `site_id`,
`run_id`, `source` and `source_host`; a plugin with `call/2` also gets `meta: %{actor: actor, site_id: site_id}`.

| Event | When | Payload besides those | The answer |
|---|---|---|---|
| `migration:content:convert` | a piece of content the source could not convert | `kind`, `source_id`, `name`, `attrs`, `raw`, `html: nil` | set `html`; else the piece is kept as escaped text |
| `migration:item:before_import` | an item about to be written | `outcome` (`:created` or `:updated`), `item` (`MishkaCmsMigration.Source.Item`), `reason: nil` | a changed `item` (its `kind` and `source_id` stay), or `outcome: :skipped` with a `reason` |
| `migration:import:finished` | an import is done and saved | `report` (`MishkaCmsMigration.Report`) | not used |

Answer the payload with all its keys. When a plugin of the first two raises, answers something else or is not loaded, the
item is skipped.

`migration:sources` and `migration:targets` are not fired: a source or a target registers on them.
