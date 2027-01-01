# Daily Briefing: instructions for AI agents

Written for Claude Code. Any other AI agent should follow the same steps and rules.
Help the user set up this folder on their Mac. `Daily-Briefing-Guide.md` is the full reference.
`Briefing.swift` holds the data, model and text modes. `Window.swift` holds summaries, reply tags and the window's state.
`Planner.swift` holds saved settings, free time and changes to Calendar and Reminders. `Cleaning.swift` removes signatures and quoted history.
`Ask.swift` answers questions. Its model wording (`askPayload`) was tested with Qwen only, so retest before changing it.
`Prepare.swift` looks through earlier emails with someone. Its wordings (`labelPayload`, `settledPayload`, `agreedPayload`) were tested with Qwen only, so retest before changing them.
`Days.swift` moves between weeks and months. `NewItem.swift` adds events and tasks, only after the user presses Add.
`Live.swift` notices calendar changes, runs the Mail scripts and tests the oMLX connection. `Settings.swift` is the Settings window and `Popover.swift` the menu bar panel.
`Cloud.swift` is the optional OpenRouter connection. Everything sent to the cloud goes through `CloudLine.send`. The user chooses the model in Settings (`cloudModels`, or one typed there that ends in `:tee`). Do not change `cloudModels`, `usableCloudModel`, `cloudHosts`, the privacy fields in `cloudBody` or the filters
(`cloudMail`, `cloudLetters`, `cloudFacts`, `cloudText`) without the user's agreement, and keep their checks. Tests use `FakeCloud`, never a real key.
`Apple.swift` is the optional Apple Intelligence connection, on this Mac only. Its wordings (`appleReplyPayload`, and the line added in `appleMessages`) were tested with Apple's model on macOS 27.3, so retest before changing them. Never use Apple's cloud model (`PrivateCloudComputeLanguageModel`).
`Today.swift` writes the paragraph at the top. The app writes the facts and the AI only joins them (`dayPayload`). It was tested with Apple's model and Qwen, so retest with `./briefing --probe-day` (fictional days) before changing it, and keep the checks in `dayFault`. `since` decides when the AI is asked again: only for something new, changed or removed.
`Reply.swift`, `Replies.swift` and `Voice.swift` are suggested replies. Their wordings (`replyDraftPayload`, `writePayload`, `needPayload`) were tested with Qwen4 in the cloud and Apple's model, not with Qwen on oMLX, so retest with `./briefing --probe-replies` before changing them. Nothing is ever sent, and no yes or no is written before the user chooses. Keep `commits`, `draftFault`, `isSensitive` and `institutional` and their checks. A work or university account can be allowed in the cloud only after a clear warning (`cloudApproved`). Do not remove the warning or the choice.
`MyVoice.json` is the user's private writing profile. Never put it, `extension.md` or anything from them in the repository, the ZIP or a cloud request. `Learn.swift` is My Writing Style: sent mail is read only when the user presses Build.
`Keep.swift` makes tasks from answers and saves answers. `Inbox.applescript` reads unread email and `MailSearch.applescript` searches Inbox and Sent. `SentMail.applescript` reads sent mail for My Writing Style.
`Entitlements.plist` lists what the hardened app may ask for. `Robustness/Robustness.md` records the problems found in 3.0 and 3.1 and their fixes.
`build.sh` puts the three Mail scripts inside the program itself, so a change to any needs a rebuild.
`Interface.swift` is the design and `App.swift` the app. `build.sh` puts `Daily Briefing.app` in `/Applications`, and `briefing` in this folder is a link to it.
The reply tag wording (`replyPayload`) was tested with Qwen only. Do not change it or `mailModel` without retesting on new fictional emails.
Do one step at a time. Stop and explain if a result differs from what is expected.

## Privacy rules

- Do not run `./briefing --agenda`, `--headers`, `--previews`, `--safe`, `--live`, `--window` or `--window-safe`, or open `Daily Briefing.app`. Their output contains the user's real calendar,
  reminders or mail, and anything you run may be sent to your provider (Anthropic, for Claude Code). The user runs these in their own Terminal
  window and tells you only whether they passed, or gives the warning line.
- Do not run `Inbox.applescript`, `MailSearch.applescript` or `SentMail.applescript`, or press Prepare or Build local profile on real data. They read the user's mail.
- Do not ask for, read, print or store an API key, including the OpenRouter key. The user types it in Settings, Intelligence. Do not change their OpenRouter account. Do not read `~/.omlx/settings.json` or keychain secrets.
- Do not read `~/Library/Caches/local.dailybriefing.reader/`. It holds summaries of the user's real emails and the paragraph about their day.
- Do not read `~/Library/Application Support/local.dailybriefing.reader/`. It holds answers the user saved and what was learned about their writing, with content from real emails.
- Do not add, change or delete the user's reminders, calendar events or saved answers. Only the user does that, in the window. `--window-demo` never saves any.
- Do not reset privacy permissions, change read flags in Mail, or change oMLX settings.
- Ask before editing `Briefing.swift` or any AppleScript file.

