---
name: hc
description: "If $HC_TERMINAL_ID is set, use herdr-core (`hc`) and the Herdr desktop app. Use it to delegate work to another agent in a visible terminal. Use it to run slow commands (builds, tests, CI, deploys, servers) without blocking yourself. Use it to wait for or message other agents, to work on another machine, or to change the Herdr app window. Never use the old `herdr` command."
---

# hc

If `$HC_TERMINAL_ID` is empty, stop. Tell the user that this session does not run in a herdr-core terminal.

The manuals ship inside the installed binaries, so they always match the installed version. Do not rely on memory of an older manual.

1. Before you use `hc`, run `hc --skill` and follow it.
2. Before you change what the person sees in the window (spaces, tabs, panes, layouts), run `herdr-app --skill` and follow it.

## Sub-agents

To delegate work that the user can watch, start the helper with `hc run`, not with the Agent tool. Use the Agent tool only for short hidden lookups, such as a code search.

## Other machines

To work on a machine from `hc machine ls`, start the helper from this machine: `hc run --on <machine> --bg --outlive-parent`. A helper started there by hand cannot message this machine. Tell the helper to send its report to the parent that `hc get $HC_TERMINAL_ID` shows, because a task given on the command line has no reply address. If a machine is unavailable right after a network change, run the command again before you remove the machine.

Do not use the `herdr` command. It controls the older terminal multiplexer, and its server does not run with the Herdr desktop app.
