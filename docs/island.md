# Island Window and Liquid Glass

How the notch island's window takes clicks and keyboard focus, which glass it draws in each state,
and how a manual refresh reports back. Data sources and security boundaries are in
[Provider Architecture](providers.md).

## Window and Clicks

- The panel is exactly the island's size (notch width plus a 28 pt ear on each side, 241 pt on a
  185 pt notch), centered on the notch, flush to the top of the screen, at status bar level + 2. A
  full-width strip broke the menu bar's own controls on macOS 26, so the panel never extends past
  the island.
- Clicks outside the island fall through because WindowServer routes clicks on zero-alpha pixels
  of a borderless non-opaque window to whatever lies below. `ignoresMouseEvents` is never set, not
  even to `false`: setting it turns the whole frame into a click catcher.
- The collapsed island draws no surface, so each ear paints `Color.black.opacity(0.005)` (alpha
  1/255 after quantization). Its pixels are then not zero-alpha and keep receiving clicks.
- Ear clicks are resolved in `NotchPanel.sendEvent` before dispatch: the left ear cycles providers,
  the right ear opens and closes the card. SwiftUI tap gestures on the trailing ear were dropped on
  macOS 26 in a non-activating panel hosting glass.

## Liquid Glass Needs the Key Window

macOS renders glass in its active form only in the key window. Reading the `glassBackground`
filter of the glass `CABackdropLayer` on macOS 27.2:

- Regular glass, window not key: blur opacities 0.4, 0.4 and 1, refraction opacity 0, outer
  refraction 0. This is the frosted look, with no lensing at the edge. Overriding `isKeyWindow`
  changes nothing; the window has to really be key.
- Regular glass, key window: blur opacities 0, 0 and 0.5, refraction opacity 0.6, outer refraction 16.
- Clear glass: blur radius 5.8 when not key, 0.75 when key, with the surface fill at alpha 0.
- `Glass.identity`: every blur, refraction and fill input is 0.

What the island does with that:

- Collapsed, the panel must not hold key status, or it would keep typing focus away from the
  frontmost app. Its glass could only ever be the frosted form, so the collapsed island uses
  `Glass.identity`: no surface, and its icons sit on the transparent menu bar like status items.
- A click on the right ear first grows the window to the open height and makes the panel key,
  then flips the state on the next run-loop turn inside the expand spring. Flipping the state
  first left the opening frames inside the 32 pt window, so the card appeared to pop out whole.
- Expanded, the panel accepts key status and calls `makeKey()`. It is a non-activating panel, so
  the frontmost app keeps the menu bar and only keyboard focus moves. The glass switches to its
  active form, and the change from `identity` to the chosen variant animates as one glass morph.
- On collapse the panel stops accepting key status and, once the collapse spring has settled
  (560 ms), calls `NSApp.deactivate()`, which returns key status to the frontmost app's window.
  Handing it back earlier would show the frosted form during the collapse.
- Losing key status (a click in another app, Cmd-Tab, an alert) closes the card. Esc closes it,
  ⌘R refreshes, and any other key closes it and hands focus back, so the next keystroke reaches
  the frontmost app. The card always opens on the provider page; a settings page left open stays
  on screen while the card closes, and is reset without animation before the next open.

## Appearance Variants

Chosen in the card's settings page (Look → Island).

- Glass (default): `Glass.clear` with a black gradient on top of it. The gradient is solid black
  across the neck, so the open island reads as the notch growing downward, then fades to a floor
  opacity at the bottom where the glass shows through. The Transparency slider sets that floor
  between 0.85 and 0.25 black (0.55 by default). Content uses the dark color scheme. This follows
  the clear-glass rule in the HIG (clear glass needs a dimming layer behind light content) and the
  notch island in Duoasa/QuotaView, which uses the same clear glass under a black gradient.
- Light: `Glass.regular`, following the system appearance. The HIG recommends the regular variant
  for text-heavy popovers, and it adapts its tone to what is behind it.
- Black: an opaque black surface that reads as a wider notch. It keeps the notch's concave top
  flare, which blends into the black hardware notch.
- The glass variants use the same outline without the flare: its walls run straight up 24 pt past
  the top of the screen, so no top edge, rim or flare is ever on screen. On light glass the flare
  showed as a ledge sticking out on both sides.
