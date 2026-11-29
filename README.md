<div align="center">
  <img src="Resources/AppIcon.png" width="90" alt="Still botanical clock icon">
  <h1>Still</h1>
  <p>A tiny, quiet macOS focus timer.</p>
</div>

## Out of your way

A native SwiftUI + AppKit companion that sits lightly above your desktop.
**128 × 52 points** by default, with clear minutes and smaller,
softer seconds on a translucent surface. No accounts, analytics, or network requests.

- **Click to expand.** Choose 30, 45, or 60 minutes from the preset row, or choose
  **Open focus** below it. Use the pencil to edit all three presets in Preferences.
- **Focus start.** A brief rising chime and a sweep across the timer mark a new session.
  The chime follows **Timer and inactivity sounds**, and the sweep respects macOS Reduce Motion.
- **Open focus.** Choose **∞ Open focus** to count up from zero with your usual
  Focus shortcuts and reminders. Pause and continue whenever you like. Choose
  **Finish** to save your active time to history and your Markdown journal and
  reset the displayed clock to `00:00`.
- **Automatic stop.** While Still is running, a timed or open focus session ends
  quietly when your Mac goes to sleep or macOS reports no available network path.
  Still records the time you spent focusing, excluding pauses. An interruption before
  the first second leaves history empty for that session. Open the timer controls to
  see why it stopped. Start a new session when you're ready after waking or reconnecting.
  The network check listens for system events and sends no probes.
- **A little sense of time.** A fine sage progress line fills as the session elapses; it dims when paused.
- **Gentle motion.** The panel opens around the countdown, with a soft control reveal.
  Rapid reversals stay smooth, and macOS Reduce Motion is respected.
- **Quiet while you work.** Click the desktop or press Esc to collapse. Hovering
  does not open anything. Drag the digits to move the timer.
- **Adjustable.** Scale the compact timer from 80% to 300% (up to 384 × 156 points)
  and change background opacity in Preferences.
- **Follows your Mac.** System light/dark mode by default, with manual overrides.
- **Choose your atmosphere.** Eight coordinated palettes: Sage, Ocean, Lavender,
  Rose, Sand, Clay, Graphite, and Mint, each with light and dark versions.
- **Soften the edge.** Switch between frosted **Glass** and **Diffuse**, a translucent
  color wash that fades into the desktop. Digits stay sharp; Diffuse removes the native
  window shadow. Reduce Transparency uses a solid surface for readability.
- **Your sessions, in Markdown.** Pick an existing `.md` file or a new path. Still
  appends completed focus sessions, preserving your notes and avoiding duplicates.
- **Focus completion.** Reaching a deadline or choosing **Finish** plays your selected
  timer sound. The completion panel gives one soft pulse and stays visible until
  you dismiss it or start a break. Reduce Motion keeps the panel still.
- **macOS Focus.** In Preferences, enter the names of two Apple shortcuts to turn your
  system Focus on and off. Still runs the first when you start or resume a focus session.
  Opening Still or showing the timer leaves your current Focus alone. Finishing or
  resetting the session, switching to a break, or quitting Still runs the ending shortcut.
  If Still is force-quit during a session, a background helper runs the ending shortcut.
  Timed focus sends its ISO 8601 deadline to the start shortcut in a text file.
  Open focus and paused timers run the shortcut without a deadline.
  Both shortcuts are optional and stored on this Mac. In the ending shortcut, check the
  current Focus before turning it off so a different mode you selected stays active.
- **Choose your sounds.** In **Preferences → Alerts**, choose and preview separate sounds
  for timer endings and inactivity. Try a felt piano, kalimba, glass bell, or wood block,
  or keep Still's original sounds. Each **Preview** button works even with automatic sounds off.
- **Focus reminders.** Opening a listed app or website during focus shows **You need to focus.**
  Choose **1 min** or **5 min** to pause distraction reminders while the focus timer continues.
  When the time is up, Still checks your current app or website and reminds you if it is on
  your list. Leaving a listed destination clears its panel. **Dismiss for this visit** hides
  it until you leave and return.
