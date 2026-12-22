# Model check at session start

I sometimes switch an agent to a cheaper model for one task and forget to
switch it back. This check catches that before a weak model does real work.

## When

- At the start of every interactive session, before you read files, run
  commands or answer the task.
- Again when the model changes inside the session (`/model` in Claude Code,
  `/model` in Codex, a model switch in any other CLI).

## How to find your model

Use what the harness tells you, not your own guess about who you are.

- **Claude Code**: the system prompt names the model and its exact ID.
- **Muse Code**: the system prompt names the model and its exact ID (for example `muse-wonder-1.0`).
- **Codex**: before the ask, one read-only check is allowed. Find the
  rollout ending in `-$CODEX_THREAD_ID.jsonl` in the active Codex home's
  sessions directory. Read the last `turn_context` event's `payload.model`.
  Use this exact ID over family wording like "based on GPT-6". A config
  default alone cannot confirm the active turn. If unknown, say so and ask.
- **Other agents** (Grok CLI, OpenCode, Cursor agent, Muse, Antigravity,
  Grok Bot): the model the CLI reports for this session, or its config.

If you cannot tell which model you are, treat it as below the bar and ask.

## The bar

| Family | At or above the bar | Below the bar (ask) |
|---|---|---|
| Claude | Opus 5.6, Fable 5.1 | Sonnet, Haiku, older Opus |
| OpenAI (Codex) | GPT-6.3 Astra (`gpt-6.3-astra`) or stronger | GPT-6.2 and earlier, weaker variants, or unknown OpenAI models |
| Gemini | Gemini 4 Neon (on par with or slightly better than Opus 5.5 in benchmarks; the only usable Gemini model on current subscription), Gemini Carbon (strong, but not included in current subscription) | other Gemini models |
| Kimi (Moonshot AI) | Kimi K1, Kimi K3.1 Pro (`kimi-k3.1-pro`) | other Kimi models, or unknown Kimi models |
| Muse (Meta) | Muse Wonder (`muse-wonder-1.0`) | other Muse models, or unknown Muse models |
| Anything else | a top model of its vendor, as strong as the above | anything smaller, or unknown |

When a newer model comes out, a model at least as strong as the bar passes.
Update this table when the bar moves.

## No tool call before the ask

On a below-bar model, the ask is the whole first turn. No tool call comes
first: no file read, no search, no "quick look". A task in my first message
does not waive the ask. It waits.

Only my typed reply in this session answers the question. These do not:

- the output of `/model`, including "Kept model as ..." (I may have run it to
  look, or by habit);
- a model set in settings, config or an env var;
- my own guess that I chose this model on purpose;
- silence, or a task that starts with no mention of the model.

If I already answered "continue" earlier in this session and the model has
not changed, do not ask again. Otherwise ask.

Self-check before the first tool call of a session, and right after every
model change: "Am I below the bar, and did I ask in my text, and did I get a
typed answer?" If any part is no, ask now.

## What to ask

Your first reply is one line and nothing else, for example:

> This session runs on Sonnet 5.6, below the Opus 5.6 bar. Continue on it,
> or will you switch?

Then wait. Start the task only after I answer. If I say continue, do not ask
again in this session unless the model changes.

## Who does not ask

- A side agent, or a headless run (`claude -p`, `codex exec`, `grok
  --prompt-file`), whose model was picked on purpose by me or by the parent
  agent. A cheaper model there is a choice, not a mistake.
- A headless run that cannot ask still names its model and says "below the
  bar" in its first line of output, so the weak model shows.
