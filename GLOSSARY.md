# Glossary

One word for one thing. The words of a tenant are the host's.

| Word | Meaning |
|---|---|
| Site | a tenant of the CMS; its rows carry `site_id` |
| Master user | a user with no `site_id`: reaches every site, limited by permissions |
| Source | the other system a site is moved from, as a plugin: WordPress over REST, or its export file |
| Target | the plugin that writes one kind of item through a CMS action |
| Run | one move of one source host into one site, with its choices and report |
| Dry run | a run's walk that says what an import would do and writes nothing in the CMS |
| Item | what is remembered of one thing of a source: its plan, its outcome and the record it became |
| Source host | the address the content comes from; with kind and source id it names an item |
| Conflict | what an import cannot place safely; the item waits for an admin's decision |
| Picked items | some of a run's items, dry run or imported alone from the Items page |
