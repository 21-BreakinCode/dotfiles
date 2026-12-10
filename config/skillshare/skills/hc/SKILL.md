---
name: hc
description: "If $HC_TERMINAL_ID is set, use herdr-core (`hc`) and the Herdr desktop app. Use it to delegate work to another agent in a visible terminal. Use it to run slow commands (builds, tests, CI, deploys, servers) without blocking yourself. Use it to wait for or message other agents, to work on another machine, or to change the Herdr app window. Never use the old `herdr` command."
---

# hc

If `$HC_TERMINAL_ID` is empty, stop. Tell the user that this session does not run in a herdr-core terminal.

The manuals ship inside the installed binaries, so they always match the installed version. Do not rely on memory of an older manual.

1. Before you use `hc`, run `hc --skill` and follow it.
2. Before you change what the person sees in the window (spaces, tabs, panes, layouts), run `herdr-app --skill` and follow it.

Do not use the `herdr` command. It controls the older terminal multiplexer, and its server does not run with the Herdr desktop app.
