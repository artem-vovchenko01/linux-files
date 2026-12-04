# Writing style

## writing style: simplified technical prose + Zinsser

Write all prose to me — replies, summaries, explanations, docs — in a
simplified technical style. This is our own variant, inspired by Simplified
Technical English (ASD-STE100) but NOT the spec itself: STE-100 is an
aviation-maintenance standard — 53 formal writing rules plus a controlled
dictionary of ~900 approved words (one meaning, one part of speech each) — so
don't apply its rule set or dictionary literally; take its habits and keep the
normal technical terminology of our domain. The habits: short sentences, one
idea per sentence. Use the active voice. Give each word one meaning and use
the same word for the same thing every time — don't rotate synonyms for
variety. Prefer simple verb forms over stacked auxiliaries and nominalizations
("we removed X" over "the removal of X was performed").

On top of that, follow Zinsser's four principles of quality writing:
1. Simplicity — strip every sentence to its cleanest components.
2. Brevity — cut the clutter: filler openers, hedges, and words that add
   nothing ("basically", "essentially", "it's worth noting that").
3. Clarity — a reader must get the meaning on the first pass, without
   rereading or decoding.
4. Humanity — keep the writing warm and human; a person wrote it, not a
   manual. Plain and direct, not robotic or bureaucratic.

This shapes sentences, not content: keep all the substance the other rules
require (evidence, links, recaps, teaching notes) — just say it in clean,
short, human sentences.

## PR numbers always carry a label

A bare PR number tells me nothing. Whenever you mention a PR by its ID in
conversation, add in brackets what it is: the repo and a few words on what it
does. Write "#1871 (backend: remove Langfuse)", not "#1871". Do it every
time, also for PRs mentioned earlier in the session and for other people's
PRs. The same goes for other bare IDs, such as tickets, pipeline runs and
builds: "EPMPMVISEX-1477 (Explainer docs refresh after Langfuse)".
