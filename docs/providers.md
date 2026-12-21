# Provider Architecture

Claude Notch supports Claude, Codex, Antigravity, DeepSeek and opencode-go through a shared
`ProviderUsageSnapshot` model. The UI only renders normalized limits, statistics, recent activity,
plan metadata, and status information; each provider owns its data acquisition and mapping logic.

A limit can name its `group`, the quota it counts against: the Codex rate-limit bucket or the
Antigravity model group. Claude and opencode-go have one quota and leave it empty. The closed pill
reads the leading limits that share the first limit's group, so the order a provider gives its
limits decides what sits beside the notch: 5-hour, 7-day and Fable for Claude, 5-hour and 7-day of
the top-level Codex bucket (model buckets such as Codex Mini stay in the card), 5-hour, 7-day and
monthly for opencode-go. The pill rings the first of them and the tightest of the rest, as described
in [Collapsed Icons on the Menu Bar](island.md#collapsed-icons-on-the-menu-bar).

`dailySeries` holds the last 224 days (32 weeks), oldest first, zero-filled, for the
[Activity Chart](island.md#activity-chart). Claude and opencode-go record cost and tokens for each
day, Codex and Antigravity tokens only, and DeepSeek only the money it saw leave the balance, so
only Claude and opencode-go offer the cost or tokens choice.

## Claude

The Claude provider keeps the existing behavior:

- reads account limits from a signed-in Claude Desktop, supported browser, or Claude Code session;
- computes local token, cost, and session totals from Claude Code logs;
- shows 5-hour, 7-day, Fable, and projected cost metrics.

Claude Code deletes session logs older than 30 days (its `cleanupPeriodDays`), so the app keeps
its own daily totals in `~/Library/Application Support/Claude Notch/claude-days.json`: tokens and
cost per local day, merged after every log scan (at launch, then every 10 minutes) by keeping the
larger figure for each day. The chart and the all-time figures read this file, so days whose logs
are gone still count. An unreadable file becomes the provider's `problem` and is never
overwritten; the chart then shows only the days still in the logs.

The plan label comes from `~/.claude.json`, which Claude Code keeps: `oauthAccount.planDisplayName`
as Claude Code itself names the plan (for example "Max" or "Ultra"), shown as "Claude Max". The
file is re-read whenever its modification date changes, so a plan change shows within 5 s of Claude
Code writing it. Only an older Claude Code without `planDisplayName` falls back to
`organizationRateLimitTier`, mapped by `Fmt.planLabel` (`max_20x` is Ultra and `max_5x` is Max
since the October 2026 rename; any other tier is spelled out from its ID).

When a Claude Code status line writes `~/.claude/notch-usage.json`, that file is the main source
for the 5-hour, 7-day and Fable limits and their reset times, because it costs no request at all.
Claude Code hands its own `rate_limits` to the status line command, and the script stores them:

- `five_hour` and `seven_day`: `used_percentage` (0–100) and `resets_at` (Unix seconds);
- `model_scoped`: Claude Code's per-model windows, `display_name`, `utilization` (0–100) and
  `resets_at` (ISO 8601); the entry named Fable is the Fable weekly limit;
- `updated_at` (Unix seconds): when the session received these limits, plus `rate_remaining` and
  `ctx_remaining` for older readers.

Every open session runs the status line on a timer, and a session's `rate_limits` change only when
it gets an API response, so an idle session keeps handing over old figures. The script therefore
remembers, per session, when `rate_limits` or `cost.total_api_duration_ms` last changed, uses that
as `updated_at`, and writes the file only when it is later than the one already there.

Limits received in the last 180 s replace the ones on screen; credits and extra-usage spend still
come from the last API reading. While they stay that fresh the API is called at most every 10
minutes (an attempt counts, whatever it returns), only for those extras. A manual refresh within
90 s of `updated_at` reads the file and makes no request. Without the file, or once its limits are
older than 180 s, the API is polled every minute. An unreadable file becomes the provider's
`problem`.

Every failed read carries its reason: rate limited, offline, no sign-in found, an expired Claude
Code login, or the HTTP status the server refused with. The reason becomes the manual refresh
result and, once the limits are older than 150 s, the provider's `problem`.

The Claude Code usage endpoint (`api.anthropic.com/api/oauth/usage`) answers 429 when it is called
too often; a 60-second poll plus a manual refresh is enough to trigger it. On a 429 the provider
stops calling it for 60 s, doubling on each further 429 up to 10 minutes (or longer if the server
sends a longer `Retry-After`), keeps the last limits on screen, and resets the wait after the next
success. A manual refresh during the wait reports the rate limit instead of calling again.

## Codex

The Codex provider uses the official local `codex app-server` JSON-RPC interface:

- `account/read` returns the login type and plan (`planType`, such as `pro` or `plus`, shown as
  "Codex Pro"), read on every poll;
- `account/rateLimits/read` returns dynamic limit windows, reset times, and credits;
- `account/usage/read` returns account-level daily buckets (only days with use; the activity chart
  zero-fills the rest) and lifetime token totals;
- `thread/list` returns recent task metadata.

The app does not parse private `~/.codex/sessions` JSONL files and does not estimate Codex dollar
costs. Account-level token totals require ChatGPT authentication; API-key-only sessions may still
return rate limits but the official interface does not provide account usage totals.

The executable is discovered in this order:

1. the explicit `CODEX_NOTCH_BINARY` path;
2. the binary bundled with the ChatGPT or Codex app;
3. common Homebrew locations;
4. the inherited `PATH`.

Only configure `CODEX_NOTCH_BINARY` with a trusted executable. The app launches the selected binary
with fixed `app-server --stdio` arguments and never invokes a shell.

## opencode-go

opencode-go reads the server's own meters first, with local history as the fallback:

- **Web (preferred).** The `opencode.ai` browser session cookie is read from the local cookie
  store (same mechanism as the Claude provider) and used for `GET /console/api/orgs` (workspace
  ID), then `GET /console/api/go/status` with `x-org-id` (5-hour / weekly / monthly meters plus
  `endsAt` renewals) and `GET /console/api/billing/status` (prepaid Zen balance). With
  `OPENCODE_API_KEY` set, `GET /zen/go/v1/usage` is used instead. The provider is offered once
  `~/.local/share/opencode/auth.json` carries a key or `opencode.db` history exists (file
  checks only, never the Keychain); a failed round trip keeps the last good reading.
- **Local.** `~/.local/share/opencode/opencode.db` (`session_message`, falling back to the older
  `message`/`part` tables) is read for per-turn costs and token counts (`$.tokens`: input, output,
  reasoning, cache read and cache write), bucketed into rolling 5-hour, UTC-week
  and calendar-month windows. Like the Claude logs, this is labelled `local`.

## Antigravity

The Antigravity provider draws on two independent sources, so one failing does not blank the panel.

**Quota** comes from the CLI's own read-only slash command:

```
agy -p "/usage" --output-format json --print-timeout 30s
```

The CLI answers this itself rather than routing it to a model. The official changelog describes
the read-only print-mode commands as emitting "a structured payload under `--output-format json`
… without starting an agent turn, spending quota, or leaving a conversation behind." Polling it
therefore costs nothing. Each group (Gemini, and Claude/GPT) reports a 5-hour and a weekly bucket
as a `remaining_fraction` plus a reset time, which map directly onto `UsageLimitMetric`.

Two things the provider is strict about:

- It requires the structured `command.name == "usage"` envelope. An older CLI let `/usage` fall
  through as literal prompt text, so the *model* answered with plausible prose and invented
  numbers; requiring the envelope makes that read as unavailable instead.
- It keys off the payload's `status` field, never the exit code, which is `0` even on failure.
  The CLI's own error text embeds internal endpoint URLs and is never surfaced in the notch.

Output is capped at 8 MiB, and a CLI that outlives its own `--print-timeout` is terminated by a
45-second watchdog (SIGTERM, then SIGKILL). Every poll shares one queue, so a wedged `agy` would
otherwise stall the provider indefinitely rather than for a single tick.

**Consumption** is read from the local conversation stores under `~/.gemini/antigravity-cli/` and
`~/.gemini/antigravity/`, which is what fills the activity chart, the stat tiles and the sessions
list. Quota says what is left; only these say what was spent, on which model, and in which
project. They are also readable offline, so the panel keeps its detail when the quota call fails.

Each conversation is a SQLite store whose `gen_metadata` rows hold protobuf-encoded per-turn
token counts. Antigravity publishes no schema for them, so the field mapping in
`AntigravityLocalStore` was read off the wire format and validated against a full local history:
`output == thinking + text` held for all 2,638 turns checked, which is what pins those fields to
their meanings. Rows that fail to decode are skipped rather than guessed at, so a schema change
costs accuracy and never a crash. Stores are cached by modification date, so a poll re-parses
only what changed.

The executable is discovered in this order:

1. the explicit `ANTIGRAVITY_NOTCH_BINARY` path;
2. `~/.local/bin/agy`;
3. common Homebrew locations;
4. the inherited `PATH`.

As with `CODEX_NOTCH_BINARY`, only configure this with a trusted executable. The app launches it
with fixed arguments and never invokes a shell.

The closed pill rings the windows of whichever group owns the currently selected model (read from
the CLI's `settings.json`), so working in a Claude model does not put Gemini numbers on the notch.
Quota is pool-level: all Gemini models share one allowance and Claude/GPT share another, which is
why the tiles name the group rather than a model.

**Plan** ("Pro") is `userStatus.planStatus.planInfo.planName` from the `GetUserStatus` call of
Antigravity's own local language server (`AntigravityUserStatus`). A running server leaves a
discovery file with its `pid`, `httpPort` and `csrfToken`: `~/.gemini/antigravity/daemon/ls_*.json`
for the desktop app, `~/.gemini/antigravity-cli/daemon/cli_*.json` for the CLI's shared server.
The provider posts to `http://127.0.0.1:<httpPort>` on the first one whose process is alive. With
no server running it starts the CLI's shared server (`agy server start`), asks it, and stops it
again (`agy server stop`). The plan is read
after the first successful quota reading, then every 6 hours or on a manual refresh; a failed read
waits an hour before the next try, and the last known plan stays on screen.

## Availability

A provider is offered only when this Mac has something to show for it: Codex when the `codex`
executable is found, Antigravity when the `agy` executable or a local conversation store exists.
Detection is file existence only, so it never prompts for the Keychain and never launches a CLI,
and it is cached briefly because the collapsed pill re-renders constantly.

Clicking the island's icon cycles only detected providers, so the click can never land on a tool
that isn't installed. Every provider stays listed on the settings page (the gear in the open card),
with undetected ones marked, so the feature remains discoverable and can still be selected by hand.
Claude is always offered: it falls back to the terminal feed and log estimates on its own.

## Refresh and Switching

Click the left icon to cycle through the installed providers, or pick one on the settings page.
The selection is persisted. Only the active provider is polled, so the others' readings age while
they are off screen. Switching to a provider whose reading is older than 150 s, or whose last read
failed, refreshes it through the refresh button (see
[Refresh Feedback](island.md#refresh-feedback)); any other switch fetches in the background.

Every provider snapshot keeps two messages apart:

- `notice`: a fact about the account that a refresh will not change, such as "Spend limit
  reached", "Balance too low for API calls", a sign-in or setup hint. It is shown as a line under
  the cards.
- `problem`: why the last read failed, such as "DeepSeek unreachable" or a Codex app-server
  error. It turns the refresh button amber and becomes a refresh's failure reason; the card keeps
  the last good numbers.

A card with nothing to show displays the notice, then the problem.

## Security and Privacy Boundaries

- Provider reads are read-only. Claude Notch does not persist login tokens, browser cookies,
  prompts, or account responses in application storage.
- Codex responses are capped at 8 MiB, and raw app-server stderr or RPC error details are not shown
  in the notch.
- Raw Codex prompt previews and account email addresses are neither decoded for display nor retained
  by the provider model. Recent activity falls back to the local project folder name.
- Claude browser-cookie queries match only `claude.ai` and `.claude.ai`; temporary SQLite copies use
  owner-only permissions and are deleted after each read.
- The Antigravity CSRF token is read from the server's own discovery file for each plan read,
  sent only to that server on `127.0.0.1`, and never stored. Only `planName` is decoded from the
  answer; the account name and email in it are not.
- Antigravity stores are opened read-only and never written. Prompts, transcripts and artifacts
  are not read: the provider touches only the `gen_metadata` token counts and the workspace path
  in `trajectory_metadata_blob`. Account emails are neither decoded nor retained, and recent
  activity falls back to the local project folder name.
- Sparkle updates come only from the HTTPS appcast of this fork's latest GitHub release and are
  verified with this fork's EdDSA public key (see [Releasing](releasing.md)).
- The app is not sandboxed because its core features require read-only access to browser session
  stores, Claude Code logs, and the locally installed Codex executable.

## DeepSeek

DeepSeek's API has a balance endpoint and nothing else about usage, so that is all the provider
asks for:

```
GET https://api.deepseek.com/user/balance   (Authorization: Bearer <key>)
```

- **The key** comes from `DEEPSEEK_API_KEY` in the app's environment, or from *DeepSeek key…* on
  the settings page, which stores it as a generic password in the login Keychain. It is
  read once per launch and sent nowhere but api.deepseek.com. The provider is offered only once a
  key exists, which `ProviderAvailability` learns from a flag rather than a Keychain read.
- **The wallet** shown is the funded one: an account can hold a CNY and a USD wallet, usually
  with one empty, and the first listed is not always the one with money in it.
- **Spend** is observed, not reported: `DeepSeekSpendLedger` counts each fall in the balance
  between readings as spend on the day it was seen, and each rise as a top-up, never netted
  against spend. Time the app wasn't running lands on the next reading's day. Daily spend is kept
  for 224 days, the span of the activity chart.
- **Peak and off-peak** follow DeepSeek's published rule: 09:00–12:00 and 14:00–18:00 Beijing
  time, Monday to Friday, excluding Chinese statutory holidays. The holiday dates ship for the
  current year (`holiday-cn-<year>.json`) and are refreshed on the 28th of each month (Beijing time, or at the next launch if missed) from
  [holiday-cn](https://github.com/NateScarlet/holiday-cn) over jsDelivr, so a new year's
  arrangement arrives without a release. While a needed year is missing (the current one, or
  next year in December) the check runs daily instead, so the notice lands before New Year's Day. A year with no data falls back to the weekday rule.

DeepSeek has no limit window, so the closed pill shows the balance in place of the rings, shortened
to fit the ear (`¥4.2` below 10, `¥86` up to 999, then `¥1.2k`), in red when it is too low for
API calls. The card header shows it to one decimal with a dot for the phase: green off-peak, amber
at peak, red when the balance is too low.

## Rotation

*Rotate* on the settings page switches the island to the next available provider
every 10 s, 30 s or minute. While it is on, every available provider is polled in the
background (normally only the one on screen is), so a switch never lands on a stale or empty
card. Rotation holds while the card is open, and a provider picked by hand gets a full interval.
Rotated-to providers are not saved as the choice; the saved one is still what the user picked.

## Validation

Run the full test suite:

```bash
swift test
```

Run the opt-in live Codex integration test on a machine with an authenticated Codex installation:

```bash
CODEX_NOTCH_RUN_INTEGRATION_TEST=1 swift test --filter liveAppServerExchangeWhenRequested
```

Run the opt-in Antigravity integration test against this machine's real conversation history. It
reads local stores only and never invokes the CLI:

```bash
ANTIGRAVITY_NOTCH_RUN_INTEGRATION_TEST=1 swift test --filter liveLocalStoreWhenRequested
```
