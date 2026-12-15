# Privileged commands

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
