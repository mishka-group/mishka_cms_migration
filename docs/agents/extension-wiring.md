# Extension wiring: how Mishka CMS Migration joins Mishka CMS

Read this before adding a page, a route, a menu entry or a plugin. The host and core never name this extension, so removing
the package removes everything it added.

| Part | Where | What it gives |
|---|---|---|
| Plugins | `lib/mishka_cms_migration/application.ex`, `plugins/0` | sources, targets, install, menu, the Blog's button, activity, agent actions; it also attaches the handler for discarded jobs |
| Routes | `lib/mishka_cms_migration_web/routes.ex` (`MishkaCmsCore.ExtensionRouter`) | `/migration` and `/migration/runs/:run/items` under `/admin/dashboard` |
| Menu and page permission | `sidebar_menu.ex` | the entry under Plugins, `admin:dashboard:migration` |
| Install on a site | `provision.ex` | the permissions `admin:dashboard:migration` and `admin:api:migration`; no pages, blocks or settings |
| Domain | `lib/mishka_cms_migration.ex` | the resources |

A hook works only once it is in `plugins/0`.

## What a host does

As `README.md`, "In a host": add `MishkaCmsMigration` to `ash_domains`, run `mix ash.codegen` for its tables, give Oban a
`migration` queue (the host starts Oban), and install it on a site from the CMS's installer. A host that develops against a
local WordPress sets `allow_private_addresses` in its own dev config.

## Alone

`config/` names this repo's own repo and test endpoint, and lists the core's domains and the Blog's, so `mix ash.codegen` can
make the test database's tables.

## Files to copy from

The other extensions' wiring: `mishka_document` and `mishka_blog` in the `__extensions/` folder of the CMS checkout
(`application.ex`, `routes.ex`, `sidebar_menu.ex`, `provision.ex`).