- Every change of the open height (another provider, the settings page, an account notice)
  animates with one spring. The window grows at once and shrinks only after the spring has settled
  (560 ms), so nothing is clipped mid-animation.
- Pages (each provider's content and the settings page) swap in one place, stacked on top of each
  other under the header: the outgoing page fades out in 0.12 s, the incoming one fades in over
  0.26 s after a 0.08 s delay while rising 6 pt. Laid out in the column instead, the outgoing page
  stayed visible below the incoming one for the length of the swap.
- Cards inside the card are translucent panes (12% white at 58% opacity in dark content) with a
  hairline highlight along the top edge. They are not glass themselves, so glass never stacks on
  glass.
- With Reduce Transparency on, the open card uses an opaque fill. The closed ears still draw no
  surface, because the system menu bar is solid then.

## Collapsed Icons on the Menu Bar

The menu bar picks white or black glyphs from the wallpaper, independently of the system
appearance (on the development Mac it reports `VibrantDark` while the system is Aqua). The only
public way to read that choice is a status item button's `effectiveAppearance`. Even a zero-length
status item takes 16 pt of menu bar (8 pt of padding on each side), and a hidden one reports the
default `VibrantLight`, so the island does not create one.

The closed icons therefore render in the dark color scheme (white template marks and the brighter
ring palette) with a 35% black shadow of radius 1.2, which stays legible on light and dark
wallpapers. With Reduce Transparency they follow the system appearance without the shadow.

The right ear shows two rings (`PillRings`): the provider's lead window as the outer ring, and
the tightest of the windows behind it in the same group as the inner ring (which windows those are
is in [Provider Architecture](providers.md)). For Claude that is the 5-hour window and whichever of
7-day and Fable has less left. A provider with one window shows one ring.

- Two rings are 18 pt across with 2.3 pt lines 1.1 pt apart; one ring is 16 pt with a 2.4 pt
  line.
- Each ring fills and colors itself from its own window, with the meter thresholds and *Meters
  show*. Fill and color both come from the whole percent the tooltip prints, so a digit never
  disagrees with its color. A spent week is a red inner ring beside a green session.
- A window with no reading yet draws a gray track only, and a provider with no limits gets one gray
  track. The tooltip and VoiceOver read every window of the group by name, including the ones the
  rings leave out.
- In the last minutes of a prompt cache, *Cache countdown in pill* swaps the rings for one amber
  ring of the lead window with a timer in it.

The Codex mark is drawn from shapes instead of the bundled image, so its parts can move
separately. It plays the two animations of the Codex app's new-chat icon, each a 12 s loop at 60
frames per second, and *Codex icon* on the settings page picks Spin, Hello or Random (the default,
which picks one of the two for every loop, so the mark changes between loops without a jump):

- The outline is the bundled mark's own geometry, six lobes of radius 6.105 (in its 24-unit box)
  centered on a circle of the same radius, stroked at 7.2% of the icon size so its outer edge
  matches the filled mark. Six lobes make every half turn end on the starting shape.
- Spin, the app's loader: the outline turns counter-clockwise half a turn every 3 s, eased with the
  curve (0.75, 0, 0.25, 1), so it sweeps and then nearly rests. The chevron stays still and the
  cursor blinks like a terminal cursor, on and off for 20 frames each.
- Hello: the outline turns a quarter at a time (about 86° over 165 frames, then a 4° nudge over 30),
  one full turn per loop. Four times per loop the prompt flickers through six symbol pairs for about
  0.7 s (each held 6 to 9 frames), such as `=<`, `|<`, `^|`, `</>` and `>=`, then returns to the
  blinking `>_`. The keyframes, easings and symbol placements are taken from the app's own
  animation and kept as data in `CodexMarkMotion`.
- A nearer limit runs the whole timeline faster, up to 2.2 times at the limit. At a limit, while
  paused or with Animate icon off, the mark rests with the cursor showing.

## Header and Settings

- The card header shows the provider name in the system serif (New York), the plan, and two round
  clear-glass buttons grouped in one `GlassEffectContainer`: refresh and settings. The buttons use
  interactive glass, so pressing them gets the system's own response, plus a slight scale.
- The gear swaps the card's content for a settings page: provider choice, the island look
  (variant, transparency, meter mode, cost or tokens for Claude and opencode-go, and the Claude or
  Codex icon for the provider on screen), behavior (rotation and the toggles), and the
  DeepSeek key, updates, repository and Quit. There is no right-click menu. Controls are the native
  segmented controls, switches and slider, tinted with the selected provider's accent (Claude coral
  for Claude). Every row has a fixed height, so the window height for the page is computed before
  it renders, and a test checks the rendered page against that height.

