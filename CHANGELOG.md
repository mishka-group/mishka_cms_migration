# Changelog for MishkaCmsMigration 0.0.8

- A press beside the New import window or the "Map to" window closes it, as its close button does. The New import window keeps its answers; it stayed open before
- The Migration page asks "Discard your changes?" before the New import form's answers or chosen file are lost: a link of the menu, the browser's Back and Forward and another source's New import ask, and a closed tab asks in the browser's words. Another source's New import now really starts the form over, where typed answers used to stay in it under the new source. Closing the window still asks nothing, as the form keeps its answers until a run starts or Start over is pressed
- The size (5 MB), the nesting and the attributes of a post's or a page's HTML are limited by the parser's own limits. A post, a page or a comment over a limit is not imported: it waits for your decision, to leave it out or to repair it at the source and read it again, and the others go on. A widget or a reusable block over a limit is left out, and the run names it (`MishkaCmsMigration.Html`)

# Changelog for MishkaCmsMigration 0.0.7

- A run's `source_host` is kept in ACE form (`MishkaCmsMigration.Resources.Changes.SourceHost`, through `MishkaCmsCore.Runtime.Idna`): `bücher.de`, ` BÜCHER.DE ` and `xn--bcher-kva.de` are one host, `bücher.de:8443` keeps its port as `xn--bcher-kva.de:8443`, and a name that is not valid (`xn--zz.com`, `ab--cd.com`) is refused with a sentence on `source_host` instead of being stored. Needs mishka_cms_core 0.0.10
- An address in Unicode is the same host as its ACE spelling wherever the migration compares or reaches one: `MishkaCmsMigration.Source.url_host/1` answers the ACE host (and `nil` for a name that is not valid) for the media, links, menus and SEO tags it tells apart from the run's `source_host`, WordPress's own links to its posts match its home however the host is spelled (`Source.ace_host/1`), `Source.reach/2` reaches `https://bücher.de/x` at `xn--bcher-kva.de` also on a node that allows private addresses (`SafeFetch` already did for the others), and an export file handed by `file_address` may be at an address in Unicode
- The host a run reads from is shown to an admin in Unicode where that is safe (`MishkaCmsCore.Runtime.Idna.display/1`), in the runs table, the run's facts and stop messages and the Items page, so `xn--bcher-kva.de` reads `bücher.de` while a look-alike such as the Cyrillic `аррӏе.com` stays `xn--80ak6aa92e.com`
- `MishkaCmsMigration.Provision.manifest/0` lists the permission names the migration ships (`admin:dashboard:migration` and `admin:api:migration`) beside its app and section, with no bundle, pages or snippet, as the other extensions' provisions do, so the host reads them and `PermissionNamesTest` finds the names its install creates
- Every dependency is on its newest Hex release (ash 3.43.0 and ash_json_api 1.9.0, with their safety fixes; sobelow 0.20 and earmark_parser 1.4.49 in `mix.lock`; every requirement in `mix.exs` names the newest minor); bcrypt_elixir stays on 3.3 with no override, as ash_authentication 4.15 asks for `~> 3.0` and Hex publishes no package that overrides a dependency

# Changelog for MishkaCmsMigration 0.0.6

