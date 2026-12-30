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
vledger replay --suite replay/suites/read.json --a replay/configs/builtin-read.json --b replay/configs/vctx-read.json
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

## Replay: an A/B on the same tasks

`compare` judges cohorts of real sessions, whose task mix differs. `replay` runs
the *same* tasks through Claude Code under two configurations and compares them
per task:

```sh
vledger replay --suite replay/suites/read.json \
  --a replay/configs/builtin-read.json --b replay/configs/vctx-read.json [--runs 3] [--json]
```

Options: `--runs N` (default 3) runs a side per task; `--parallel 1|2` sessions
at once (default 1; a live session holds 1.5–2 GB, so never more than 2);
`--band PCT` (default 10) the least noise band; `--task ID` (repeatable) only
those tasks; `--min-free-gb N` (default 16) memory available before each
session starts, asked again every `--wait SECS` (default 30), 20 times at most,
after which the session is not run (and fails); `--work DIR` (default
`$TMPDIR/vledger-replay`) where clones and worktrees go; `--claude BIN`.

A **suite** (JSON) is `{"name", "model", "effort"?, "tasks": [{"id", "repo",
"commit", "prompt", "check"}]}`. Each session runs in a fresh `git worktree` of
`repo` at `commit` (a clone is kept under `DIR/repos`); `check` is an `sh`
command run in the worktree afterwards, with `$VLEDGER_STREAM` naming the
session's stream (`DIR/runs/<tag>/<task>-<a|b><n>.jsonl`, the tag being when the replay started, kept, stderr beside it as
`.err`), and exits 0 when the task was done (a read task greps the final answer
with `jq -r 'select(.type=="result")|.result'`; an edit task inspects the tree).

A **config** (JSON) is `{"name", "args"?: [...], "mcp"?: {...}, "settings"?:
{...}}`: extra `claude` arguments (`--tools`, `--disallowedTools`, …), an MCP
configuration and a settings fragment. A session is

```text
claude -p PROMPT --output-format stream-json --verbose --no-session-persistence
  --setting-sources project --strict-mcp-config --mcp-config MCP
  --permission-mode bypassPermissions --model MODEL [--effort E] [--settings S] ARGS...
```

so the user's settings, hooks, CLAUDE.md and MCP servers stay out and the two
sides differ only by their configs (managed settings, which no flag drops,
apply to both alike). Sessions are not saved to `~/.claude/projects`, so they
never enter `report` or `compare`. Runs alternate which side goes first.

Per session: **tokens**, exact, from the session's own `result` line (input +
cache read + cache creation + output, summed over every model in
`modelUsage`); **cost** (`total_cost_usd`); **wall-clock** from start to exit;
**tool calls**, from the stream (each line stamped as it arrives) read by the
transcript parser above; **ok**: the session ended in success and the check
passed.

Per task, the medians of each side's runs. The **noise band** is the widest of
`--band` and half of either side's range of runs as a percentage of its median;
B within it either way is `same`, lower `better`, higher `worse`, fewer than two
runs a side `unknown`. For the suite: the sums of the task medians, against the
tasks' bands averaged with A's medians as weights; `unknown` when any task is.
Successes are compared as counts. Exit 1 when B is worse for the suite on
tokens, time or successes.

`--json` (version 1):

```text
{"vledger":1, "kind":"replay", "suite":"…", "a":"…", "b":"…", "band_pct":N,
 "tasks":[Row], "total":Row, "success":"better|same|worse", "tools":{"a":{TOOL:N}, "b":{TOOL:N}}}
Row:     {"task", "tokens":Measure, "time":Measure, "calls":{"a","b"}, "ok":{"a","b"},
          "runs":{"a","b"}, "cost_usd":{"a","b"}}
Measure: {"a":median, "b":median, "delta_pct":N|null, "band_pct":N, "verdict":"…"}
```

`replay/` holds a starter set: suites `read` (6 tasks), `edit` (6), `docs` (3)
and `web` (7: fetches, and searches with no URL given) on public repositories
at pinned commits, and `shell` (7) on a local fixture; and configs for the
take-overs, each pair with only the tools the question needs: `builtin-read`
(Read, Glob) against `vctx-read` (Glob, vctx read) on the read suite;
`builtin-files` (Read, Edit, Write, Glob, Grep) against `vedit` (Glob, Grep,
vedit) on the edit suite; `context7` against `vdocs`; `builtin-web` against
`vweb`; `builtin-bash` (Bash) against `vrun` (vrun's MCP tools, no Bash) on the
shell suite. The candidate binaries (`vctx`, `vedit`, `vdocs`, `vweb`, `vrun`,
`context7-mcp`) are found on `PATH`.

The `shell` suite's repository is `replay/fixtures/shellwork.git`, relative to
where `vledger` runs: build it first with `bash replay/fixtures/shellwork.sh`
(the same commit hashes on every machine) and run from the repository root.
Its `fix-failing-test` task builds and tests a dependency-free crate.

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
