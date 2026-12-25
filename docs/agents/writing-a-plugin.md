# Write a plugin

For who adds something to Mishka CMS Migration from another package, and for Mishka CMS Migration when it adds something to
another extension. A plugin is one or more modules in a package of its own: with the package removed, nothing of it is left.
How the events are fired: [events-and-plugins.md](events-and-plugins.md).

## A plugin of this extension

| To add | Write | The contract |
|---|---|---|
| another system to move from | `use MishkaCmsMigration.Source, id: ..., label: ...` | the moduledoc of `MishkaCmsMigration.Source` |
| a kind of item to write | `use MishkaCmsMigration.Target, kind: ..., resource: ...` | the moduledoc of `MishkaCmsMigration.Target` |
| a converter of a shortcode or block | a hook on `migration:content:convert` | `MishkaCmsMigration.Events` |
| a change or a skip of an item | a hook on `migration:item:before_import` | the same |
| something after an import | a hook on `migration:import:finished` | the same |

The application of the package supervises the module, as every mishka_installer plugin. That is the whole registration. The
test plugins in `test/support/plugins/` are small whole examples; no test case for another package is shipped.

## What a plugin is held to

- **It never acts for another site.** Every call carries the `site_id` it was given.
- **It never writes in a question**, and answers the payload it is handed with all its keys.
- **It never counts on a notice to arrive.** Queue a job in it when missing one matters, and make the job safe to run twice
  ([jobs-that-run-twice.md](jobs-that-run-twice.md)).
- **It never writes a person down.** No email, name, address or payload in a log, an error, telemetry or a job's arguments.
- **It never calls a resource with `authorize?: false`** to write what the admin could not.

## A plugin of this extension for another

| Event | Module | What it gives |
|---|---|---|
| `installer:extension:install` | `provision.ex` | installing on a site |
| `sidebar:menus` | `sidebar_menu.ex` | the menu entry and the pages' permission |
| `blog:dashboard:actions` | `blog_action.ex` | the Blog dashboard's Import button |
| `activity:sources` | `activity.ex` | the runs' log in the activity log |
| `agent:actions` | `plugins/agent_actions.ex` | the actions an agent may call, or why one is kept out |

A new action of a resource is declared or skipped with a reason in `agent_actions.ex`.

Mishka Blog is an optional dependency: each Blog target is defined only where the Blog is loaded, and the items of those
kinds wait on a node without it. Another extension is reached the same way, or through its events. A module that `use`s its
contract is compiled only when the package is there.
