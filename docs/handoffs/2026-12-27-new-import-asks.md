<!--
SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_migration/graphs/contributors>

SPDX-License-Identifier: Apache-2.0
-->

# The Migration page asks before the New import form's answers are lost

- **Done:** the New import form tells the page when it holds changes (`notify_dirty`), and `LeaveGuard` asks "Discard your
  changes?" before the page is left. Another source's New import asks the same, and starts the form over
  after Discard; before, answers typed for one source stayed in the form of the next.
- **Decided:** closing the window asks nothing. The form keeps its answers and its step until a run starts or Start over is
  pressed, so a question there would warn of a loss that does not happen.
- **Decided:** a link that only changes the page's own address, such as another page of the runs, goes at once: the form stays.
- **Known limit:** the browser's half is `PbLeaveGuard` of the admin's own bundle; `LeaveGuard` answers it until a
  `mishka_cms_core` with `Leave` is on Hex (`TODO.md`).
- **Checks:** the steps' tests of `home_page_test.exs`. Not opened in a browser.
- **Files for agents:** `CHANGELOG.md`, `TODO.md`, `docs/agents/admin-pages.md` updated. No guess, no ADR.
- **Next:** nothing of this piece.
- **Questions for the owner:** none.
