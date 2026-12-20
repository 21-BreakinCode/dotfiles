# Shell Environment Notes

- `cd` is aliased to zoxide (`z`). In Bash tool calls, use absolute paths instead of `cd` to avoid zoxide errors.
- `tree` is available for viewing folder structures.
- Start a local server (`python3 -m http.server`, `astro preview`, `pnpm dev`) only with the Bash tool's `run_in_background`. Never start one with `&`, `( ... &)`, or `nohup` inside a command, because that server gets launchd as its parent and runs on after the session ends. Bind it to `127.0.0.1`. Stop it before the final reply. If the user wants it to keep running, give its PID and the `kill` command in the reply.