- **Inactivity check-in.** After three minutes without Mac input during focus, Still
  plays your inactivity sound and shows **Still focusing?**. Each idle spell gets one
  audible reminder. Return to the keyboard or trackpad, acknowledge the panel, or snooze it.
  In **Preferences → Focus reminders**, choose Off, 1, 3, 5, or 10 minutes.
  The check uses elapsed input time on the Mac. Reading and thinking can also trigger it.
- **Bedtime reminder.** Set a daily stop-work window (00:00–08:00 by default). A visible,
  softly pulsing reminder returns after a 5-minute delay, even if the timer is hidden.
  You can write your own short message. A daily start notification is available when
  macOS notifications are allowed.
- **Keep Mac awake (no sleep).** Like `caffeinate`: stop your Mac from sleeping for 1, 2, 4, or 8 hours, your own
  duration, or until turned off — from the menu bar, the expanded timer, or Preferences.
  With **Also with the lid closed** on, Still asks for your administrator password once
  per session to set `pmset disablesleep`. A small watcher restores normal sleep when time is up,
  Still quits, or the battery drops below 10% while unplugged.
- **A little perspective.** An expanded-only thought, with a quiet button for the next one.
  Edit your own local collection; thoughts stay still until you choose another.
- **Reliable timing.** Timers restore on relaunch. Breaks keep their original deadlines
  across sleep. A manual reset discards the unfinished interval.

## Build and run

macOS 14+ and Swift 6 (Xcode or Command Line Tools). No third-party dependencies.

```sh
git clone https://github.com/onjas-6/still-pomodoro.git
cd still-pomodoro
./scripts/build.sh
open /Applications/Still.app
```

Open `Package.swift` in Xcode to develop. Run the bundled `.app` so macOS can identify
it for notifications. Builds are ad-hoc signed for local use and installed directly to
`/Applications/Still.app` (override with `STILL_INSTALL_PATH`), so no duplicate build
copy shows up in Launchpad or Spotlight. Public trusted binary
releases need Developer ID signing and notarization; set `CODE_SIGN_IDENTITY` to use
your own identity. `STILL_BUILD_PATH` optionally places build artifacts elsewhere.

## Use

1. Click the small timer, then choose a minute preset or **Open focus** to start.
2. Click it again to pause, continue, reset, start a break, or open preferences.
3. In Preferences, choose **System / Light / Dark**, timer size, and background opacity.
   **Theme color** changes the surface, digits, controls, and progress together;
   **Edges → Diffuse** removes the defined outline. Changes preview immediately.
   Type directly into the focus and break duration fields. **Start buttons** controls
   the three shortcuts; press Return or leave the field to save. Focus durations accept
   1–180 minutes. Changes apply to future sessions and preserve the active countdown.
4. Under **Markdown journal**, enter a path and click **Save path**, or choose a file.
   Use **Open Markdown** to see the actual record in your editor.
5. At the top of Preferences, **Bedtime reminder** lets you set the daily notification time,
   the end of the reminder window, and the reminder text.
   Times use your Mac's local clock; windows can cross midnight. The reminder remains
   visible while Still is running and the Mac is awake. **5 分钟后再提醒** delays it
   for 5 minutes. Turning off **Remind me at bedtime** disables the schedule.

