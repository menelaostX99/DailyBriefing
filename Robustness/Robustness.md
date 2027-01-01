# Robustness review of Daily Briefing

**Reviewed:** version 3.0, 30 December 2026  
**Fixed in:** version 3.1  
**Reviewed by:** Claude Code, from the source and with fictional data. This was not a professional penetration test, and not every line of layout code was read.

## Summary

- Nothing found could be exploited just by sending an email or a calendar invitation.
- 13 problems were found: 4 about security and 9 bugs. Eleven are fixed. Two security problems, S3 and S4, can only be reduced.
- Version 3.1 passes 20 offline checks and 199 window checks. Ten of these are new and cover problems listed here.
- **Still to confirm on the real Mac:** that Calendar, Reminders, Mail and the oMLX key work with the new protection. See [What to check](#what-to-check).

## Security

| ID | Risk | Problem | Status |
|---|---|---|---|
| S1 | Medium | Other programs could run code inside the app | Fixed |
| S2 | Medium | The Mail scripts inside the app could be swapped | Fixed |
| S3 | Low | The oMLX key could reach another program | Reduced |
| S4 | Low | Emails could affect copied text, or mislead the AI | Copying fixed, AI risk remains |

### S1. Other programs could run code inside the app

- **Problem:** the app was built without Apple's hardened runtime. Malware already on the Mac could load code into it and try to use its access to Calendar, Reminders and Mail. In a test, harmless code ran inside a copy of 3.0.
- **Fix:** `build.sh` now turns on the hardened runtime. `Entitlements.plist` lists only two exceptions: controlling Mail, and calendar access.
- **Result:** the same test on 3.1 no longer runs the extra code.

### S2. The Mail scripts inside the app could be swapped

- **Problem:** `Inbox.applescript` and `MailSearch.applescript` are ordinary files inside the app. A program running under your account could have edited them, and the app would have run the edited script with its permission to use Mail. The app also trusted the name it was started with to find those files.
- **Fix:** before each read of Mail, the app checks its own signature, which covers the scripts. It now asks macOS where it is, not the name it was started with.
- **Result:** in a test, changing a script was noticed even while the app was running. The check takes about 5 ms.
- **Replaced in 3.2:** the scripts are now part of the program itself, so this check and its “quit and open it again” message are gone. See S5 below.

### S3. The oMLX key could reach another program

- **Problem:** the key was sent to whatever answered on oMLX's port. The original setup command also let macOS's `security` tool read the key without asking, so any program could use that tool to get it.
- **Fix:** the key is sent only if the server answers like oMLX. The setup command now includes `-T ""`, so every program has to ask first.
- **What remains:** a program that deliberately imitates oMLX could still receive the key. A key stored with the old command keeps the old rule until you store it again. Use a sub-key that only works for oMLX.

### S4. Emails could affect copied text, or mislead the AI

- **Problem:** **Copy Markdown** kept links and pictures quoted from an email. Pasted into an app that loads web pictures, this could tell the sender that you had done so.
- **Fix:** everything except the source numbers is now made harmless.
- **What remains:** an email can still try to trick the AI into a misleading summary or answer. The AI has no tools and cannot act, but no wording prevents this fully. Open the original email before acting.

## Bugs

| ID | Problem | Fix |
|---|---|---|
| B1 | **Ask could say you were free on a day it had not read.** It read 30 days back and 60 ahead, but answered about any date. It could also say you had nothing on, or no tasks due, when Calendar or Reminders could not be read. | It reads the days you name. If it cannot, it says so. |
| B2 | After travelling to another time zone, the app kept the old times until it was reopened. | It follows the Mac and reads everything again. Mail is read only if the window is open. |
| B3 | A very large number in Ask, such as "the next 99999999999999999999 days", closed the app. | Periods stop at a year. |
| B4 | "1 events overlap" could appear after one of two overlapping meetings had finished. | Only overlaps that still matter are counted. |
| B5 | If your default calendar was hidden in Settings, reserved time did not appear and could be booked twice. | The app tells you before you reserve, and refuses to reserve the same time twice. |
| B6 | Moving an overdue task replaced its alerts with a single one at the due time. | Alerts keep their distance from the due time, such as an hour before. Those already in the past are dropped, but a timed task keeps at least one. Moving to a day without a time, or removing the date, still removes alerts from a timed task. |
| B7 | Esc threw away what you had typed in the New form, and so could ⌘N or opening another form. | It asks first, and **＋ New** brings back an unfinished form. **Cancel** still discards without asking. |
| B8 | The window froze while macOS asked for permission to use the oMLX key. | The app waits in the background. |
| B9 | If Mail reported a changed read state, saved summaries were deleted for no reason. | They are kept. |

S2, B1, B8 and B9 were found while fixing the others, so they were not in the first list. B8 and B9 have no automatic check of their own.

## What held up

| Test | Result |
|---|---|
| Fake meeting links, such as `zoom.us.evil.example` | Rejected |
| Unsafe link types, such as `file:` and `javascript:` | Rejected |
| A server that redirects the app elsewhere | Refused, and the key was not passed on |
| 20,000 scrambled AI replies and mail results | No crash |
| Emails written to slow the app down | At most 0.06 seconds |
| Threading conflicts during the built-in checks | None found |
| Addresses in the code | Connects only to `127.0.0.1` |
| Saved summaries and answers | Set to be readable only by your Mac account |

## Limits that remain

- Malware running under your account can still do a lot, such as reading files you can read. The app cannot prevent that.
- Saved summaries and answers are not separately encrypted. Keep FileVault on.
- The app is signed only on this Mac, not by a registered developer. Build it yourself, and do not run a copy from someone else.
- Adding, moving and ticking off real events and tasks was not tested automatically, because the checks never change real data.

## What to check

1. Open the app and allow access if macOS asks. Calendar, tasks, emails and AI summaries should all appear. If one is missing, look under **System Settings → Privacy & Security**.
2. Refresh, and check that unread emails stay unread.
3. Move an overdue test task that has an alert, and check the alert in Reminders.
4. Ask whether you are free on a date more than two months away when you have an event.

**Optional, for S3:** delete `DailyBriefing-oMLX` in **Keychain Access**, then store the key again in your own Terminal window. The command asks for the key without showing it.

```zsh
security add-generic-password -a "$(id -un)" -s DailyBriefing-oMLX -T "" -w
```


---

# Follow-up review of Daily Briefing (v3.1)

**Reviewed:** version 3.1, 30 December 2026  
**Status:** Fixed in version 3.2, except for one part of S9  
**Reviewed by:** Gemini, from a full line-by-line source audit of v3.1 (no live data accessed and no app files modified).

## Summary

- 14 additional issues were found beyond the v3.0 review: 5 security/privacy hardening gaps (`S5`–`S9`) and 9 functional/logic bugs (`B10`–`B18`).
- None are remotely exploitable without user interaction, though `B10` and `B11` can silently drop recent emails or time out early during `Prepare`, and `S5`–`S9` close meaningful local/parsing hardening gaps left after `S2`–`S4`.

## What was done in version 3.2

Claude Code checked each point against the source before changing anything. All 14 were real, but a few were narrower than described, as noted below. The sections after this one are Gemini’s original text, with only the status changed.

| ID | Fix |
|---|---|
| S5 | Both Mail scripts are now built into the signed program and passed to macOS directly. There is no script file left to swap, and no gap between checking and using it. |
| S6 | Names and addresses are sent together with the script, not as program arguments. In a test, other programs saw only `osascript -`. |
| S7 | `!` and web addresses in copied text are now made harmless too. `![1]` could not load a picture by itself, because the address it needs was already blocked. |
| S8 | Only links in the exact form the app writes are opened. Meeting links with a password or an unusual port are refused, and Teams and Webex links must have a known form. |
| S9 | The key and port stay fixed for a whole run, so a change in Settings cannot redirect it. Replies over 2 MB are refused. **What remains:** a program that deliberately imitates oMLX could still receive the key. |
| B10 | Emails are sorted newest first before any are read, and the limit of 60 applies to everyone chosen together. One busy person can no longer hide a newer email from another. |
| B11 | Mail now gets the same time as the whole search: 3 minutes, or 5 with Archive. The old 90 seconds applied to each command, not to the whole search. |
| B12 | The week strip and the month use the same rule as the schedule. |
| B13 | Counts and lists are worked out without AI when one source is chosen, and use only that source. |
| B14 | Summaries by the previous model are kept until the new model has answered. |
| B15 | The app moves to the new day only once Calendar has been read. Trips that span two months stay visible if a month cannot be read. |
| B16 | The model box can be emptied. Settings warns about hours that leave no free time. Events can end after midnight, if they last 12 hours at most. Changed choices count as unsaved once the form has a title. |
| B17 | Cancel also stops the calendar search. Follow-ups check the model first, show progress, and reuse the result for the next question. |
| B18 | All fixed. “All Mail” inside “[Gmail]” was already found, so only “Archives” was added. An event marked as free now never counts as an overlap. |

**How it was checked**

- 20 offline checks and 211 window checks pass, 12 of them new. No threading conflicts were found.
- The Mail search was run against a pretend mailbox, not real mail.
- A pretend server confirmed the port, the size limit and that the key is not sent to other programs.
- Parts of S9, B16, B17 and B18 were checked only by reading the code: the follow-up progress, Cancel and closing Settings.

**Still to check on the real Mac**

1. AI summaries still appear after a refresh.
2. Prepare finds the newest emails with someone, and unread emails stay unread.
3. With **Calendar** chosen in Ask, “How many meetings do I have this week?” gives the right number.

## Additional Security & Privacy Issues

| ID | Risk | Problem | Status |
|---|---|---|---|
| S5 | Medium | TOCTOU window & non-bundle bypass in `intact()` script verification (follow-up to S2) | Fixed in 3.2 |
| S6 | Low–Medium | Contact names and email addresses visible in process arguments (`argv`) during `Prepare` | Fixed in 3.2 |
| S7 | Low–Medium | Residual Markdown image/autolink escaping gaps in `Copy Markdown` (follow-up to S4) | Fixed in 3.2 |
| S8 | Low–Medium | Over-permissive prefix/path checks in `safeLink()` and `meetingURL()` | Fixed in 3.2 |
| S9 | Low | Port-switch key race and unbounded HTTP response buffering (follow-up to S3) | Fixed in 3.2. A program imitating oMLX remains a risk |

### S5. TOCTOU window & non-bundle bypass in `intact()` (`Live.swift`, `Briefing.swift`, `Prepare.swift`)

- **Where:** `Live.swift:60-96`, `Briefing.swift:19-21`, `Briefing.swift:125-135`, `Prepare.swift:48-58`.
- **Problem:** `checkIntact()` verifies the app bundle signature on disk, then `ScriptRun.run()` launches `/usr/bin/osascript <script.path>`. Separating check and use leaves a TOCTOU window where another process under the user account could replace the script after verification. In addition, `intact()` returns `true` unconditionally when `root.lastPathComponent != "Resources"`, and `_NSGetExecutablePath` in `Briefing.swift` still falls back to `CommandLine.arguments[0]` on failure.
- **Recommended fix:** Embed `Inbox.applescript` and `MailSearch.applescript` directly as Swift constants (or verify their SHA-256 digests in memory against compile-time hashes) and pass the verified script to `/usr/bin/osascript -` over `stdin`. This eliminates the TOCTOU race, removes the non-bundle bypass, and removes S2's side effect where updating the app while running breaks Mail reads.

### S6. Contact names & email addresses exposed in `argv` (`Prepare.swift`, `Live.swift`)

- **Where:** `Prepare.swift:55`, `Live.swift:83`.
- **Problem:** `Search.run()` passes `people` (names and email addresses) as command-line arguments to `/usr/bin/osascript`. Any local process on macOS can read process arguments via `ps aux` / `KERN_PROCARGS2` without elevated privileges for the entire duration of the search (up to several minutes).
- **Recommended fix:** Pass search terms via `stdin` (or a `0600` temporary file removed in `defer`) rather than process `argv`.

### S7. Residual Markdown escaping gaps in `Copy Markdown` (`Keep.swift`)

- **Where:** `Keep.swift:85-94`.
- **Problem:**
  1. In `line(_:)`, the citation unescape regex `\\\[(\d+(?:, ?\d+)*)\\\](?![(\[:])` lacks a negative lookbehind `(?<!\!)` (and `safe()` does not escape `!`). Quoted text containing `![1]` is turned back into an active Markdown image shortcut reference `![1]`.
  2. Bare URLs (`https://...`) in quoted text remain unescaped, so viewers with autolinking (Obsidian, Notion, GitHub, Bear) still turn them into clickable links.
  3. `$1.when` on line 92 is interpolated without calling `safe()`.
- **Recommended fix:** Add `(?<!\!)` to the citation unescape regex (or only unescape citations appended at the end of a line), escape `!` in `safe()`, pass `$1.when` through `safe()`, and defang bare `http://`/`https://` schemes inside quoted email text.

### S8. Over-permissive URL validation in `safeLink()` & `meetingURL()` (`Keep.swift`, `Window.swift`)

- **Where:** `Keep.swift:10-13`, `Window.swift:253-266`.
- **Problem:**
  1. `safeLink()` only checks `hasPrefix` (`ical://ekevent/`, `x-apple-reminderkit://REMCDReminder/`, `message://%3C`). A note from a shared Reminders list could contain extra query parameters (e.g., an `ical://ekevent/...` URL with a non-`show` `method=`) or path traversal and still be passed to `NSWorkspace.shared.open`.
  2. `meetingURL()` checks `u.user == nil`, but does not check `u.password == nil && u.port == nil`; uses `p.contains("/meetup-join/")` instead of `p.hasPrefix("/l/meetup-join/")`; and accepts any path (`p.count > 1`) on any `*.webex.com` subdomain.
- **Recommended fix:** Validate `safeLink()` strictly against the exact URL shapes produced by `calendarURL()`, `reminderURL()`, and `messageURL()`. Tighten `meetingURL()` to require `u.password == nil && u.port == nil` and anchored path prefixes.

### S9. Port-switch key race & unbounded HTTP response buffering (`Briefing.swift`, `Window.swift`, `Prepare.swift`)

- **Where:** `Briefing.swift:148-167`, `Window.swift:15-29`, `Window.swift:418-433`, `Prepare.swift:322-327`.
- **Problem:**
  1. `request()` reads global `port` (`config.now.port`) on each request. Changing the port in Settings while `addSummaries()` or `Prepare` is running immediately sends the Bearer token and email text to the new port without calling `serverRunning(newPort)` first. `Prepare.followUp()` also skips calling `ids(secret)` before `request()`.
  2. `serverRunning()` omits `urlCache = nil`, `httpShouldSetCookies = false`, and `timeoutIntervalForResource`, and neither `serverRunning()` nor `request()` bounds response body size (a misbehaving local listener on the port could cause excessive memory allocation).
- **Recommended fix:** Pin `let runPort = port` once per run and pass it explicitly into `serverRunning`, `ids`, and `request`; apply matching ephemeral session settings in `serverRunning()`; enforce a maximum response byte limit (e.g., 2 MB).

## Additional Bugs

| ID | Severity | Problem | Status |
|---|---|---|---|
| B10 | High | `MailSearch.applescript` does not sort newest-first before hitting `maxFound` (60) / `maxSent` (1,500), and shares the 60-email cap across multiple people | Fixed in 3.2 |
| B11 | High | `MailSearch.applescript` hardcodes a 90-second timeout, contradicting Swift's 180s / 300s `Prepare` timeouts | Fixed in 3.2 |
| B12 | Medium–High | Newly added all-day events (and 0-minute events) lose blue indicators in the 7-day strip and Month view | Fixed in 3.2 |
| B13 | Medium–High | `Ask` skips deterministic exact answers for `.count` and `.list` when filtered to a single source | Fixed in 3.2 |
| B14 | Medium | `addSummaries()` prunes/wipes `summaries.json` before checking whether oMLX is running | Fixed in 3.2 |
| B15 | Medium | `reloadAgenda()` advances `now` and calls `forgetMonths()` before `readAgenda` succeeds, and drops multi-day events in its failed-month fallback | Fixed in 3.2 |
| B16 | Medium | Settings & New form glitches: offline model `TextField` cannot be cleared, `workStart >= workEnd` allowed silently, overnight events break `To` picker, and `Draft.unsaved` ignores toggles | Fixed in 3.2 |
| B17 | Medium | `Prepare`: `lastMet` task is not cancelled by `stopPrepare()`, `followUp()` skips model check, and first-time outstanding follow-ups show no progress | Fixed in 3.2 |
| B18 | Low | Miscellaneous edge cases: `Ask.gather()` operator precedence, relative alarms left on undated reminders, `Ask.facts()` retry after permission grant, orphaned Settings window, free-event clash mismatch, missing demo guard in `MailLine`, and `Archives`/`All Mail` folder naming | Fixed in 3.2 |

### Details & Recommended Fixes

- **B10 (`MailSearch.applescript:55-163`):** Apple Mail's `every message of inbox whose ...` does not guarantee newest-first ordering. Stopping at `kept >= 60` (or `checked >= 1500` in Sent) can return the oldest emails and drop recent ones, while `Prepare` claims *"Based on the newest 20"*. Because `kept` is shared across `wanted`, one active correspondent can exhaust all 60 slots and return 0 emails for co-attendees. **Fix:** Sort by date descending before reading bodies (as `Inbox.applescript` does) and budget/merge across all `wanted` people.
- **B11 (`MailSearch.applescript:51` vs `Prepare.swift:55`):** `Prepare.swift` allows 180s (or 300s with Archive), but `MailSearch.applescript` hardcodes `with timeout of 90 seconds`, triggering `-1712` at 90s. **Fix:** Pass the timeout seconds as an argument (mirroring `Inbox.applescript`).
- **B12 (`NewItem.swift:139`, `Interface.swift:118`, `Days.swift:77`):** `save(_:)` creates all-day events with `startDate == endDate == startOfDay`. `dayLines()` includes `|| ($0.start == $0.end && $0.start >= day)`, but `DayButton` and `MonthView` only check `$0.end > day`, omitting the blue indicator for newly saved all-day events and 0-minute events. **Fix:** Use the same zero-duration check in `DayButton` and `MonthView`.
- **B13 (`Ask.swift:320`):** When a single source pill (`Calendar`, `Reminders`, or `Unread mail`) is active, `fits` excludes `.count` and `.list`, unnecessarily sending deterministic questions like *"How many meetings do I have this week?"* to the LLM (or failing offline). **Fix:** Allow `.count` when the question matches the selected source, and `.list` when `.calendar` is selected.
- **B14 (`Window.swift:397-413`):** Switching `Main model` in Settings while oMLX is closed and refreshing causes `addSummaries()` to prune `summaries.json` (whose keys hash `mailModel`) and delete cached summaries *before* checking `serverRunning`. **Fix:** Defer pruning `summaries.json` until oMLX is confirmed reachable (or only prune keys belonging to the current model when online).
- **B15 (`Live.swift:153-169`):** On day rollover, `reloadAgenda()` mutates `now` and runs `forgetMonths()` before `readAgenda(now)` succeeds; if EventKit returns `nil`, old events remain while `known(today+7)` reports `true`. In the failed-month fallback (line 161), `cal.isDate($0.start, equalTo: m, toGranularity: .month)` drops multi-day events that started in `m - 1`. **Fix:** Advance `now` / forget months only after `e != nil`, and preserve overlapping multi-day events via `$0.start < nextMonth && $0.end > m`.
- **B16 (`Settings.swift:59-60, 104, 157`, `NewItem.swift:211-216, 251`):**
  1. `SettingsView.model()` blocks empty strings (`if !t.isEmpty`), preventing users from clearing the offline model text field to type a new name.
  2. `workStart` can be set `>= workEnd` (or `lateStarts[d] >= workEnd`) with no warning, silently hiding all research gaps.
  3. `NewArea.end` forces the end time onto `start`'s calendar day, breaking overnight events (e.g., `23:30–00:30`).
  4. `Draft.unsaved` ignores `task`, `allDay`, `dated`, `timed`, `target`, `withAbout`, and `links`, so changing those toggles can still be discarded without prompting.
- **B17 (`Prepare.swift:269-273, 316-329`):** Store and cancel the `lastMet` `Task` inside `stopPrepare()` so cancelling does not keep `@Diary` busy scanning 180 days of Calendar. In `followUp()`, check `ids(secret)` before calling `request()`, and cache `prep?.brief` (with progress) if an outstanding follow-up triggers `brief()`.
- **B18 (Minor edge cases):**
  - `Ask.swift:143`: `w.to > addDays(today,1) || w.from >= today && !onlyMail` needs parentheses `(... || ...) && !onlyMail` due to `&&` precedence.
  - `Planner.swift:188`: `reschedule()` only strips `absoluteDate != nil` alarms, leaving relative `EKAlarm`s when a timed task is moved to undated.
  - `Ask.swift:337`: `facts()` returns early when `events == nil`, never retrying EventKit if permission was granted after launch.
  - `App.swift:127`: `windowWillClose` only closes `settings` when `item != nil`; with `menuBar == false`, closing the main window leaves Settings open and stops termination.
  - `NewItem.swift:211` vs `Planner.swift:96`: `NewItem.clashes` ignores `availability == .free`, whereas `dayLines()` marks them as clashes.
  - `Interface.swift:320`: `MailLine` reminder tick lacks `if !board.demo` before `NSWorkspace.shared.open(u)`.
  - `MailSearch.applescript:107`: Exchange/M365 often names the folder `"Archives"` (plural), and Gmail's `All Mail` can be nested under `[Gmail]` (and contains sent mail too).

## Suggested Offline Checks to Add for v3.2

- `markdownExport`: verify `![1]` inside quoted email text stays escaped and cannot emit an unescaped image shortcut reference.
- `safeLink` & `meetingURL`: reject `ical://ekevent/123?method=delete`, `https://zoom.us:8443/j/1`, and non-`/l/meetup-join/` Teams paths.
- `DayButton` / `MonthView` event-matching helper: verify 0-minute and equal-bound all-day events still produce a day indicator.
- `Ask` single-source `.count` / `.list`: verify exact deterministic answers run with `Calendar`, `Reminders`, and `Unread mail` filters selected.
- `reloadAgenda`: verify a failed midnight read (`readAgenda` returning `(nil, nil)`) does not falsely mark future days as `known`.
- `reschedule`: verify moving a timed task with a relative alarm to undated clears the relative alarm.

---

## Found while building version 3.4

| ID | Risk | Problem | Status |
|---|---|---|---|
| B19 | Medium | The app could wait for ever after a Mail script had finished, so a refresh or Prepare would hang | Fixed in 3.4 |

It happened once, in a test run with fictional data. macOS did not tell `waitUntilExit` in `Live.swift` that the script had ended. The app now uses a separate end signal and waits at most five seconds once the script’s output is complete. Afterwards the tests passed 13 times in a row, 12 of them run three at a time.

---

## Found while building version 3.7

| ID | Risk | Problem | Status |
|---|---|---|---|
| B20 | Medium | The new filter that keeps sensitive emails out of the cloud missed some about marks, such as one titled “My mark” | Fixed before release. The filter also covers more words now, but it can still miss an email |
| B21 | Low | An email cut off at a space was not recognised as incomplete, so a reply could have been based on part of it | Fixed before release |
| B22 | Low | **Build local profile** asked Mail to search a whole month of sent mail at once, which could time out and lose everything read so far | Changed in 3.7.2 to small steps that pass over a stuck email. Not yet confirmed on a large mailbox |

B20 and B21 were found by the built-in checks, with fictional emails. B22 was reported in use, and its cause is the likely one, not confirmed.
