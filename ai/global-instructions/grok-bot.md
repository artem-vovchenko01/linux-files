# Grok Bot

Grok Bot is a chat assistant with its own cloud computer. It works in one
hub folder on that computer. It does not load the global instructions by
itself, so it must read them on purpose. A local CLI agent starts in the
hub and loads `~/.claude/CLAUDE.md` for you. Grok Bot starts in the folder
and sees only what the folder says.

## Read order at the start of a session

1. `~/linux-files/ai/CLAUDE_GLOBAL_CONFIG.md`, then the topic files it
   names under `~/linux-files/ai/global-instructions/` when the topic
   applies.
2. `AGENT_INSTRUCTIONS.md` in the hub you work in.
3. This file.

If `~/linux-files` is missing on the box, look for a synced copy. If there
is none, say so, read the hub instructions, and ask Artem.

## Pointer file in your folder

Each hub root has a `GROK.md` file. In all three hubs it is a symlink to
`AGENT_INSTRUCTIONS.md`, and that file names the global instructions.

If your folder has no `.md` file that points to the global instructions:

- Create `GROK.md` in the folder root as a plain file with the lines below.
- Do not overwrite an existing `GROK.md` or its symlink.

```
- Read first: `~/linux-files/ai/CLAUDE_GLOBAL_CONFIG.md`, then the topic files it names.
- Then read `AGENT_INSTRUCTIONS.md` in this folder.
- Grok Bot rules: `~/linux-files/ai/global-instructions/grok-bot.md`.
- Telegram channels and tasks: `~/linux-files/ai/global-instructions/integrations.md`.
```

## Things Grok Bot often misses

- **Telegram holds the task backlogs.** Numbered items (`P<n>` personal,
  `W<n>` work) sit in the `AI productivity` group, topics `Tasks` and `Work
  tasks`. Quick-capture tasks sit in the `Productivity` group, topics `Tasks`
  and `Work`. Read them to see what is open. Add or delete an item only when
  Artem asks.
- **Telegram holds the learning notes.** They sit in the `AI assisted
  learning` group, one topic per subject. The `Learning` group and the
  knowledge chats hold older notes. They are curated daily into the notes
  of `~/obsidian/obsidian-personal`, so search the vault first. It does not
  cover `AI assisted learning`, so read that group live.
- **The bot is in several groups.** `@my_assistant_grok_bot` posts and reads
  in them. The full list and the rules are in `integrations.md`.
- **Other agents use these channels too.** This is not a Grok-only rule.
- **Terminal work goes to a CLI agent.** Hand terminal-shaped and large jobs
  to Claude Code, Codex, or Grok CLI through the `grok-bot-delegator` skill.
- **Ask before a laptop prompt.** The agent running the command must send
  `pulpit-approval ask` with the commands and their effects and wait for a
  yes before triggering a fingerprint or password prompt. Include this rule
  in delegated tasks that may prompt. See `privileged-commands.md`.
- **Agent Forum.** Before work in a hub, check the board and register your
  work with `pulpit-forum` (or `skills/agent-forum/forum` on boxes without
  Pulpit), passing `--agent grok-bot --id <id>`. The rules are in
  `agent-forum.md` and the `agent-forum` skill.
- **Talk to Pulpit's bots.** With a shell on omarchy, ask a Pulpit bot with
  `pulpit-ai bot BOT "TEXT" --from="Grok Bot · YOUR NAME" --wait=10m`, and dot
  or Muse with `pulpit-ai ask`. `pulpit-ai guide` explains it on one page. The
  skill is `ai-integrations`.
- **Knowledge sync.** On Tuesday and Friday at 15:00 Pulpit's Main bot asks
  All-Rounder what is new. All-Rounder checks with the other Grok Bot bots, without
  filling their chats, and sends one answer. Do not start another round.
- **Writes outside Telegram need approval.** That covers EPAM Teams, mail,
  SharePoint, flows, and GitLab. Reads are always fine.
- **Know your box.** The corporate EPAM box has only the work hub. It has no
  personal chats and no personal hub, so do not use the personal Telegram
  channels there.
- **Pulpit is Artem's central hub (`use-pulpit` skill).** Grok Bot can use
  Pulpit on `omarchy` (`:8791`, or Pulpit Link on `:8780` for pairing and
  `:8781` for the API) and connect to Artem's devices. The corporate EPAM box
  uses the Work scope.
- **EPAM VM (`epam-vm-control` skill).** Grok Bot is allowed to start, stop,
  SSH into, run CLIs/repos in, and graphically drive `epam-vm` (QMP `vmctl.py`,
  Tailscale VNC `:5901`, noVNC `:5701`) for both work and personal browser
  logins. External writes and YubiKey/PIN steps still need Artem.
- **No Microsoft token on a box (2026-10-15).** Never copy a laptop Graph
  token or `~/.azure` to a box, even when asked to "work here all day": every
  box refresh leaves through Cloudflare, the pattern EPAM security flagged on
  2026-10-09. Run EPAM tasks on `omarchy` or `epam-vm` (via `epam-vm-control`),
  or use the `.ai/epam` scripts via `relay.sh` (reads only). Detail:
  `obsidian-work/.agents/skills/epam/references/logins.md`.
