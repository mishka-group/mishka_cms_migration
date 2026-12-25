# Numbers: a run's counts and report

Read this before a page shows a count of a run or of its items.

This extension has no overview card, daily total or sum of money. Its numbers:

| Number | Counted by |
|---|---|
| `created_count`, `updated_count`, `skipped_count`, `failed_count`, `undecided_count` | aggregates of `MigrationRun` over its items: those this run's import was the last to touch |
| a run's `report` and `progress` | the job: `MishkaCmsMigration.Report`, per kind and outcome |

## What must stay true

- A dry run records only each item's plan, which the counts do not count.
- **A sum is read as the person who asks**, with the policies and the site. Never `authorize?: false` for a number.
- **One grouped read**, however many rows: a test can count the queries (`queries_while/1` of the `DataCase`).
- A number is shown through `MishkaCmsCore.Localized.number/1`, and a sentence that counts takes it with plural forms.
