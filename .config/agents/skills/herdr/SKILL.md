---
name: herdr
description: "Control the Herdr TUI through the herdr CLI when the user asks for it or the repository's Herdr workflow applies. Requires HERDR_ENV=1 for session control. For the desktop app, herdr-app, or hc terminals, use herdr-app instead."
---

# Herdr TUI

Use `herdr` for the original terminal multiplexer. The desktop app uses `herdr-app` and `hc`, with different IDs and commands; do not mix them. An explicit product choice takes precedence over inherited environment variables. If the request only says Herdr and the environment does not identify the intended product, inspect available binaries and clarify before controlling a session.

## Establish the interface

Before session inspection or control, check `test "${HERDR_ENV:-}" = 1`. If false, report that this shell is outside a TUI-managed pane and do not control another client's focused session. Reading help, configuration, or skill files does not require a managed pane.

Read `herdr --skill` for the installed version's agent, terminal, remote-machine, and lifecycle semantics. Use `herdr --help` and the relevant command group (`herdr pane`, `herdr agent`, `herdr workspace`, `herdr tab`) to check syntax. Bare `herdr` launches or attaches the TUI; a nested command such as `workspace create` can mutate state with no arguments.

The local workflow below takes precedence over the bundled skill's default sibling-pane workflow. Do not use a bundled example as authorization to start agents, approve dialogs, or change the user's server.

## Choose when and where to work

Run short commands and brief setup directly. Use a separate terminal for work that runs alongside the task or needs independent monitoring. Start another agent only when the user explicitly requests delegation.

For repository work, select the destination before creating any layout:

1. Resolve the task's canonical repository or worktree root on the target machine with `jj root` or `git rev-parse --show-toplevel`.
2. Locate the development pane in `herdr workspace list` and `herdr pane list`. Verify live membership before relying on `HERDR_PANE_ID`, `HERDR_TAB_ID`, `HERDR_WORKSPACE_ID`, or `herdr pane current --current`. If the development pane's `foreground_cwd` resolves to the task root, reuse its workspace even if its launch `cwd` or workspace label differs.
3. Otherwise inspect the existing workspaces and their panes on that machine. Reuse a workspace for the same checkout. If several remain plausible, ask which one. A label, UI focus, or failed lookup cannot establish a match or absence.
4. Only after confirming no match, run `herdr workspace create --cwd <repository-root> --label <repository-name> --no-focus`. Verify `.result.workspace`, `.result.tab`, and `.result.root_pane` and use that initial tab and pane. For a dev server, name the initial tab with `herdr tab rename <tab-id> dev-server`. On failure, inspect the live state before retrying. Never fall back to an unrelated workspace.

If the task explicitly names another destination, honor it. For non-repository work, use the requested directory and verified workspace rather than inventing a repository.

In an existing workspace, prefer a separate tab for concurrent work. Start a development server in a named tab by default. Split the development pane when the user wants the logs alongside the work.

```sh
herdr tab create --workspace <verified-workspace-id> --cwd <task-directory> --label dev-server --no-focus
```

Use a task-specific label for other work. Verify the workspace and directory of `.result.tab` and `.result.root_pane` before running anything. Routine task-local tabs, splits, and a missing repository workspace are authorized.

When a split suits the requested layout, inspect `herdr pane layout --pane <verified-pane-id>` and split that explicit pane:

```sh
herdr pane split --pane <verified-pane-id> --direction right --cwd <task-directory> --no-focus
```

Use `down` for a narrow/tall pane or when requested. Read `.result.pane` and verify membership. Use `--current` only after the caller passes the same checks. Keep focus unchanged unless the user asks to switch.

## Run, wait, and collect

Use pane commands for shells and ordinary processes; use agent commands for a recognized agent. Check that a destination shell is at an interactive prompt before sending a command or starting an agent.

```sh
herdr pane run <pane-id> "just test"
herdr pane read <pane-id> --source recent-unwrapped --lines 120
herdr pane wait-output <pane-id> --match "test result" --timeout 60000
```

Read existing output before waiting. `pane run` acknowledges queued input, not successful execution. `wait-output` can match old output; verify the current run's result and exit status. Bound waits so the parent remains responsive. Read again after a wait and collect every result before cleanup.

For explicitly requested delegation, create and verify layout first, then use `agent start <unique-name> --kind <requested-kind> --pane <pane-id>`. Native agent arguments follow `--`. Give each agent a specific scope and prohibit further delegation unless requested. `agent start` needs an existing shell pane and creates no layout.

Use `agent prompt`, `agent get`, `agent read`, and `agent wait` as described by the installed skill. A settled lifecycle state alone does not prove the assigned task passed. On a blocked dialog, stalled prompt, or timeout, read the actual screen before deciding; do not blindly resend or treat an unrecognized state as completion. Honor existing authorization, and ask only for a genuinely unresolved permission or decision.

## Remote targets and cleanup

IDs and live agent names belong to one server. For a saved remote machine, use `herdr --machine <label-or-id>` consistently for discovery and subsequent operations; local inherited IDs and `--current` do not identify remote panes. Read the installed skill's machine guidance before remote work. Resolve paths on that machine and inspect its state after an uncertain mutation before retrying.

Record the resources created for this task. Collect output, then close only those resources, preserving anything the user requested to keep. Recheck membership and occupants before closing; a tab may now contain unrelated work. CLI closes can bypass the TUI's confirmation and end its processes. Never add `--group` or `--trust-repository` as a routine retry.

Check `herdr status` when client/server compatibility matters. Do not restart, stop, update, or kill the user's server without explicit authorization. Tests that need a server use an isolated named session. A missing method is a version mismatch to report, not permission to replace the running server.
