# id_vledger

`vledger`: token and time accounting for agent tool calls, read from Claude Code
transcripts. It is the take-over gate of the `id_v*` toolbelt: a tool that replaces
a Claude Code built-in must be no worse on tokens and no worse on time, and
`vledger compare` says whether it is.

It reads `~/.claude/projects/*/*.jsonl` and the subagent transcripts beside them
(`*/<session>/subagents/*.jsonl`), read-only. Only metrics come out: tool names,
session ids, models, times, byte counts and token counts. No message text, tool
input or tool output is ever printed (a transcript can hold secrets).

## Use

```sh
vledger report                                  # every call, grouped by tool
vledger report --since 2026-12-16 --by day      # the last two weeks, by day
vledger report --project dotfiles --tool Read --tool mcp__vctx__read --json
vledger compare --a tool=Read --b tool=mcp__vctx__read
vledger compare --a until=2026-12-01 --b since=2026-12-01 --tool Bash
vledger --version | --help
```

`report` options: `--since DATE` (inclusive), `--until DATE` (exclusive),
`--project P` (substring of the project directory name), `--session S` (prefix),
`--model M` (substring), `--tool T` (full name, MCP tools as `mcp__server__tool`;
repeatable), `--subagent yes|no`, `--by tool|session|day|model`, `--json`,
`--root DIR` (default `$CLAUDE_CONFIG_DIR/projects`, else `~/.claude/projects`).
DATE is `YYYY-MM-DD` or `YYYY-MM-DDTHH:MM[:SS]`, UTC.

`compare --a FILTER --b FILTER`: A is the baseline, B the candidate. A FILTER is
`key=value[,key=value…]` with the keys `since`, `until`, `project`, `session`,
`model`, `tool` (repeatable) and `subagent` (`yes`/`no`), meaning what the
`report` options do. `--tool T` (repeatable) is added to both cohorts. The verdict,
for tokens and for time each, is judged on medians: B within `--band PCT`
(default 10) percent of A either way is `same`, lower is `better`, higher is
`worse`; fewer than `--min N` (default 10) samples on either side is `unknown`
(time counts only calls that got a result).

Exit status: 0; 1 when a `compare` verdict is `worse`, or the root cannot be
listed; 2 for a bad command line.

A file not modified since `--since` (in `compare`: the earlier of both cohorts'
`since`, when both have one) is not read at all. Files are read in parallel, one
fiber each, as many at once as there are CPUs. Over 2.7 GB of transcripts (1218
files) a full report takes about 1 s on drakkar.

## What is measured

A **call** is one `tool_use` block and the `tool_result` that answers it (matched
by id). A call seen in more than one file (a resumed session repeats its history)
counts once, from the first file by path; the rest are `repeated`.

- **seconds**: from the timestamp of the transcript line with the `tool_use` to the
  line with its `tool_result`. A call without a result is `open` and has no time.
- **input bytes**: the tool input as JSON text. **result bytes**: the result
  content's bytes (a string), or its JSON text (an array of blocks).
- **failed**: the result has `is_error: true`.
- **usage** (exact): the sum of `message.usage` (input, cache read, cache creation,
  output) over the distinct API responses the selected calls were made in. Lines
  of one response share its usage, which counts once; `<synthetic>` responses
  are skipped.

**Tokens per call are estimates**, and labelled so in the text output:

- *call tokens*: the response's output tokens, shared out over its content blocks
  (text, thinking, each tool_use's input and name) by their size in bytes;
- *result tokens*: how much the prompt (input + cache read + cache creation) grew
  from the response before the result to the response after it, less that earlier
  response's output, shared out over the results that arrived in between by their
  size. This is the result's real cost in context, including whatever came with it
  (hook output, system reminders). When there is no response after it, or the
  prompt did not grow (a compaction), the result counts `bytes / 4` instead
  (`from_bytes`);
- *tokens* = call tokens + result tokens.

Percentiles are nearest-rank: of n sorted values, p50 is the ⌈n/2⌉-th and p90 the
⌈9n/10⌉-th, so every figure is one that was measured.

## JSON (`--json`, version 1)

One line; the keys appear in this order and are stable within version 1 (a change
to them bumps `vledger`). Times are integer milliseconds (`first_ms`/`last_ms`
since 1970 UTC); every `Dist` is `{"p50", "p90", "total"}`.

```text
report:
{"vledger":1, "kind":"report", "by":"tool|session|day|model",
 "sessions":N, "first_ms":N|null, "last_ms":N|null,
 "files":N, "unreadable":N, "bad_lines":N, "repeated":N,
 "turns":N, "usage":{"input":N,"cache_read":N,"cache_creation":N,"output":N},
 "total":Summary, "groups":[{"key":"…", …Summary}]}

compare:
{"vledger":1, "kind":"compare", "band_pct":N, "min":N,
 "a":Summary, "b":Summary,
 "tokens":Side, "time":Side}

Summary: {"calls":N, "failed":N, "open":N, "from_bytes":N,
          "ms":Dist, "tokens":Dist, "call_tokens":Dist, "result_tokens":Dist,
          "input_bytes":Dist, "result_bytes":Dist}
Side:    {"a":median, "b":median, "delta_pct":-12.5|null, "verdict":"better|same|worse|unknown"}
```

`groups` are sorted by calls (most first, then key) for `tool` and `model`, by
key for `session` and `day`. `delta_pct` is (B - A) / A in percent, one decimal,
`null` when A's median is 0. `time` medians are milliseconds, `tokens` medians
tokens. `bad_lines` counts lines that looked like a call or a response but were
not valid JSON or had no timestamp; `unreadable` counts files that could not be read.

With Nix: `nix run github:Industrial/id_vledger`. With cargo: `cargo install id_vledger`.

## Development

```sh
devenv shell -- check       # fmt, clippy -D warnings, tests, cargo package
devenv shell -- check-nix   # alejandra, nix flake check
devenv shell -- coverage    # cargo llvm-cov, then id_vcov check against coverage.toml
devenv test                 # check and check-nix: the CI gate
```

Tests run on synthetic transcripts in `tests/fixtures/projects` (no real data):
the program on in-memory capabilities (`src/app.vlt`) and the binary on the files
(`tests/vlt/cli.vlt`), with exact expected reports.

## License

MIT