## Activity Chart

- The chart card shows either the last 7 days as bars (today highlighted, the peak day labelled)
  or a heatmap of the last 32 weeks. Clicking the card switches between them, and the choice is
  kept for every provider. Its header names the span and the source ("7 days · account", "32 weeks
  · local"), the total for that span, and the other span on a pill.
- The heatmap is a GitHub-style grid: one column per week, starting on the locale's first weekday,
  one 5 pt cell per day with 1.15 pt gaps, month names under the columns where a month starts, and
  today outlined. As many weeks as fit the card are drawn, 32 on a 185 pt notch. Days with use are
  shaded in four steps at the quartiles of the active days on screen; hovering a cell gives its
  date and amount.
- *Usage* on the settings page (Claude and opencode-go only) chooses cost or tokens. Tokens drop
  every money figure the card leads with: today, all-time and the chart. Session rows keep both.
  Codex and Antigravity always count tokens and DeepSeek always counts money.

## Refresh Feedback

- Each refresh state is its own view, switched with a spring and a fade, so no state inherits
  another's motion. Idle shows an arrow; while the fetch runs the arrow is replaced by the system
  mini spinner; afterwards a green check or an amber exclamation mark stays for 2.4 s. The plan
  label beside the title is replaced for the same time by a short result ("Updated", "Rate
  limited", "Offline", "Sign in", "Failed"); its tooltip and the button's tooltip give the full
  reason. The spinner shows for at least 650 ms so a fast fetch still reads as a refresh. While the
  card is closed, the ring pulses during a refresh.
- A refresh counts as successful only when the provider returns a reading stamped after the click
  (`fetchedAt` not earlier than the start). A cached or older reading is a failure, and the
  provider's `problem` becomes the reason.
- Between refreshes the arrow turns amber while the provider has a `problem` or its reading is
  older than 150 s. Its tooltip leads with the problem, or the age of the reading, and offers a
  retry. The numbers and the closed ring dim at the same time (to 50–72% opacity), except while a
  refresh is running, so a refresh never makes them flicker.
- Selecting a provider in that state (by the left icon or on the settings page) starts the same
  refresh, unforced: the spinner runs, a success ends quietly with the new numbers, and a failure
  shows its reason like a manual refresh. Rotation never starts one.
- Left of the refresh button sits the age of the reading on screen, from the snapshot's
  `fetchedAt`: "now" under a minute, then "4m ago", "2h ago", "1d ago", updated every 15 s. It
  turns amber when the numbers dim, its tooltip gives the clock time of the reading, and it is
  hidden while the provider has no reading.
- Connection state lives only on the refresh button. The one line under the cards is the
  provider's `notice`, a fact about the account (see
  [Refresh and Switching](providers.md#refresh-and-switching)), with an amber info icon.

## Checking the Look

`ImageRenderer` and other offscreen renders do not run the WindowServer glass pass, so they cannot
show glass at all: `cacheDisplay` draws a glass layer as its colored refraction map. Judge the
material only in the running app. To check it without screen capture, read the `glassBackground`
filter inputs from the hosting view's layer tree as above.

The README images come from `scripts/readme-shots.sh`. It runs the opt-in `ReadmeShots` tests,
which stage made-up snapshots (`AppModel.stageShowcase`, built with each provider's own mapper
where one exists) and render `IslandView` in an off-screen window, so nothing appears on the
desktop and no screen capture permission is needed. GIF frames are captured as fast as rendering
allows (about 15 frames per second during animations), stamped with their real time and timed by
ffmpeg. The provider chips and the Codex mark GIF need no live capture: they are drawn frame by
frame from `CodexMarkMotion` with `ImageRenderer`, at exactly 25 frames per second. Because of the missing glass pass these views render with `IslandRendering.snapshot`:

- the island's glass becomes the black gradient over a thin highlight along the edge;
- the header buttons get a translucent circle with a light rim;
- the system spinner, which an off-screen render cannot capture, becomes a drawn eight-spoke one.

Everything else, layout, text and motion included, is the app's own code. Settings controls draw in
their inactive look.
