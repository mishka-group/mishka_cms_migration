# Guardrails

The full gate is `mix ci` (it runs in the test env; the steps are the `ci` alias of `mix.exs`). No rule a tool holds is
repeated in `AGENTS.md`.

**CI on GitHub** (`.github/workflows/ci.yml`) calls the shared Mishka workflow (see `.claude/skills/mishka-ci/`) with a
PostgreSQL service and four test partitions, and with `credo`, `dialyzer` and `ex_dna` off; `sobelow` is off there unless a
caller turns it on. So those four run only in `mix ci`, on your machine. On GitHub: `hex.audit`, the unused locks,
`deps.audit`, compile, format and the tests. `.github/workflows/hex-audit.yml` also runs `mix hex.audit` on every push, pull
request and day.

One-time per clone: `git config core.hooksPath .githooks`.

| Step | Tool | Catches |
|---|---|---|
| Dangerous git | `.claude/hooks/block-dangerous-git.sh` | push, hard reset, clean, forced branch delete by an agent. It matches text: the rule is what holds |
| Not to be undone | `permissions` in `.claude/settings.json` | a forced push, a lost stash, a Hex release, an edit of a generated migration, a read of a `.env` file; a PR merge asks |
| Commit hook | `.githooks/pre-commit` | format and `credo --strict` on staged files |
| Push hook | `.githooks/pre-push` | says how far the branch is behind `master`, and that code changed with no test; it never stops a push |
| Audit | `mix hex.audit`, `mix deps.audit` | retired or vulnerable packages |
| Unused locks | `mix deps.unlock --check-unused` (GitHub only) | a lock no dependency needs |
| Compile | `mix compile --warnings-as-errors` | every warning |
| Format | `mix format --check-formatted` | style drift |
| Lint | `mix credo --strict` (with `ex_slop` and `jump_credo_checks`, `.credo.exs`) | bugs, smells, patterns written by habit |
| Security | `mix sobelow --config` (`.sobelow-conf`) | unsafe code and config |
| Types | `mix dialyzer` | wrong shapes |
| Copies | `mix ex_dna --max-clones 0` | copied code |
| Tests | `mix test` (on GitHub with `--warnings-as-errors`) | behaviour |
| Licenses | `reuse lint` (`.github/workflows/reuse.yml`) | a file with no SPDX header or entry |

**What the first two rows do not hold.** Both match the text of a command, not what it does: a script, an
alias or `git -C <dir> push --force` passes, and an `Edit`
rule does not see a program that writes the file itself, nor a `Read` rule a `grep -r` or a script that prints it. They stop a slip. What must hold whoever runs
it needs branch protection on GitHub. A command that is refused goes to the owner, never to another
spelling. The settings count only in a session started at the root of this repo.

## Project checks

Rules no general tool knows become tests here. A `FRICTION.md` row seen twice becomes one.

| Check | Where | Catches |
|---|---|---|
| The files for agents are true | `test/mishka_cms_migration/agent_files_test.exs` | a hard rule taken out, renamed or renumbered; a page under `docs/` the index cannot reach, an ADR missing from the list or a heading, a number used twice, a link or path to nothing; `AGENTS.md` over 2,600 words, a page of `docs/principles/` over 600 or without its line |
| One site never reaches another's runs | `test/mishka_cms_migration/site_boundary_test.exs` | a site user acting on another site; an item recorded by anybody but a job |
| A source reaches only public addresses | `test/mishka_cms_migration/safe_addresses_test.exs` | an address inside the server's network that an agent or a person on a production node could reach |
| The events carry what they say | `test/mishka_cms_migration/events_test.exs` | a changed payload, a plugin that fails and lets the item through |

## Checks worth having here

Each one stands in a sibling extension: copy its shape when this project has what it guards, and give it a line in the table
above. Paths are of the public repos.

| Check | See | Catches |
|---|---|---|
| Every resource has its authorizer | `mishka_commerce/test/mishka_commerce/authorizers_test.exs` | a resource with no policies; a `system_` action a person passes |
| The schema is what the resources say | `mishka_commerce/test/mishka_commerce_test.exs` | a table or a column that drifted from its resource; a job in a queue the extension does not declare |
| A failure is written down with nothing of a person | `mishka_commerce/test/mishka_commerce/safe_failures_test.exs` | an exception's message or an `inspect` in a log, outside the one module that logs failures |
| A plugin runs only through the runner | the same file | a `Hook.call` on an event of ours, or on a computed name |
| A map with known keys is a guarded_struct | `mishka_commerce/test/mishka_commerce/code_design_test.exs` | an attribute of type `:map` that no `guardedstruct` checks, and a `defstruct`, outside the exceptions named there |
| The code follows the design skill | the same file | a telemetry event outside `[:mishka_cms_migration, …]`; `Ecto.Query` or `authorize?: false` in `mishka_cms_migration_web`; `validate present([a, b])`; a text in another language than English; a query of `data_layer_query` that names no site; a new comment above a `defp` (a file counts the old ones, and only gets shorter) |
| Every table and form is mishka_gervaz's | `mishka_commerce/test/mishka_commerce_web/no_hand_markup_test.exs` | a `<table>`, `<form>`, `<.form>` or `<input>` written by hand outside the adapter, templates and field types |
| A table shows and runs no more than gervaz allows | `mishka_commerce/test/mishka_commerce_web/templates/gate_test.exs` | a column, filter, action or field shown to who may not see it; a hidden action run by an event sent by hand; a table without the gate |
| A permission name is written whole | `mishka_automation/test/mishka_automation/permission_names_test.exs` | a name glued from pieces, which no search finds |
| A notice reaches the right people | `mishka_automation/test/mishka_automation/decisions/card_notices_test.exs` | a notice that misses one of the people it is for (by name, role or permission), or reaches someone else or someone of another site |
| A `# TODO` has its line | `mishka_automation/test/mishka_automation/todo_lines_test.exs` | a gap nobody tracks |
| Every plugin point is probed | `mishka_automation/test/mishka_automation/plugin_points_test.exs` | an event nothing fires, or whose answer nobody reads |
