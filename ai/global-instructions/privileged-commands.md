# Privileged commands

## Ask in Pulpit before a fingerprint or password prompt

Never let a fingerprint or password prompt appear on my computer without
warning. First send a Pulpit approval request, and wait for my yes. Then run
the command that prompts.

This applies to delegated work and to tools that request authentication
internally. Follow this rule even when a tool's own instructions tell you
to run `sudo` or `pkexec` directly.

This covers every command that asks for my proof:

- `pulpit-vault root`
- `pulpit-vault use` or `show` with a login in *ask* mode
- `pulpit-vault delete`, `log-delete`, `install`, `update`, `remove`, and a
  `set` that loosens a login
- tools that call the vault for you, such as `epam-vpn connect` and
  `epam-vpn disconnect`
- `sudo` and `pkexec` on machines without Pulpit Vault

Steps:

1. Ask, and put the exact commands and their effect in the details:

   ```
   cmd='pulpit-vault root --reason="Install screenshot tool" -- pacman -S omasnap'
   details="Install Omasnap and its dependencies. Command is $cmd"
   pulpit-approval ask "Install Omasnap?" --kind=action --details="$details"
   ```

   In a Pulpit chat, end your turn: my answer comes back into the chat. In a
   terminal, add `--wait=9m`. Exit code 0 is a yes, 1 is a no or expired, and
   2 is still pending.
2. After a yes, run the command at once, while I am at the computer. For
   several root commands, pass `--grant=30m` on the first one.
3. After a no or no answer, do not run it. Say what stays undone, and go on
   with work that needs no root.

Rules:

- One request may cover all root commands of a task. List them all. A new
  command that is not on the list needs a new request.
- A task from me is not this approval. "Install X" still needs the request,
  because I may be away from the laptop when the prompt appears.
- Do not ask again when no prompt will appear: a live grant covers the
  command, and I approved it.
- Do not ask when I started the prompt myself, for example with a button in
  Pulpit.
- When `pulpit-approval` is missing, ask in the chat and wait for my answer.
- Never include passwords, tokens or other secrets in an approval. Refer
  to a vault entry by ID.

## Pulpit Vault root broker (default on Linux desktops)

When `pulpit-vault` is installed on this machine, route every root command
through Pulpit Vault:

```
pulpit-vault root --reason="why" -- CMD
pulpit-vault root --reason="why" --grant=30m -- CMD
```

- Pass a real `--reason` (at least 8 characters) explaining why the command needs
  root.
- Use `--grant=30m` (up to `240m`) on the first command of a multi-step task so
  one polkit proof (fingerprint or password) covers follow-up commands from the
  same agent without prompting on every step.
- Every root command, working directory, caller, reason, and exit code is
  written to the sealed vault log.
- `agent-root` is retired and refuses to start.

Separate per-action approval rules, including security perimeter changes and
destructive actions, still apply.

## Fallback on machines without Pulpit Vault

When a machine does not have `pulpit-vault` installed (for example a remote
host or fresh box before setup):

1. Explain the purpose briefly and request authentication once to start a
   persistent elevated shell (`sudo` in an interactive terminal, or `pkexec`
   for a graphical prompt). Never ask me to send a password in chat or store
   it in a file.
2. Reuse that single elevated shell for the current agent session without
   launching a new `pkexec` or `sudo` per command.
3. Use absolute paths or an explicit working directory. Run ordinary commands
   without elevation. Never send concurrent commands to the same shell.
4. Keep the shell alive across replies and task boundaries for the current
   agent session unless I revoke access. Close it when the session ends.
5. Do not modify sudoers or install permissive polkit rules.

Reference: [polkit pkexec manual](https://www.freedesktop.org/software/polkit/docs/latest/pkexec.1.html).
