# Known gaps

A gap (something that cannot be done yet, or a proposed decision the code does not follow) has a line here. Delete the
line and every mention of the gap in the commit that fixes it.

- [ ] The shared checks of my-ai-project-setup (its Credo checks, Credence, the policy check, the usage-rules links, recon and
  erlfmt as dependencies) are not here yet; then docs/guardrails.md gets their rows.
- [ ] The decision rules of the Items page (`item/decisions.ex`) are a hand-written form with its own inputs, not
  mishka_gervaz's (hard rule 6).
- [ ] No guarded_struct shape for a run's `report`, `progress` and `extra`, an item's `decisions` and a log's `counts`
  (hard rule 13).
- [ ] The `use` of `Source`, `Target` and the `BySlug` and `Editions` helpers is a hand-written `defmacro`, not a Spark DSL
  (hard rule 16).
- [ ] The confirm of cancelling a run does not say "This cannot be taken back." (hard rule 28).
- [ ] The Migration page, whose form takes a source's secret, is not `use MishkaCmsCore.ExtensionLiveView, log: false`.
- [ ] `bcrypt_elixir` stays on `~> 3.3` while `ash_authentication` asks for `~> 3.0` (the `# TODO` of `mix.exs`, hard rule 9).
- [ ] `MishkaCmsMigrationWeb.Live.Admin.Dashboard.LeaveGuard` answers a held link itself: take the core's
  `MishkaCmsCoreWeb.Live.Admin.Leave` once a `mishka_cms_core` with it is on Hex.
