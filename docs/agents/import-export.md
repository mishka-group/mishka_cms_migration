# Import: from another system into the CMS

Read this before you change what an import reads, plans or writes. The extension brings content in; it takes none out.

## The parts

| Part | Where | What it does |
|---|---|---|
| source | `source.ex`, `sources/` | connects, lists each kind in the order it must be imported, normalizes a row into an item |
| target | `target.ex`, `targets/` | writes one kind through a CMS action |
| run | `resources/migration_run.ex` | the source host, the sealed secret, the admin's choices, its status, the report |
| item | `resources/migration_item.ex` | per site, host, kind and source id: plan, outcome, the record it became, the admin's choice |
| walk, decision, write | `workers/__helpers/` | the two jobs, what each item gets, and the write |

The moduledocs of `Source`, `Target`, `MigrationRun`, `Decision` and `Pipeline` are the contract: read the one you change.

## What must stay true

1. **A target writes through the CMS's own actions**, as the admin who pressed Import, never as the system.
2. **A dry run writes nothing in the CMS** and asks no plugin.
3. **Running again updates**: what the source did not change is left, and what an admin changed or decided stays.
4. **The CMS record and its item are written in one transaction**, so a retry never writes a second one.
5. An item that cannot be placed safely waits for an admin's decision.
6. A source connects, and a file is downloaded, only where `Source.reach/2` says ([outside-calls.md](outside-calls.md)).
7. A problem is a sentence about the item, never an error of Ash.
8. Nothing of a row and no secret goes into a log, an event or telemetry.

## A new source or kind

A source or a target is a plugin ([writing-a-plugin.md](writing-a-plugin.md)). Record what the real system answers
(`dev/wordpress/README.md` for WordPress) and test against that, not against hand-written answers.
