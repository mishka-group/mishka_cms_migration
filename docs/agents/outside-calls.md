# Secrets and calls to the outside

Read this before you touch a source's secret, or anything that asks something outside the server. No key is handed out and
no webhook is sent or received.

| What is called | By |
|---|---|
| the WordPress site's REST API | `sources/wordpress.ex` |
| an export file handed by its address | `resources/__changes/source_file.ex` |
| the files an import downloads | `targets/cms_media.ex` |
| Google Fonts, for the fonts of a stylesheet | `targets/cms_stylesheet.ex` |

The one secret of a source (a WordPress application password) is sealed on the run (`connection_secret`) with
`Phoenix.Token.encrypt/4` under a salt of this extension's own, opened by the job each time it connects, and cleared when the
run is cancelled. The export file is kept outside the served folder and deleted when the run is cancelled.

## What must stay true

1. **A secret goes one way**: out of `connection` into its sealed column. No page, log, event, telemetry or JSON has it.
2. **An address a person or an agent typed is judged before it is reached** (`MishkaCmsMigration.Source.reach/2`, the core's
   `SafeFetch`): `https`, public, and reached at the address that was judged. Up to three redirects, each judged again.
3. `allow_private_addresses` is for development and tests alone, and never holds for an agent.
4. **A time-out says nothing about what was done** on the other side.
5. A refusal is shown in words; what a source raised is never shown with the secret in it.

## Secrets and AI

Hard rules 11 and 29 in full.

- **No secrets** in files, issues, commits or chat. The source's secret is sealed on its run, handed only to the source that
  connects with it. What a failure may say of a person: [errors.md](../principles/errors.md).
- **AI only through Mishka Automation**: this extension calls no model. It offers its actions to agents on the core's
  `agent:actions` event, where the resources' policies decide, and some ask a person first
  (`lib/mishka_cms_migration/plugins/agent_actions.ex`).

The export file a developer makes and the recorded fixtures hold test data only.
