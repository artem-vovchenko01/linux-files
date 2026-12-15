# Integrations

## EPAM services

Teams, Outlook, calendar, SharePoint, Jira, Confluence, Azure DevOps, Power
Automate, GitLab, and EPAM Secret one-time links go through the scripts in
`~/obsidian/obsidian-work/.ai/epam/`. Routing is in its `README.md`. Writes
need my per-action approval. To send a colleague a password or token, make
a link with `secret.sh new` (message on stdin, link on stdout) and put the
link in a 1:1 message; never open the link.

## Telegram

Two routes. The `use-telegram` skill covers both, the replica, and the chat
ids:

- **My account**: the `tg` CLI in `~/cockpit-core/skills/use-telegram/`
  (a full user session). It exists only on my local machine, not on cloud
  setups.
- **Bot `@my_assistant_grok_bot`**: the Bot API token is in
  `~/cockpit-core/secrets/telegram-grok-bot-token` and
  `~/obsidian/obsidian-work/.ai/telegram/.grok_bot_token`. Syncthing syncs both,
  and git ignores both. The Grok Bot machines also keep it in their agent
  secrets. Never print it.

When I ask you to send me something or notify me on Telegram, use the bot
and send to my chat id `448468987`. A message from my own account does not
ping me. Where `cockpit-core` is absent, read the obsidian-work path.

    T=$(cat ~/cockpit-core/secrets/telegram-grok-bot-token)
    U="https://api.telegram.org/bot$T/sendMessage"
    curl -s "$U" -d chat_id=448468987 --data-urlencode text="..."

## Telegram channels for every agent

The bot `@my_assistant_grok_bot` is in my productivity and learning groups. They are my working inbox and notebooks. Any agent may use them when
a task needs them, not only Grok Bot:

- **AI productivity** (forum group):
  - `Tasks`: my personal backlog. Each item is one message, numbered
    `P<n> · <status> · <title>`.
  - `Work tasks`: the work backlog, numbered `W<n> · <status> · <title>`.
  - `Meeting summaries`, `Grok Bot Health` (weekday health status), `General`.
- **Productivity** (group): `Tasks` and `Work` are my
  quick-capture inboxes. One message is one task, and a done task is
  deleted.
- **AI assisted learning** (forum group): AI-assisted
  learning notes, one topic per subject, for example `General`, `Worth your
  time`, `My reading`, `Math`, `Physics`, `AI & future`, `IT`. A second
  group with the same name is an old basic group.
- **Learning** (group): topic notebooks, plus the knowledge chats `My
  reading`, `IT`, `History`, `Content processing`, and `Apeiron notes`. The
  7-day digest is
  `~/obsidian/obsidian-personal/.ai/telegram-replica/learning-digest-7d.md`.
- **Quick capture**: group `Daybook` for short diary notes, and Saved
  Messages on my own account.

Rules:

- Read first. The knowledge chats are curated daily at 16:00 into the
  notes of `~/obsidian/obsidian-personal` (skill `telegram-to-vault`), so
  search the vault. The raw messages sit in
  `~/obsidian/obsidian-personal/.ai/telegram-replica/messages/`. Neither
  covers `AI assisted learning`, so read that group live.
- Add or delete a task only when I ask. Keep the `P` or `W` numbering when
  you add an item.
- Post into a channel only when the task calls for it or I ask.
- The corporate EPAM Grok Bot box has no personal chats. Skip these channels
  there.
- Chat names and topic names are enough. Use the ids in the `use-telegram`
  skill when a name is ambiguous.

## Obsidian vaults: Git over Tailscale (no Syncthing)

Since 2026-11-17 the two vaults `~/obsidian/obsidian-work` and
`~/obsidian/obsidian-personal` do not use Syncthing. Syncthing still syncs my
other folders (`DATA/*`, `agentic-context`, `local-git`, `vimwiki`, photos).
Never add a vault back to it.

How it works:

- The hub is a bare repo on my laptop (`artem-laptop` in the tailnet):
  `/home/artem/git-hub/obsidian-work.git` and
  `/home/artem/git-hub/obsidian-personal.git`. It lives outside every
  Syncthing folder.
- Every machine has a normal clone in the same path as before. The remote is
  named `hub`:
  `ssh://artem@artem-laptop.tailb8af8a.ts.net/home/artem/git-hub/<vault>.git`.
  The branch is `main`.
- The hub is the only remote machines share. Do not push to another machine's
  working copy, and do not add other devices as remotes.
- Machines reach the hub with their own SSH key. I add each key by hand.
  Do not edit `authorized_keys` on my laptop.

Rules for agents:

- Before you work: `git pull --rebase --autostash hub main`.
- After you work: commit your changes cleanly with a plain message, then
  `git push hub main` (and `git push local main` when `local` is configured).
- If the push is rejected, pull with rebase again and retry. Never force-push.
- If a pull or rebase hits a conflict, resolve it yourself when the intent is
  clear (independent additions, index lines, logs, watermarks, non-overlapping
  sections), verify the merged result, continue the rebase, and push.
  Escalate to me only when both sides edit the same prose or decision
  incompatibly and you cannot safely keep both.
- The laptop must be on. If the hub is unreachable, commit locally and push
  once reachable.
- Git does not carry gitignored files. Tokens, PATs, cookies, and `assets/`
  in the work vault do not travel any more. Copy a new or rotated token to
  each machine by hand.
- `git push local main` still backs up to `~/g/*.git`. That is a separate
  backup remote, not the hub.
