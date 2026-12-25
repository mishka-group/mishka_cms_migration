---
name: verify
description: See a change to Mishka CMS Migration working as a visitor, a site admin or a master would, in a running CMS. Use it after a change to a page, a component, an action, a permission or a plugin and before saying it works, or when someone asks to run, try, check or show it.
---

# See it work

A green suite says the code does what its tests ask. This says a person can use it. Test data only.

## 1. A CMS with Mishka CMS Migration in it

Mishka CMS Migration has no app of its own: it runs inside [Mishka CMS](https://github.com/mishka-group/mishka_cms). When a
CMS that loads this checkout is running already, and is yours to use, go to step 2. Otherwise:

1. Link this repo, and each Mishka repo you change, into `mishka_cms/__extensions/`.
2. Wire it in the host as `docs/agents/extension-wiring.md` says, when it does not have it yet. Those lines are never
   committed. A local WordPress needs `allow_private_addresses` in the host's dev config.
3. In `mishka_cms`, with a database name and a port nobody else uses:

```bash
export DB_NAME=<a name of your own> PORT=<a free port>
mix deps.get && mix assets.setup
mix dev_reset                        # drops and remakes $DB_NAME, never on a database somebody uses
mix copy_js_assets
mix run priv/repo/dev_seeds.exs
mix phx.server
```

4. Install the extension on a site from the CMS's installer and grant `admin:dashboard:migration` to its admin.
5. Start the WordPress of `dev/wordpress/README.md`.

## 2. Sign in

| Who | Where |
|---|---|
| owner of a site | `http://localhost:<port>/auth` |
| somebody with no permission | the site's `/auth` |
| a master | `http://localhost:<port>/auth?master_user=true` |

Their accounts and password are those of the dev seed, `mishka_cms_core/lib/mishka_cms_core/dev/generator.ex`. Write the
password nowhere.

## 3. Use what you changed

- **New import** (`/admin/dashboard/migration`): the REST source with `http://localhost:8089`, `admin` and the application
  password of `.env.local`; then again with the export file.
- **Dry run**, then the run's **Items** page: the list and the tree, leave one out, map a category, answer a conflict.
- **Import**, then run it again: nothing is duplicated, and what you changed in the CMS stays.
- **Cancel** a run: its confirm asks first, and the run cannot start again.
- Do it wrong: an empty form, a bad value, the same link twice, a link changed by hand.
- Do it as a master on All sites and as a site admin, on a phone's width, on a second site.

## 4. One thing that must be refused

| Try | The answer |
|---|---|
| open `/admin/dashboard/migration` as somebody with no permission | the page does not open |
| as a site admin, open another site's run by its id in the address | sent back to the Migration page with a message |
| start a second dry run or import on a site while one runs | refused with a sentence |

## 5. Show it

What you did and saw (a picture with its address), what was refused and with what sentence, the errors of the browser
console and server log or that there were none, and what you did not try. A wrong page is a finding even if your change
did not cause it: name it, fix it only when it is part of the task.
