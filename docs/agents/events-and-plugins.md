# Events and plugins: for an agent who fires one or adds a kind

How Mishka CMS Migration asks and tells plugins. Every extension point is a `mishka_installer` event. What a plugin's author
reads is `usage-rules.md`: the payload of every event is in `usage-rules/events.md`. How a plugin itself is written:
[writing-a-plugin.md](writing-a-plugin.md).

`MishkaCmsMigration.Events` names the three events and fires them:

| Event | Kind | When a plugin fails |
|---|---|---|
| `migration:content:convert` | a question for one piece of content | the item is skipped |
| `migration:item:before_import` | a question before an item is written | the item is skipped |
| `migration:import:finished` | a notice with the report | its answer is not used |

Two more are only registered on and read from the installer's registry: `migration:sources` and `migration:targets`.

## What is a plugin, and how an event is named

Hard rules 5 and 26 in full.

- **Plugin-based everywhere**: what another package may want to extend is a plugin on a Mishka Installer event: here a
  source, a target, a content converter, a check before an item is written. Mishka CMS Migration stays small: it adds no
  write path of its own.
- **Event names follow one rule** and are written once: `migration:<record>:before_<verb>` runs before something is done and
  its answer is read, and a past tense tells what happened. A question that cannot run, raises or answers something else
  keeps the item out: a failing plugin is never the same as no plugin. Every event a plugin can hear is named in
  `usage-rules/events.md` in the commit that fires it.

## A new event is done when

1. its name is written once, in `events.ex`, with a function that fires it;
2. a test asserts it, with a plugin that hears it or refuses it (`test/support/plugins/`);
3. its row in `usage-rules/events.md` has its payload; `agent_files_test.exs` fails until the name is there.

## Traps already met

- `Hook.call/3` of the installer answers the input unchanged when a plugin raises unless it is given `raised:`: a question
  passes `raised:` and `cannot_run:`.
- A plugin's exception holds its payload. Log what kind of failure and where, never its text.
