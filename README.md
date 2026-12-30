# Daily Briefing for Mac

A fast, native macOS app that brings your **Apple Calendar**, **Reminders**, and **Apple Mail** into one calm window—with optional, 100% local AI powered by [oMLX](https://github.com/jundot/omlx) on Apple Silicon.

> **Zero cloud servers · Zero accounts · Zero third-party dependencies · Read-safe Mail access**

![Daily Briefing animated walkthrough](docs/demo.gif)

---

## Highlights

- **Schedule & Focus Time** — 7-day strip, month popover, live meeting countdowns, active-meeting progress bar, overlap warnings, one-click **Join** (Teams, Zoom, Google Meet, Webex), opt-in calendar colours, and automatic detection of open time for focused work (called **Research** in the app), respecting your working hours and the gaps you want around meetings.
- **Unread Mail with Local AI Summaries** — Surfaces the newest 15 unread inbox emails without ever marking them as read. An on-device model (`Qwen3.5-4B-MLX-4bit` via oMLX) writes one-sentence summaries, flags emails that **May need a reply**, and detects attachments (metadata count only). Every AI summary is verified locally against numbers in the original email.
- **Ask Briefing (`⌘K`)** — Ask natural-language questions across your Calendar, Reminders, and unread mail. Free time, clashes, counts, next meetings, and due tasks are computed **deterministically without AI**; open-ended questions use your local model with numbered, clickable sources.
- **Meeting Prepare (`✧ Prepare`)** — Before a meeting, search past Inbox, Sent (and optionally Archive) correspondence with invitees, check when you last met in Calendar, and get a structured brief of **Previously agreed**, **Your outstanding commitments**, **Their outstanding commitments**, and **Unresolved questions**—quoted verbatim in the sender's own words, with one-click **Copy Markdown**, **Save**, or **＋ Task**.
- **Live Menu Bar Popover** — Keeps your next meeting (with Join & Prepare), next open focus time, overdue tasks, and reply counts one click away—without reading Mail while the window is closed.
- **Works Fully Offline Without AI** — If oMLX isn't running, emails display their cleaned opening lines (or cached summaries) and Ask continues answering deterministic schedule and task questions.

---

## Screenshots

*These pictures are drawn from the app’s own views with its fictional demo data (`./briefing --window-demo`). The AI summaries and answers in them are written as examples, so real ones will differ.*

| Light Mode | Dark Mode |
|---|---|
| ![Light Mode](docs/screenshot-light.png) | ![Dark Mode](docs/screenshot-dark.png) |

| Ask Briefing | Prepare for a Meeting |
|---|---|
| ![Ask Briefing](docs/screenshot-ask.png) | ![Prepare](docs/screenshot-prepare.png) |

### Live Menu Bar Popover

<p align="center">
  <img src="docs/screenshot-popover.png" alt="Live Menu Bar Popover" width="460" />
</p>

---

## Privacy & Security Design

Daily Briefing is designed around **minimal permissions** and **local-only execution**:

- **Localhost only:** Connects strictly to `http://127.0.0.1` (proxies disabled, redirects blocked, response sizes capped, no cookies, no telemetry).
- **Read-safe Mail scripts:** `Inbox.applescript` and `MailSearch.applescript` are compiled directly into the signed binary (`__TEXT` sections) under Apple's **Hardened Runtime** (`Entitlements.plist`), never modify Mail read flags, and verify pre/post read states—aborting if any flag changes.
- **Zero autonomous AI actions:** The local model has no tools and cannot edit Calendar, Reminders, or Mail. Every write happens only when you click.
- **Untrusted email handling:** Message IDs are never sent to the LLM; copied Markdown neutralizes embedded links/images; only strictly validated `message://`, `ical://`, and `x-apple-reminderkit://` links are opened.

See [Robustness/Robustness.md](Robustness/Robustness.md) for the full security and bug audit history (v3.0 → v3.2).

---

## Requirements

- **Apple Silicon Mac** running **macOS 14 or later**
- **Apple Command Line Tools** (`xcode-select --install` — full Xcode is not required)
- **Apple Mail** (for email features; Exchange / IMAP / iCloud accounts configured in Apple Mail work)
- **[oMLX](https://github.com/jundot/omlx)** *(optional, for local AI summaries, Ask, and Prepare)* with [`Qwen3.5-4B-MLX-4bit`](https://huggingface.co/mlx-community/Qwen3.5-4B-MLX-4bit) (and optionally [`LFM3-1.7B-MLX-oQ4e`](https://huggingface.co/UraionLabs/LFM3-1.7B-MLX-oQ4e) as backup)

---

## Quick Start

### 1. Build from source

```zsh
git clone https://github.com/menelaostX99/DailyBriefing.git DailyBriefing
cd DailyBriefing
/bin/zsh build.sh
```

`build.sh` compiles the Swift sources with Apple's `swiftc`, embeds the Mail scripts, signs `Daily Briefing.app` with Hardened Runtime, runs the built-in offline test suite (`20 offline checks` + `211 window checks`), and installs the app into `/Applications` (with a `./briefing` symlink for Terminal/Shortcuts).

### 2. Try it immediately with fictional demo data (no Calendar, Reminders or Mail access needed)

```zsh
./briefing --window-demo
```

If oMLX is running, macOS may ask about its key.

### 3. Optional: Connect local oMLX AI

1. Start **oMLX** on `127.0.0.1:8000` and create an inference sub-key in the local dashboard (`http://127.0.0.1:8000/admin`).
2. Store the key securely in your macOS login Keychain (prompting before any program accesses it):

   ```zsh
   security add-generic-password -a "$(id -un)" -s DailyBriefing-oMLX -T "" -w
   ```

3. Test with fictional messages only:

   ```zsh
   ./briefing --models
   ./briefing --probe-summaries
   ```

4. Open **Daily Briefing** from `/Applications` and configure working hours, calendars, reminder lists, and AI models anytime under **Settings (`⌘,`)**.

---

## Documentation

- [**Daily-Briefing-Guide.md**](Daily-Briefing-Guide.md) — Complete user manual, permissions breakdown, privacy details, Shortcuts integration, accuracy benchmarks, and troubleshooting.
- [**Robustness/Robustness.md**](Robustness/Robustness.md) — Security and robustness audit log (v3.0, v3.1, and v3.2 fixes).
- [**CLAUDE.md**](CLAUDE.md) — Setup instructions and privacy guardrails for AI coding agents working on this repository.

---

## Project Structure

```text
├── App.swift                  # App lifecycle, menus, window chrome, demo data & image renderer
├── Briefing.swift             # Data models, EventKit/Mail bridges, oMLX client & CLI modes
├── Window.swift               # Board state, summaries, reply tags, caching & offline checks
├── Interface.swift            # Main window SwiftUI views, design tokens & Morning Digest
├── Planner.swift              # Settings model, research-slot engine & Calendar/Reminders writes
├── Ask.swift                  # Ask Briefing deterministic query engine & verified AI answers
├── Prepare.swift              # Meeting Prepare workflow, Calendar history & commitment extraction
├── NewItem.swift              # New Event/Task panel, natural-language parser & email pre-fill
├── Keep.swift                 # Saved answers, search/pinning, task source links & Markdown export
├── Days.swift                 # Week strip, Month popover & lazy calendar loading
├── Live.swift                 # Shared EventKit actor, live change sync & embedded script runner
├── Settings.swift             # 4-tab in-app Settings window (Schedule, Research, AI, Calendars)
├── Popover.swift              # Live Menu Bar Popover & optional next-meeting ticker
├── Cleaning.swift             # Signature, disclaimer, banner & quoted-history cleaner
├── Inbox.applescript          # Read-only unread inbox reader (embedded into signed binary)
├── MailSearch.applescript     # Read-only Inbox/Sent/Archive search (embedded into signed binary)
├── Shortcuts-Mail.applescript # Optional standalone script for Apple Shortcuts users
├── Info.plist                 # Bundle metadata, usage descriptions & localhost ATS rule
├── Entitlements.plist         # Hardened Runtime entitlements (Apple Events & Calendars)
├── build.sh                   # Zero-dependency build, sign, test & install script
└── AppIcon.icns               # Application icon
```

---

## License

[MIT](LICENSE). You can use, change and build on this project, including commercially, as long as you keep the copyright and license notice.