## Steps you can do

1. Check `sw_vers`, `uname -m`, `xcode-select -p` and `swiftc --version`. Expect arm64 and macOS 14 or later.
   If the Command Line Tools are missing, ask the user to run `xcode-select --install`.
2. Run `/bin/zsh build.sh`. Expect "20 offline checks passed" and "364 window checks passed".
   This replaces the installed app. Rebuilding can bring back the macOS permission prompts, so avoid unnecessary rebuilds.
   To test a build without touching it, copy this folder elsewhere and set `BRIEFING_APPS` to another folder.
3. Run `codesign -dv briefing`. Expect identifier `local.dailybriefing.reader` Info.plist entries bound, and `runtime` in the flags.
4. Run `./briefing --demo`. Compare it with the example in the guide.
5. Run `curl -s http://127.0.0.1:8000/health`. If nothing answers, ask the user to open oMLX.
6. Once the user has stored the key (below), run `./briefing --models`. It must list `Qwen3.5-4B-MLX-4bit`
   (window summaries and reply tags) and `LFM3-1.7B-MLX-oQ4e` (backup summaries, `--probe` and `--live`).
7. Run `./briefing --probe` three times. It uses fictional emails only. Judge the answers against the
   guide's M01 to M04 table and tell the user honestly whether to use `--live` or stay on `--safe`.
   On 29 December 2026 LFM3-1.7B failed this test, so `--live` is not recommended with it.
8. Run `./briefing --probe-summaries` three times. It also uses fictional emails only. Check each summary
   against `summaryExamples` in `Window.swift`. M01, M02, M05, M07 and M08 should be tagged "May need a reply",
   M03 and M04 should not. This decides whether to recommend `--window`.
   `./briefing --probe-apple` does the same with Apple Intelligence and needs no key. Expect the same tags.
9. To check the layout, run `./briefing --demo-image <path>.png`, `--demo-image-dark <path>.png`
   or `--demo-image-narrow <path>.png`. `--demo-image-offline <path>.png` shows the page without oMLX and needs no key.
   Add `-find`, `-ask`, `-prepare`, `-month`, `-nextweek`, `-new`, `-kept`, `-fromanswer`, `-tomorrow`, `-open`, `-event`, `-email`, `-working`, `-waiting`, `-popover`, `-reply`, `-decision` or `-settings` (with `-research`, `-ai`, `-style`, `-mail` or `-calendars`; add `-cloud-tall` to `-ai` for the whole OpenRouter page, or `-apple` for Apple Intelligence) for other views, for example `--demo-image-offline-find`.
   `--window-demo` opens the real window with fictional entries.

## Steps for the user

1. In the oMLX dashboard, http://127.0.0.1:8000/admin, create a sub-key.
2. In their own Terminal window, not through you, store it with the command below. It asks for the key
   without showing it:

   security add-generic-password -a "$(id -un)" -s DailyBriefing-oMLX -T "" -w

3. Answer the macOS prompts for Keychain, Calendar, Reminders and Mail. Rebuilding can bring them back.
4. In their own Terminal window, run `./briefing --agenda` and compare it with Calendar.
5. Follow the guide's unread acceptance test with `--headers` and `--previews`, then try `--safe`.
   If Mail times out (-1712), suggest a longer wait under Settings, Mail.
6. Run `./briefing --window` and compare a few summaries with the original emails.
   They report only the status line, roughly how many reply tags were wrong or missing, any orange "No AI summary" reason and any warning line.
   To test reminders, they add one from an email and check its due date and link in Reminders.
7. Open Daily Briefing from Applications and allow access again, because macOS treats it separately from Terminal.
   They try Reserve, tick a task off and undo it, and check both in Calendar and Reminders.
8. They try the rest and report only what worked and roughly how many answers were wrong, never real email or event text:
   - Move to another week, open the month view, and go back with Today.
   - Add a test event and task with ＋ New, check them in Calendar and Reminders, and delete them there.
   - Ask "When can I fit in two hours of research this week?" and a question about an unread email.
   - Press Prepare on a meeting, starting with 7 days, and check that unread emails stay unread.
   - Click the menu bar icon and check the panel. Click an event for its details.
   - Move an overdue test task with Reschedule, and check it in Reminders.
   - Change a test event in Calendar while the window is open, and check that it updates by itself.
   - Turn on suggested replies, try Accept, Decline and an instruction, then Copy & Open in Mail, and check that nothing was sent.
   - Press ＋ Task and Save under an answer, open the task's links, and find the answer under Saved after reopening the app.
