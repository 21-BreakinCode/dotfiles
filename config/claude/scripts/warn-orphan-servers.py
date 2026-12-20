#!/usr/bin/env python3
"""Stop hook: block once when a local preview server that serves Claude temp files has no parent process.

A server that Claude starts with `&` inside a Bash call, or one whose script died from a signal before
its cleanup ran, gets launchd (PID 1) as its parent and keeps running after the session ends.
Each server is reported once per session, so a server that the user wants to keep causes no repeat block.
"""
import json
import os
import subprocess
import sys
import tempfile

LAUNCHD_PID = 1
SERVER_COMMAND_MARKERS = ("-m http.server", "astro preview")
CLAUDE_TEMP_ROOTS = ("/private/tmp/claude-", "/tmp/claude-")
REPORTED_PIDS_DIR = os.path.join(tempfile.gettempdir(), "claude-warn-orphan-servers")


def process_cwd(pid):
    lsof_output = subprocess.run(
        ["lsof", "-a", "-p", str(pid), "-d", "cwd", "-Fn"], capture_output=True, text=True
    ).stdout
    return next((line[1:] for line in lsof_output.splitlines() if line.startswith("n")), "")


def orphan_servers():
    ps_output = subprocess.run(
        ["ps", "-Ao", "pid=,ppid=,command="], capture_output=True, text=True, check=True
    ).stdout
    servers = []
    for line in ps_output.splitlines():
        pid_text, ppid_text, command = line.strip().split(None, 2)
        if int(ppid_text) != LAUNCHD_PID or not any(marker in command for marker in SERVER_COMMAND_MARKERS):
            continue
        cwd = process_cwd(pid_text)
        serves_claude_temp = any(root in command or cwd.startswith(root) for root in CLAUDE_TEMP_ROOTS)
        if serves_claude_temp:
            servers.append({"pid": int(pid_text), "command": command, "cwd": cwd})
    return servers


def block_reason(servers):
    server_lines = "\n".join(f"  PID {s['pid']}: {s['command']} (cwd {s['cwd']})" for s in servers)
    return (
        "These local servers serve Claude temp files and have no parent process, "
        "so nothing stops them when the session ends:\n"
        f"{server_lines}\n"
        "If this session started one and no longer needs it, stop it with `kill <PID>`. "
        "If another session or the user still uses it, leave it and say so in one line. "
        "Start the next server as rules/shell-environment.md says."
    )


def main():
    hook_input = json.load(sys.stdin)
    if hook_input.get("stop_hook_active"):
        return
    reported_pids_file = os.path.join(REPORTED_PIDS_DIR, hook_input["session_id"])
    reported_pids = set()
    if os.path.exists(reported_pids_file):
        with open(reported_pids_file) as reported_file:
            reported_pids = {int(line) for line in reported_file if line.strip()}
    new_servers = [s for s in orphan_servers() if s["pid"] not in reported_pids]
    if not new_servers:
        return
    os.makedirs(REPORTED_PIDS_DIR, exist_ok=True)
    with open(reported_pids_file, "a") as reported_file:
        reported_file.writelines(f"{s['pid']}\n" for s in new_servers)
    print(json.dumps({"decision": "block", "reason": block_reason(new_servers)}))


if __name__ == "__main__":
    try:
        main()
    except Exception as error:  # fail open: a broken hook must never trap the session
        print(f"warn-orphan-servers hook error: {error}", file=sys.stderr)
