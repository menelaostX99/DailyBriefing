# Daily Briefing for Mac

A fast, native macOS app that brings your **Apple Calendar**, **Reminders**, and **Apple Mail** into one calm window—with optional local AI through [oMLX](https://github.com/jundot/omlx) or Apple Intelligence, or cloud AI through OpenRouter if you turn it on.

> **Local by default · No tracking · Zero third-party dependencies · Read-safe Mail access**

![Daily Briefing animated walkthrough](docs/demo.gif)

---

## Highlights

- **Schedule & Focus Time** — 7-day strip, month popover, live meeting countdowns, active-meeting progress bar, overlap warnings, one-click **Join** (Teams, Zoom, Google Meet, Webex), opt-in calendar colours, and automatic detection of open time for focused work (called **Research** in the app), respecting your working hours and the gaps you want around meetings.
- **Unread Mail with Local AI Summaries** — Surfaces the newest 15 unread inbox emails without ever marking them as read. An on-device model (`Qwen3.5-4B-MLX-4bit` via oMLX) writes one-sentence summaries, flags emails that **May need a reply**, and detects attachments (metadata count only). Every AI summary is verified locally against numbers in the original email.
- **Your day in one paragraph** — The AI describes what is left of today: events, due tasks, emails waiting for a reply and your best free time. The app supplies every fact and refuses text that adds or leaves out something. Without AI, the app writes a plainer version.
- **Ask Briefing (`⌘K`)** — Ask natural-language questions across your Calendar, Reminders, and unread mail. Free time, clashes, counts, next meetings, and due tasks are computed **deterministically without AI**; open-ended questions use your local model with numbered, clickable sources.
- **Meeting Prepare (`✧ Prepare`)** — Before a meeting, search past Inbox, Sent (and optionally Archive) correspondence with invitees, check when you last met in Calendar, and get a structured brief of **Previously agreed**, **Your outstanding commitments**, **Their outstanding commitments**, and **Unresolved questions**—quoted verbatim in the sender's own words, with one-click **Copy Markdown**, **Save**, or **＋ Task**.
- **Live Menu Bar Popover** — Keeps your next meeting (with Join & Prepare), next open focus time, overdue tasks, and reply counts one click away—without reading Mail while the window is closed.
- **Apple Intelligence** — On macOS 26 or later, use the model built into macOS instead of oMLX, or only when oMLX is not running. No key, no download, and nothing leaves your Mac. See the [guide](Daily-Briefing-Guide.md#use-apple-intelligence-instead-of-omlx).
- **Suggested Replies** — Optional, off at first. Decide with **Accept**, **Decline**, **Ask for clarification** or a few words of your own, then edit and copy a reply. Nothing is ever sent for you, and no yes or no is written before you choose. See the [guide](Daily-Briefing-Guide.md#suggested-replies).
- **My Writing Style** — Set your own style rules and sign-off. If you choose, the app also learns from your sent mail and from edits you save. What it learns is encrypted and stays on your Mac, unless you allow an example in the cloud.
- **Optional Cloud AI** — Use Qwen4 35B A3B or another model on OpenRouter instead of oMLX, chosen in Settings, only for the accounts, calendars and lists you tick. Requests go only to protected hardware at hosts that promise to store nothing, and **Local Only** stops them at any time. See the [guide](Daily-Briefing-Guide.md#use-openrouter-instead-of-omlx).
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

### Suggested Reply

<p align="center">
  <img src="docs/screenshot-reply.png" alt="Suggested reply under an email" width="820" />
</p>

### Live Menu Bar Popover

<p align="center">
  <img src="docs/screenshot-popover.png" alt="Live Menu Bar Popover" width="460" />
</p>

---

## Privacy & Security Design

Daily Briefing is designed around **minimal permissions** and **local execution by default**:

- **Local unless you choose otherwise:** Connects only to `http://127.0.0.1`, and to `https://openrouter.ai` if you turn on cloud AI (local proxies disabled, redirects blocked, response sizes capped, no cookies, no telemetry).
- **Read-safe Mail scripts:** `Inbox.applescript`, `MailSearch.applescript` and `SentMail.applescript` are compiled directly into the signed binary (`__TEXT` sections) under Apple's **Hardened Runtime** (`Entitlements.plist`) and never modify Mail read flags. The unread list stops if a read flag changes. Sent mail is read for writing style only when you press a button.
- **Zero autonomous AI actions:** The model has no tools and cannot edit Calendar, Reminders, or Mail. Every write happens only when you click.
- **Checked replies:** Drafts with invented numbers, days, links or reasons, or claims that something was sent, attached or checked, are refused. Emails that look sensitive stay off the cloud. These checks go by words, so they can miss something.
- **Untrusted email handling:** Message IDs are never sent to the LLM; copied Markdown neutralizes embedded links/images; only strictly validated `message://`, `ical://`, and `x-apple-reminderkit://` links are opened.

See [Robustness/Robustness.md](Robustness/Robustness.md) for the security and bug review history.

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

`build.sh` compiles the Swift sources with Apple's `swiftc`, embeds the Mail scripts, signs `Daily Briefing.app` with Hardened Runtime, runs the built-in offline test suite (`20 offline checks` + `364 window checks`), and installs the app into `/Applications` (with a `./briefing` symlink for Terminal/Shortcuts).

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
- [**Robustness/Robustness.md**](Robustness/Robustness.md) — Security and robustness review log: what was found and how it was fixed.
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
├── Reply.swift, Replies.swift # Suggested replies: wording, checks & the reply box
├── Voice.swift, Learn.swift   # Writing profile, and optional encrypted local learning
├── ReplyTests.swift           # Offline checks for replies & writing style
├── SentMail.applescript       # Read-only sent mail reader, run only on request
├── Cloud.swift                # Optional OpenRouter connection, source filters, key & Local Only
├── Apple.swift                # Optional Apple Intelligence connection, on this Mac only
├── Today.swift                # The paragraph that describes the day, and its checks
├── Settings.swift             # Settings window (Schedule, Research, Intelligence, Writing style, Mail, Calendars)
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