- A page's or a post's SEO tag the core's head refuses (`MishkaCmsCore.Runtime.Seo.refused_tag/1`), such as a `javascript:` canonical or share image kept at the source, is left out and the item is still written; the report names it (`"head_tags_left_out: <markup>"`, `MishkaCmsMigration.Targets.Helpers.SeoTags.note/2`)
- Every address the migration reaches is checked with mishka_cms_core's `MishkaCmsCore.Runtime.SafeFetch` before it is reached (`MishkaCmsMigration.Source.reach/2`): the export file handed by `file_address` (`SafeFetch.download/2`, 100 MB, served as XML, `application/octet-stream` or `text/plain`, and refused when the source's parser finds no WordPress export in it), the WordPress site a run connects to and the files an import downloads. Only `https` with no user name or password, to a host that resolves only to public addresses, is reached, at the address that was checked (no DNS rebinding); up to three redirects are followed, each checked again and pinned to its own checked address, so `http` to `https` and `www` redirects work while one into a private network, or a fourth, is refused without being asked; loopback, private, carrier-grade NAT, link-local and cloud metadata addresses, and their IPv6 kin, are refused in SafeFetch's words, and a file of the import at such an address is left out as `"unsafe_address"`. `config :mishka_cms_migration, allow_private_addresses: true` lets a person reach `http://localhost` and private addresses on a development node; it is `false` unless set, set only in `config/dev.exs` and `config/test.exs`, never in production, and never holds for an agent (a call whose context carries `shared.hub`). A host app that develops against a local WordPress sets it in its own `config/dev.exs`
- Every action of the migration is declared for agents on the core's `agent:actions` event (`MishkaCmsMigration.Plugins.AgentActions`): 23 tools named `migration:<resource>:<action>`, each a tenant action and its `master_` twin, reach 32 of the 45 actions, and the other 13, a run's job steps and the rows they write, are skipped with a written reason. Creating a run, starting an import and leaving an item out ask a person first; cancelling a run and every answer to a conflict that waits as "needs your decision" are a person's alone, so an agent reads what waits and the admin decides. A run's log read says what it lists. Needs mishka_cms_core with `MishkaCmsCore.Agent.Actions`
- What a new run can be given, the installed sources with their connection keys or export file, what to bring, the choices with their defaults and the site's languages, is the runs' `:import_choices` action and its master twin `:master_import_choices` (`MishkaCmsMigration.Resources.Actions.ImportChoices`), which the Migration page's source cards read and an agent calls before it creates a run
- A run of a source that reads an export file takes it by its address (`file_address`) or as its base64-encoded bytes (`file_content`) as well as from the New import window's upload, one way only, held to the upload's `.xml` and 100 MB and read by the source as an upload is; an address is downloaded following up to three redirects and stops at the limit
- Needs mishka_cms_core 0.0.9, mishka_gervaz 0.0.15, mishka_installer 0.1.19, guarded_struct 0.1.12, mishka_slug 0.0.5 and, when it imports into the blog, mishka_blog 0.0.6; every dependency is at its latest release, including ash 3.42.0, ash_sql 0.9.2, ash_authentication 5.0.0-rc.22, phoenix_live_view 1.2.16, oban 2.24.3 and assent 0.4.0, and `mix hex.audit` finds no advisory (the locked versions before had security advisories). phoenix_live_view 1.2.17 stays behind because it breaks the authoring tokenizer of mishka_cms_core ([mishka_cms_core#223](https://github.com/mishka-group/mishka_cms_core/issues/223)), igniter 0.8.6 because mishka_cms_core's igniter_css requires `~> 0.8.3`, and bcrypt_elixir 3.3.2 because ash_authentication requires `~> 3.0`
- A WordPress import writes its site title over a `site.title` that is the site's name as typed, the title mishka_cms_core 0.0.8 gives every new site; a title that differs from the site's name is still the owner's own and waits for a decision
- A site setting switch the New import window leaves out is saved and reviewed as off

# Changelog for MishkaCmsMigration 0.0.5

- Needs mishka_cms_core 0.0.7, mishka_gervaz 0.0.13, mishka_installer 0.1.18 (an extension archive is checked before it is unpacked) and, when it imports posts, mishka_blog 0.0.4
- Every dependency is at its latest release, including ash 3.38.1, ash_authentication 5.0.0-rc.18, ash_authentication_phoenix 3.0.0-rc.12, igniter 0.8.6, lazy_html 0.1.16 and localize 1.10.0, and `sweet_xml` leaves the lock because nothing pulls it in any more. assent 0.3.2 and bcrypt_elixir 3.3.2 stay behind because ash_authentication requires them

# Changelog for MishkaCmsMigration 0.0.4

### Features:
- A run's new "WordPress breaks comments into pages" choice, with "Comments a page" (50, WordPress's default): on, each post's `/comment-page-N/` address is redirected to the post with a 301, one for each page its approved top-level comments fill ([mishka_blog#56](https://github.com/mishka-group/mishka_blog/issues/56))
- The WordPress tagline is imported into the site's `site.tagline`, and the site icon fills `site.app_icon` as well as `site.favicon` ([mishka_cms_core#115](https://github.com/mishka-group/mishka_cms_core/issues/115))

- Needs mishka_cms_core 0.0.5-alpha.13 (a page's event, info and state handlers keep their code signature with `CODE_SIGNING_KEY` set), mishka_gervaz 0.0.8 and guarded_struct 0.1.7. Every dependency is at its latest release, including ash 3.37.4 and spark 2.7.10
- Dependencies updated to hammer 7.6.0, postgrex 0.23.0 and, for development, ex_doc 0.40.5. assent 0.4.0 and color 1.0.0 stay behind: ash_authentication requires `~> 0.3.2` and image requires `~> 0.13`

# Changelog for MishkaCmsMigration 0.0.3

### Features:
- A run keeps the WordPress addresses: posts, terms and pages are served at their WordPress
  addresses (Persian paths included, the post permalink shape, term bases and front page kept on
  the run) and only what moved is redirected [#58](https://github.com/mishka-group/mishka_cms_migration/pull/58)
- Every address a WordPress visitor knows (feeds, sitemaps, list pages, day archives, paged posts,
  old slugs, author archives) is a redirect item, written only to an address the site serves, and
  a dry run plans what the import does [#58](https://github.com/mishka-group/mishka_cms_migration/pull/58)
- A run's new Blog pages choice: "use" (the default) moves the site's Blog pages and creates the
  missing ones where the run serves posts, and "create" creates the missing ones at Blog's default
  `/blog` paths and moves none. The dry run plans them without writing, and the run details show
  the plan [#59](https://github.com/mishka-group/mishka_cms_migration/pull/59)

### Bug fixes:
- A redirect is written only to an address the site serves, nested categories are served at their
  full chain, and an author with no blogger is sent to the posts list [#58](https://github.com/mishka-group/mishka_cms_migration/pull/58)
- A dry run plans an item under a parent that waits, a file known to be another's, a kept address,
  a draft page's redirect, and a term in a prefixed language whose WordPress address has no
  prefix, as the import leaves them [#58](https://github.com/mishka-group/mishka_cms_migration/pull/58)
- An export pages its posts page's list and each author's archive, and keeps a file's attachment
  page under each earlier slug [#58](https://github.com/mishka-group/mishka_cms_migration/pull/58)
- The run details count what needs a decision as the Decisions panel does, and the source facts
  stay inside a narrow card [#58](https://github.com/mishka-group/mishka_cms_migration/pull/58)
- The Items page keeps the run's status from its status moves, so a branch's buttons stay enabled
  after an import finishes [#59](https://github.com/mishka-group/mishka_cms_migration/pull/59)
- A redirect an earlier run wrote follows where the site serves its record now: a rule that sends
  elsewhere is written again to that address, and one whose old address is the record's own again
  (a `/blog` run, then one that keeps the WordPress addresses) is archived, so it no longer sends a
  live post to a 404 (`Target.outdated/2`). A rule an admin changed that no longer sends to its post,
  or hides the post's address, waits for their decision (`"redirect_edited"`): let the import fix
  it, or keep it as edited

### Refactors:
- The source's facts are read only in a job of the whole run [#58](https://github.com/mishka-group/mishka_cms_migration/pull/58)
- CI pins Tailwind 4.3.5 and caches its binary across test runs [#58](https://github.com/mishka-group/mishka_cms_migration/pull/58)

### Dependencies:
- `mishka_cms_core` 0.0.5-alpha.8 [#58](https://github.com/mishka-group/mishka_cms_migration/pull/58) and `mishka_blog` 0.0.3-alpha.5 [#59](https://github.com/mishka-group/mishka_cms_migration/pull/59)

# Changelog for MishkaCmsMigration 0.0.2

### Features:
- Slugs and names are made by `mishka_slug`, the way Mishka CMS stores them. A Persian or Arabic WordPress post, tag or category slug is imported unchanged on a site that publishes in that language, and Latin accents are removed (`café` is `cafe`) [#57](https://github.com/mishka-group/mishka_cms_migration/pull/57)
- A slug or page path segment the site's languages keep nothing of becomes a stable generated ASCII one (`tag-1a2b3c4d`, the same for the same text), so a later run and a post's link to it find it, and the report says so [#57](https://github.com/mishka-group/mishka_cms_migration/pull/57)
- Slug conflicts are found by the slug the Blog stores, so a tag or category the site already holds is matched and asked about exactly [#57](https://github.com/mishka-group/mishka_cms_migration/pull/57)
- Media files, folders and menu components are named as the core names them [#57](https://github.com/mishka-group/mishka_cms_migration/pull/57)

### Dependencies:
- `mishka_cms_core` 0.0.5-alpha.7, `mishka_blog` 0.0.3-alpha.3, `mishka_gervaz` 0.0.7 and the new `mishka_slug` 0.0.1 [#57](https://github.com/mishka-group/mishka_cms_migration/pull/57)

# Changelog for MishkaCmsMigration 0.0.1

- Initial version: [mishka.tools/cms](https://mishka.tools/cms)
