# Mishka CMS Migration usage rules

For who builds on Mishka CMS Migration inside a Mishka CMS: a host, a plugin or another extension.

Mishka CMS Migration moves a site from another system into a CMS site; WordPress is the source that ships. It keeps runs,
their items and their log. Every CMS record is written by the CMS's own actions as the admin who pressed Import. A plugin
may add a source or a target, convert content, change or skip an item, and hear that an import finished.

## Rules

- Reach it through the actions of its resources and the events below; never write its tables, and never set a status
  yourself.
- Reading, creating, starting and cancelling a run takes `admin:dashboard:migration` or `admin:api:migration`; a site user
  reaches its own site's runs, a master every site's. Job steps are refused to every actor.
- A host lists `MishkaCmsMigration` in `ash_domains`, runs `mix ash.codegen`, and gives Oban a `migration` queue.
- `config :mishka_cms_migration, allow_private_addresses: true` is for development alone.
- A plugin's payload may hold personal data: keep it out of logs.

## More

- [usage-rules/events.md](usage-rules/events.md): every event and what a plugin is handed.
- [usage-rules/api.md](usage-rules/api.md): the code interfaces, plugin contracts, telemetry and routes.
