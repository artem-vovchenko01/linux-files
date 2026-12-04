# Privileged commands

## Session authorization

When authorized work needs root, explain the purpose briefly and request
authentication once to start a persistent elevated shell. Use `sudo` in an
interactive terminal where I can enter my password, or `pkexec` for a
graphical authentication prompt. Never ask me to send a password in chat or
store it in a file.

After I authenticate, privileged execution is authorized for the current
agent session unless I restrict or revoke it. Reuse it for work within the
requested scope without asking for permission before every command. This
does not authorize unrelated work. Separate per-action approval rules,
including security perimeter changes and destructive actions, still apply.

## Reusing elevation

Use one elevated shell in a tool-managed PTY. A one-shot root command is
not the setup step: it exits and loses the reusable process. Launching
`pkexec id` repeatedly can prompt repeatedly and does not meet this policy.

For Codex exec tools, use this sequence:

1. Call `exec_command` with `cmd` set to
   `pkexec /usr/bin/bash --noprofile --norc`, `tty: true`, and
   `yield_time_ms: 1000`. Save the returned `session_id` as the root shell
   handle. Authenticate in the OS prompt.
2. Call `write_stdin` with that same `session_id` and `chars: "id -u\n"`.
   Verify the output is `0` and the shell remains running.
3. For each later root command, call `write_stdin` with the saved handle
   and the command followed by a newline. Do not use another `exec_command`
   with `sudo` or `pkexec`. Do not put `sudo` inside the root shell.
4. Verify reuse with another separate `write_stdin` call, for example
   `chars: "id -un\n"`. It must report `root` without a new OS prompt.

Any agent can use `agent-root` (on PATH,
`~/linux-files/scripts/ai/agent-root`). Agents whose shell tool starts a new
process per call (Claude Code, Grok CLI, agy, OpenCode, Cursor) must use it.
Codex may use it or the PTY sequence above. It needs an unsandboxed shell:
inside Codex's sandbox it cannot find its agent process, and pkexec cannot
run there, so request escalated permissions for the call.

1. Run `agent-root start` once, when the first root command comes up.
   Authenticate in the polkit dialog. It prints `ready`.
2. Run every root command as `agent-root run 'CMD'`. It runs in the
   caller's directory and returns the command's output and exit code.
3. Before a new `start`, run `agent-root status`. A running worker means no
   new prompt is needed.

The worker belongs to the agent process: the first non-shell ancestor of
the calling shell (`claude`, `codex`, `grok`, `agy`, ...). `agent-root
status` names it. Each agent session gets its own worker and its own one
approval. The worker exits on its own when the agent process exits, even on
`kill -9`. Do not `agent-root stop` after
a task. Never run a bare `pkexec CMD` or `sudo CMD` for one command instead:
that asks for the password again on the next command. The worker reads
requests from `$XDG_RUNTIME_DIR/agent-root/<agent pid>/` (mode 700), so any
process of the same user can use it while it runs, like a sudo timestamp.

Other agents must use their equivalent persistent terminal and input tools.
Use absolute paths or an explicit working directory: the elevated shell
may have a different environment and directory from the normal shell. Run
ordinary commands without elevation. Never send concurrent commands to the
same shell; wait for the current command to finish first.

Keep the root shell alive across replies, tests, and task boundaries for
the entire current agent session. Finishing one task or sending a final
reply does not end that session. Do not send `exit` after a demonstration.
Exit only when I revoke access, ask to close it, or the agent session is
ending. Do not create a detached shell that survives the agent session.

Track the handle in the current conversation and preserve it in a context
compaction summary. Do not share it with another agent or resume it from a
different conversation. Before opening a new shell, try the existing
handle. A normal-shell `sudo -n` check does not test the retained root
shell and is not a reason to request authentication again.

Permission and authentication caching are separate. A successful `pkexec`
command does not promise passwordless `sudo` in another process. If the
elevated process actually ends or the terminal handle is lost, explain the
failure before requesting replacement authentication. Do not claim that
editing this policy itself changes sudo or polkit authentication caching.
Do not treat an expired authentication cache as withdrawal of permission
for the task.

Do not modify sudoers, install permissive polkit rules, enable permanent
passwordless access, or create a persistent root service to implement this
policy. If the tools cannot retain an elevated process, use the available
authentication mechanism and state that limitation.

Reference: [polkit pkexec manual](https://www.freedesktop.org/software/polkit/docs/latest/pkexec.1.html).