6. Under **Focus reminders**, add apps with **Choose app…** or enter a website.
   Each site matches its exact hostname and its www address. Add work or mobile subdomains
   individually if desired. App reminders work immediately. For websites, choose
   **Allow access…** and enable Still under **Privacy & Security → Accessibility**.
   While a focus timer runs, Still reads the active web document in recognized browsers
   when macOS exposes its address. Pausing or starting a break stops observation.

   The starter list covers social feeds, short video, streaming, memes and gaming,
   including Reddit, TikTok, Bilibili, Xiaohongshu and the Steam Store. Each line in
   the bundled list names an exact host. For example, YouTube matches its main site
   and mobile site, while YouTube Studio stays available. Still loads your saved
   choices on subsequent launches. [Full website list](Resources/FocusWebsites.txt)

   The selection draws on public lists from
   [Focus Blocker](https://github.com/ibrahim0814/focus-blocker#default-blocked-sites),
   [Focus Nudge](https://github.com/cmc-rep/focus-nudge#how-a-page-is-judged-distracting)
   and [Focus Defender](https://github.com/XiaoEns/keep-attention).

After quitting Still, you can also set the path from a terminal:
`/Applications/Still.app/Contents/MacOS/Still --journal /path/to/focus-sessions.md`.

The menu-bar leaf can show or hide the timer, open history, or quit. Hidden timers
keep running. Quitting leaves an already-scheduled notification intact; a completed
session is reconciled on the next launch. The live focus chime follows Still’s sound
switch and the Mac’s output volume. Notifications delivered by macOS follow its Focus
and notification settings.

## Your data

The default journal destination is `~/Documents/Still-sessions.md`. You can place
it anywhere writable, including your own notes folder. Existing Markdown content is
preserved. Each entry includes a readable local timestamp, timezone, duration, and
an invisible session identifier for reliable synchronization.

A small recovery cache at `~/Library/Application Support/Still/state.json` keeps the
active timer, preferences, and sessions so a failed Markdown write does not lose your
work. Journal reads and writes run in the background, so a slow or unavailable notes
folder never pauses the timer or blocks the window. The app shows write errors and retries on launch or when the path is saved
again. Changing the journal path preserves existing contents and carries your session
history into the selected file. Keep hidden Still metadata comments if you edit the
journal, so the app can recognize entries and avoid duplicating them.

Edited distraction lists are saved in `~/Library/Application Support/Still/focus-reminders.json`.
The reminder compares the current app or website on-device. It does not save a usage log.

Window position lives in macOS app preferences. No data leaves your Mac through Still.
Any cloud synchronization is controlled by the folder you choose.

### Personal reminders

The expanded panel has room for a short thought. Use the arrow to advance; there is
no automatic carousel. The collapsed timer stays the same size.

Choose **Preferences → Inspiration → Edit phrases…** to open
`~/Library/Application Support/Still/inspiration.json` in TextEdit. Save your edits,
then reopen the timer controls to reload. An example collection is created on first edit:

```json
{
  "version": 1,
  "phrases": [
    { "id": "begin", "text": "Give the next small step your attention.", "source": "My notes" }
  ]
}
```

Use unique IDs and short text (up to 120 characters, at most 100 entries). `source`
is an optional short caption. Longer text can be shortened on screen; two brief lines
fit best. Invalid edits keep the last loaded collection and show a message in Preferences.
The app reads this single local file in the background. It does not scan your notes or
send them anywhere. The public repository contains only generic examples; your personal
collection and its sources belong outside the source checkout.

## Development

Run the local suite while using your Mac.

```sh
./scripts/test-local.sh
```

It checks the timer core, journal, inspiration and Focus shortcut worker, builds a
Release bundle in `build/Still.app`, then runs its model tests with temporary data.
It leaves your installed app and current focus session in place. GitHub Actions
also runs XCTest, exercises the real timer and reminder windows, and measures the
visible app on a hosted Mac. With full Xcode, you can also run `swift test` locally.

- `Sources/StillCore` — timer state machine, sessions, Markdown journal.
- `Sources/Still` — compact panel, controls, preferences, notifications, recovery cache.
- `scripts/generate-assets.swift` — reproducible original icon and alert sounds.

For an intentional visual check on a dedicated test desktop, pass
`--window-self-test --show-test-windows` to the built executable. The render benchmark
and interactive `--preview` require the same explicit opt-in. These checks can bring
windows to the foreground on that desktop.

Run `swift scripts/generate-assets.swift --alert-sounds` to regenerate the instrument sounds and focus-start chime.
Run it without arguments to regenerate all assets.

### Feature resource acceptance

Every feature needs a resource check before it ships. The macOS CI job runs the Release
benchmark on every push and pull request and uploads the per-scenario report as
`Still-resource-report`. Use the hosted runner for graphical measurements while working locally.

1. **Capture a baseline.** Record the starting commit before changing the feature.
   Use the paired workflow below to measure both revisions on one hosted Mac or run
   both on a dedicated test desktop. Keep the reports with the commit IDs, Mac model,
   macOS version and power source when available. Use the same settings and sample scenario.
   Run one benchmark at a time. For a new feature, compare with its closest existing
   workflow and compare idle before activation with idle after teardown.
2. **Exercise the feature.** Include its normal entry point, active use, and pause,
   close or completion. Exercise hidden operation when supported and reopen the feature
   to check for retained work. Add a scenario for any new execution path. Use a temporary journal to count
   writes or a controlled browser fixture to count accessibility queries. Include
   helper processes in the measurement when the change starts one.
3. **Inspect the cost.** Compare steady CPU as a percentage of one core, process memory
   footprint in MiB, and interrupt and package-idle wakeups per second. For new timers,
   observers, tasks or polling, verify when they start and stop. For background file or
   network access, verify what triggers requests and how often they repeat.
4. **Decide and report.** All budget checks and the feature's functional tests must pass.
   Repeat an unexpected increase on both builds under the same conditions. Treat an
   increase outside baseline run-to-run variation as a regression. Reduce avoidable work,
   then rerun. Include before/after numbers, the optimization considered and its outcome
   in the PR or completion note. Document the feature requirement and measured cost
   of any intentional increase. Budget changes require their own measurement and rationale.

For a same-machine comparison, open the **macOS** workflow in GitHub Actions, select
**Run workflow**, choose the candidate branch and enter the starting commit in
`baseline`. The workflow measures both builds in the same job and includes
`resource-report.tsv` and `resource-baseline.tsv` in the artifact.
For a manual run on a dedicated test desktop, use the following on each revision
with a distinct report filename.

```bash
STILL_INSTALL_PATH=build/Still.app ./scripts/build.sh release
set -o pipefail
./build/Still.app/Contents/MacOS/Still --render-self-test --show-test-windows | tee build/resources-before.tsv
```

The diagnostic records first display and first expansion separately, then samples the
warmed compact and expanded panels for timed and open-ended focus. It samples the
settled completion panel, active network observation, and idle after a simulated sleep.
It also exercises preferences and appearance changes. Each TSV row identifies the state, sample window,
measurements, applicable limit and result. Compare matching scenario and view rows. Footprint is sampled at the beginning and end of each
window. Settled CPU limits are 5% for idle or paused panels, 15% while the clock runs,
and 20% with preferences open. After warming preferences once, three more open/close
cycles may retain at most 8 MiB above the warmed, closed state. The interrupt-wakeup
ceiling is 30/s in warmed windows to catch continuous frame-rate work. First-use
wakeup rates are recorded separately for before/after comparison. An over-budget CPU
or wakeup sample triggers a second three-second measurement in the same state.
Two consecutive over-budget samples fail the check. Compare package-idle wakeups
on the same host. The clock self-test also checks the next scheduled wake for active seconds, bedtime, snooze, daylight saving transitions and
midnight. Profile live browser reads, shortcuts, journal writes and helper processes
with feature-specific fixtures.

## Design references

Still’s visual direction draws on [Things](https://culturedcode.com/things/blog/2025/09/things-for-os-26/)
for restrained glass, curvature, spacing, and tactile controls;
[Raycast Focus](https://www.raycast.com/core-features/focus) for a glanceable floating timer;
and [Session](https://www.stayinsession.com/) for a focused timer hierarchy.
Still keeps its own ivory, mineral green, and muted sage palette. The timer remains
one persistent view during expansion; the fine progress line stays secondary to the time.

## License

[MIT](LICENSE). Made by [Jason Hu](https://github.com/onjas-6).
