# Agent queue

One shared board that shows which agent works on what, and in which folder.
Its job: two sessions must not do the same work in parallel without knowing.
Every agent in `ai-agents.md` uses it, on every machine that has the board.

## Where it lives

- Command: `agent-queue` (on PATH; the script is
  `~/linux-files/scripts/ai/agent-queue`). No arguments prints the board.
  Unknown arguments print the usage.
- Board: `~/DATA/agentic-context/agent-queue/`. Syncthing carries it to the
  laptop and the two personal Grok Bot boxes. A machine without that folder
  (the EPAM box) keeps a local board in `~/.local/state/agent-queue/`.
- All data sits in that one folder as small text files, one per running
  session. Parallel writers never clash that way. Never hand-edit them or
  merge them into one file.
- Each entry names the folders its session works on. So the board can be
  read for all folders at once, or for any one folder:
  - `agent-queue` or `agent-queue list`: the whole board.
  - `agent-queue list --here`: entries for the folder you are in.
  - `agent-queue list <path>...`: entries for those folders.

  A folder matches when it is the same, a parent, or a child folder.

## When to use it

1. **Start of a session**, after the model check: run `agent-queue` and read
   the board.
2. **Before work that changes files or state, or before long research**:
   `agent-queue start <model> "<task>"`. Pass `--folder <path>` once for each
   folder you will change, when that is not only the folder you are in. It
   prints the whole board, entries in your folders first, marked
   `SAME FOLDER`.
3. **Overlap**: when a live entry does a similar task, in your folders or
   anywhere else, stop and tell me before you start. Name the entry: agent,
   account, model, folders, task, and its `resume:` line. Do not race it.
4. **Task changes**: `agent-queue update "<new task>"`. When you move on to
   a new folder, add it: `agent-queue --folder <path> update "<task>"`. That
   also prints who already works there. Update also after a long stretch of
   work, so the entry does not go stale.
5. **Before a commit, push, or other step that is hard to undo**: run
   `agent-queue list` for your folders again. Another agent may have started
   since you looked.
6. **End**: `agent-queue done` when the task is finished, and before the
   session ends.

A quick lookup or a question that changes nothing needs no entry. A side
agent you spawned needs no entry; yours covers it.

## What goes in an entry

The script fills agent, account, host, folders, session id, resume command,
Pulpit chat id, and times. You give two things:

- **model**: short, as you would name it to me (`opus-5.5`, `gpt-6.2-sol`,
  `grok-5`).
- **task**: one line, under 160 characters. Say what, not how: "Add agent
  queue to the global CLAUDE.md", not a plan. No secrets, tokens, or links
  with tokens.

Keep the board light. One entry per session. No logs, no history: the board
shows only what runs now.

## Session id

Claude Code, Codex, and Grok CLI expose their session id; the script reads
it. Other agents (OpenCode, Cursor, Antigravity, Muse, Gemini, Grok Bot)
pass `--agent <name> --id <id>` on every call. Pick an id once per session,
for example `<host>-<date>-<short-slug>`, and reuse it.

## Stale entries

The board marks an entry `stale` after 4 hours without an update, and
drops it after 24 hours. A stale entry is a hint, not proof that the work
stopped. Check its folder (`git status`, recent files) before you take the
work over.

## Talking to another agent

The board says who works where. To ask that agent something or hand it
work, use the agent mailbox (skill `agent-mailbox`) in that folder, inbox
`to-<agent>`. The entry's `resume:` line opens that session.
