<div align="center">

<img src="docs/readme/clawd.png" width="72" alt="" />

# Claude Notch

**AI usage limits in your Mac's notch, for Claude, Codex, Antigravity, DeepSeek and opencode-go.**<br/>
Limits, resets, tokens and cost, one click away.

<br/>

[![Download for macOS](https://img.shields.io/github/v/release/riverfjs/claude-notch-tracker?style=for-the-badge&label=Download%20for%20macOS&labelColor=000000&color=333333&logo=apple&logoColor=white)](https://github.com/riverfjs/claude-notch-tracker/releases/latest)
&nbsp;
[![Fork of stevemcqueenz/claude-notch-tracker](https://img.shields.io/badge/Fork_of-stevemcqueenz%2Fclaude--notch--tracker-F5F5F7?style=for-the-badge&labelColor=000000)](https://github.com/stevemcqueenz/claude-notch-tracker)

![macOS 14+](https://img.shields.io/badge/macOS-14+-111111?logo=apple&logoColor=white)
![Apple Silicon and Intel](https://img.shields.io/badge/Apple_Silicon_%26_Intel-111111)
[![License MIT](https://img.shields.io/badge/license-MIT-111111)](LICENSE)

<br/>

<img src="docs/readme/tour.gif" width="800" alt="The island beside the notch: a click on the rings opens the Claude card, the refresh button spins and reports Updated, the gear swaps in the settings page and back, and a click on the rings closes it" />

</div>

Collapsed, it's just **Clawd** (the crab) on one side of the camera and two rings on the other:
your 5-hour session outside, and inside whichever of the week or Fable is closer to its limit.
Click the rings and
the island grows out of the notch into one card: your real limits on top, then today's spend, the
week and your sessions. Click away and it closes. No Dock icon, no menu-bar clutter.

## About this fork

This is a fork of [Claude Notch](https://github.com/stevemcqueenz/claude-notch-tracker) by
Stanislav Kulik. It redesigns the island as Liquid Glass, puts every option on a settings page
inside the card, gives the refresh button real feedback, and reads Claude's limits from the Claude
Code status line first. It installs as its own app with its own bundle ID and updates from this
repository's releases, so it can sit beside the original. Releases are not notarized yet; Install
below has the one extra step that takes.

## Install

1. **Download** from the [latest release](https://github.com/riverfjs/claude-notch-tracker/releases/latest): `ClaudeNotch-arm64.zip` for Apple Silicon or `ClaudeNotch-x86_64.zip` for Intel (Apple menu → About This Mac shows which you have). Unzip it and drag `Claude Notch.app` to Applications.
2. **Clear the download flag.** Releases aren't notarized yet, so macOS won't open the app until you run this once:
   ```bash
   xattr -cr "/Applications/Claude Notch.app"
   ```
3. **Open it.** When the Keychain prompt appears, choose **Always Allow** so it can read your local Claude session. Builds aren't signed with a Developer ID yet, so macOS asks once more after each update.
4. **Keep it around.** Open the island, click the gear and turn on *Launch at login*.

You need macOS 14 or later (Apple Silicon or Intel) and at least one of: a signed-in Claude session,
an authenticated Codex installation, an Antigravity CLI (`agy`) login, a DeepSeek API key, or an
opencode-go account.

<details>
<summary><b>Build from source</b></summary>
<br/>

```bash
git clone https://github.com/riverfjs/claude-notch-tracker
cd claude-notch-tracker
swift run ClaudeNotch        # dev run
bash scripts/make-app.sh     # builds dist/<arch>/Claude Notch.app and dist/ClaudeNotch-<arch>.zip for arm64 and x86_64
bash scripts/readme-shots.sh # re-renders the README images from demo data (needs ffmpeg)
```

Requires a full Xcode toolchain (the SwiftUI macros need it). Run
`export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` if `swift` points at the
Command Line Tools. How releases are built, signed and published is in [Releasing](docs/releasing.md).

</details>

## Every card on the island

<table>
<tr>
<td width="50%" valign="top"><img src="docs/readme/shot-claude.png" alt="Claude card: 5-Hour, 7-Day and Fable limits with reset countdowns, today's spend, top model and all-time spend, a 7-day spend chart and three named sessions with prompt-cache countdowns" /></td>
<td width="50%" valign="top"><img src="docs/readme/shot-settings.png" alt="Settings page: provider choice, island look with transparency, meter mode, usage in cost or tokens and Claude icon, behavior toggles, and the DeepSeek key, updates, GitHub and Quit buttons" /></td>
</tr>
<tr>
<td><b>Claude.</b> 5-hour, 7-day and Fable weekly bars, today's spend, the week and your sessions by name.</td>
<td><b>Settings.</b> Everything behind the gear: provider, look, behavior and the DeepSeek key.</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/readme/shot-codex.png" alt="Codex card: 5-Hour and 7-Day windows, tokens today, credits and all-time tokens, a 7-day token chart and recent tasks" /></td>
<td width="50%" valign="top"><img src="docs/readme/shot-antigravity.png" alt="Antigravity card: Gemini and Claude/GPT quota windows, tokens today, top model and all-time tokens, a 7-day chart and recent conversations" /></td>
</tr>
<tr>
<td><b>Codex.</b> Rate-limit windows, account tokens, credits, plan and recent tasks.</td>
<td><b>Antigravity.</b> Quota windows per model group, tokens and recent conversations.</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/readme/shot-deepseek.png" alt="DeepSeek card: balance, off-peak pricing now, spend today and over the last 7 days, a spend chart and a top-up" /></td>
<td width="50%" valign="top"><img src="docs/readme/shot-opencodego.png" alt="opencode-go card: 5-Hour, 7-Day and Monthly meters, this week's tokens, top model, renewal and a 7-day cost chart" /></td>
</tr>
<tr>
<td><b>DeepSeek.</b> Balance, and whether you're paying peak or off-peak rates right now.</td>
<td><b>opencode-go.</b> 5-hour, weekly and monthly meters, top model and renewal.</td>
</tr>
</table>

<div align="center">
  <img src="docs/readme/providers.gif" width="640" alt="With the card open, clicks on the left icon switch it from Claude to Codex, Antigravity, DeepSeek, opencode-go and back, each card fading into place as the island resizes" /><br/>
  <sub>One click on the left icon cycles through your providers, even while the island is open.</sub><br/>
  <sub>All images are rendered from the app's own views with made-up data.</sub>
</div>

## Providers

Only providers installed on your Mac appear. Click the left icon to cycle through them, or let the
island rotate on its own every 10 s, 30 s or minute (it holds still while the card is open).

| Provider | What you see | Where it comes from |
|---|---|---|
| <img src="docs/readme/chip-claude.png" width="32" alt="" /><br/>**Claude** | 5-hour, 7-day and Fable weekly limits, credits, today's cost with a projection for tonight, named sessions, all-time projects | A Claude Code status line that writes `~/.claude/notch-usage.json` (no requests), then Claude Desktop, a browser signed in to claude.ai, or the Claude Code CLI login. Cost and tokens from your local `~/.claude` logs |
| <img src="docs/readme/chip-codex.png" width="32" alt="" /><br/>**Codex** | Rate-limit windows, token totals, credits, plan, recent tasks, 7-day token chart | The official local `codex app-server` interface |
| <img src="docs/readme/chip-antigravity.png" width="32" alt="" /><br/>**Antigravity** | Quota windows, tokens, models, projects, week chart | The `agy` CLI's read-only `/usage` command (spends no quota), plus its local conversation stores |
| <img src="docs/readme/chip-deepseek.png" width="32" alt="" /><br/>**DeepSeek** | Balance, peak or off-peak pricing right now, spend today and this week | Your DeepSeek API key. Spend is observed from the balance going down, and labelled so |
| <img src="docs/readme/chip-opencodego.png" width="32" alt="" /><br/>**opencode-go** | 5-hour, weekly and monthly meters, renewals, Zen balance, sessions | Your opencode.ai browser session, with local history as the fallback |

## Features

- **Real limit tiles.** Your 5-hour session, 7-day weekly *and* Fable's own weekly limit, the same
  three bars the Claude desktop app shows, each with a reset countdown and colour-coded urgency.
- **One card.** Limits, today / top model / all-time, the 7-day chart and recent sessions on a
  single card that drops from the notch.
- **Liquid Glass.** Closed, the island has no surface of its own: its icons sit on the transparent
  menu bar. Open, it grows out of the notch as clear glass under a black gradient, with a
  Transparency slider. Light glass and the original black are one tap away in settings.
- **Never in the way.** The island's window is exactly the island's size, so the menu bar beside it
  stays clickable and its icons never shift. Closed, it holds no keyboard focus. Open, it takes
  focus without activating anything, so the app you are in keeps its menu bar, and Esc, a click
  elsewhere or switching apps closes it and hands focus straight back.
- **Smooth to open and switch.** The window grows before the card opens and shrinks only after it
  has closed, so the motion is never clipped. Switching providers or opening settings resizes the
  card on one spring while the pages fade in place.
- **Refresh with feedback.** The refresh button shows a spinner while it fetches, then a check, or
  a short reason such as "Rate limited" when it could not get a new reading. Its arrow turns amber
  while the numbers on screen are old or the last read failed; hover it to see why. Beside it, the
  age of the numbers ("now", "4m ago") says how fresh they are. Switching to a provider whose
  numbers are old refreshes it the same way.
- **Named sessions.** Your actual conversation titles from the sidebar, with today's spend per
  conversation. Tap the block to flip to your all-time biggest projects.
- **Cost, live.** Cost today with an *"~$X by tonight"* projection, your usage-credit balance, and
  all-time totals that keep the days Claude Code has already deleted from its logs. Prefer tokens?
  Switch Claude or opencode-go to *Usage: Tokens* in settings.
- **A week, or 32 weeks.** Every provider with a daily history charts the last 7 days right in the
  island, with today highlighted and the peak day labelled. Click the chart for a GitHub-style
  heatmap of the last 32 weeks.
- **DeepSeek, priced by the hour.** A dot shows the billing phase: green off-peak, amber at peak
  (09:00–12:00 and 14:00–18:00 Beijing time on working days, when DeepSeek bills double). Chinese
  public holidays count as off-peak, as DeepSeek's pricing says.
- **Clawd, the walking crab.** He quickens as you approach a limit and freezes when you're out.
  Prefer a mono crab or the Claude Spark? Pick your look under *Claude icon* in the settings.
- **Codex, as in the Codex app.** The mark plays the Codex app's new-chat animations: Spin turns the
  outline while the cursor blinks, Hello turns it a quarter at a time while the prompt flickers
  through symbols like `=<` and `</>`. Pick one, or let it alternate at random, under *Codex
  icon* in the settings. It speeds up as a limit nears and holds still at one.<br/>
  <img src="docs/readme/codex-mark.gif" width="360" alt="The Codex mark's two animations side by side: Spin turns the outline while the cursor blinks, Hello turns it a quarter at a time while the prompt flickers through symbols such as =&lt; and &lt;/&gt;" />
- **Hide in full screen.** An opt-in toggle tucks the island into the notch while a full-screen
  app owns the display, then slides it back on exit.
- **Zero fuss.** It draws its own notch on non-notch Macs, updates itself, and keeps every option
  behind the gear in the card.

<div align="center">
  <img src="docs/readme/transparency.gif" width="420" alt="On the settings page the Transparency slider is dragged to its ends: at the left the open island is almost solid black, at the right the warm wallpaper shows through its lower half" /><br/>
  <sub>Drag Transparency on the settings page to choose how much of the desktop shows through the glass.</sub>
</div>

<div align="center">
  <img src="docs/readme/shot-heatmap.png" width="408" alt="Claude card with the chart switched to a 32-week heatmap: one column per week, brighter cells for busier days, month names underneath and today outlined" /><br/>
  <sub>Click the chart to swap the last 7 days for 32 weeks.</sub>
</div>

## Using it

| Do this | To |
|---|---|
| **Click** the rings | Open the island. Click anywhere else, or press Esc, to close it |
| **Click** the refresh button, or press ⌘R while open | Fetch the provider now |
| **Tap** the sessions block | Flip between today's sessions and all-time top projects |
| **Click** the chart | Switch between the last 7 days and a 32-week heatmap |
| **Click** the left icon | Cycle through your installed providers |
| **Click** the gear in the open card | Provider, island look and transparency, meter mode, cost or tokens (Claude, opencode-go), Claude or Codex icon, rotation, Animate icon, Cache countdown in pill, Hide in full screen, Launch at login, Pause tracking, DeepSeek API key, Check for updates, GitHub, Quit |

## Privacy

Claude Notch reads local provider state and talks only to each provider's own first-party service.
There are no analytics and no servers of its own.

> [!NOTE]
> **Limits vs. local.** The 5-hour, 7-day and Fable tiles come from Anthropic and cover **all** your
> usage, including cloud and remote sessions. The `cost today` and `tokens today` figures are
> computed from your **local** `~/.claude` logs, so they're labelled `local`. Cloud work counts
> toward the limit bars but not toward the local dollar figure.

<details>
<summary><b>How it works, provider by provider</b></summary>
<br/>

**Claude.** Claude Notch reads *your own* local Claude session from Claude Desktop, a browser signed
in to claude.ai (Chrome, Brave, Edge, Arc, Firefox, Zen), or the Claude Code CLI. It calls the same
usage endpoint the official apps use, and shows the exact limit bars the desktop app does, including
Fable's separate weekly limit. For Desktop and browsers, the session cookie is read from the local
cookie store (Chromium's is decrypted with the OS Keychain "Safe Storage" key, the same mechanism
the browsers use). For the terminal, it reuses the Claude Code CLI's own login token from the
Keychain. That read is **read-only and never refreshed, so your CLI session is left untouched**.
macOS asks your permission via a Keychain prompt on first run.

**Codex.** Claude Notch starts the installed official `codex app-server` with fixed JSON-RPC
requests. It does not parse private Codex session logs or estimate dollar costs. Raw prompt
previews and account email addresses are not displayed or retained.

**Antigravity.** It runs the installed `agy` CLI with fixed arguments and reads its local
conversation stores read-only. Prompts, transcripts and artifacts are never read, only per-turn
token counts and the project folder name.

See [Provider Architecture](docs/providers.md) for every data source and security boundary, and
[Island Window and Liquid Glass](docs/island.md) for how the island takes clicks and focus and
which glass it draws.

</details>

## Credits

- The original app: **Claude Notch** by Stanislav Kulik
  ([stevemcqueenz/claude-notch-tracker](https://github.com/stevemcqueenz/claude-notch-tracker), MIT).
  This fork keeps its license and builds on its code and design.
- Clawd crab and Spark animation frames © **Mick Cesanek**
  ([claude-status-bar](https://github.com/m1ckc3s/claude-status-bar), MIT).
- Notch shape and Dynamic Island approach inspired by
  [pookify](https://github.com/eyadhammouda/pookify) (MIT).
- DeepSeek mark from [LobeIcons](https://github.com/lobehub/lobe-icons) (MIT); Chinese holiday
  dates from [holiday-cn](https://github.com/NateScarlet/holiday-cn) (MIT).
- "Claude" and the spark are trademarks of Anthropic, PBC, used nominatively.
- "Codex" and the Codex logo are trademarks of OpenAI, used nominatively.
- "Antigravity" and the Antigravity logo are trademarks of Google LLC, used nominatively.

<div align="center">
<br/>

<a href="https://www.producthunt.com/products/mac-claude-notch-usage-tracker?embed=true&utm_source=badge-featured&utm_medium=badge&utm_campaign=badge-mac-claude-notch-usage-companion" target="_blank" rel="noopener noreferrer"><img src="https://api.producthunt.com/widgets/embed-image/v1/featured.svg?post_id=1194655&theme=light" alt="Claude Notch on Product Hunt" width="250" height="54" /></a><br/>
<sub>The original Claude Notch on Product Hunt</sub>

MIT licensed. See [LICENSE](LICENSE). Built with [Claude Code](https://claude.com/claude-code).

</div>
