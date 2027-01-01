import AppKit
import SwiftUI

// The Settings window. Changes are saved as they are made, and none of them needs a rebuild.

enum SettingsTab:String,CaseIterable {
    case schedule="Schedule", research="Research", ai="Intelligence", style="Writing style", mail="Mail", calendars="Calendars"
    var icon:String { switch self { case .schedule: return "clock"; case .research: return "leaf"; case .ai: return "sparkle"; case .style: return "signature"; case .mail: return "envelope"; case .calendars: return "calendar" } }
}
@MainActor extension Board {
    // Looks at whatever the chosen page shows.
    func openTab(_ t:SettingsTab) {
        settingsTab=t
        if t == .style { needStyle() }
        if t == .ai { savedCount=demo ? 12 : readSaved(savedFile).count; modelText=prefs.cloudModel; otherModel = !cloudModels.contains{$0.id == prefs.cloudModel}; if prefs.provider == .local && (server == .unknown || server == .off) { testServer() }; if !demo { keySaved=cloud.vault.exists() } }
        if t == .calendars || t == .ai {
            if demo { origin=[Origin(id:"work",title:"Work",account:"Exchange",colour:RGB(r:0.15,g:0.42,b:0.93),tasks:false),Origin(id:"clients",title:"Clients",account:"Exchange",colour:RGB(r:0.60,g:0.40,b:0.88),tasks:false),Origin(id:"home",title:"Personal",account:"iCloud",colour:RGB(r:0.1,g:0.6,b:0.5),tasks:false),Origin(id:"list",title:"Reminders",account:"iCloud",colour:RGB(r:0.9,g:0.5,b:0.1),tasks:true)]; return }
            Task { origin=await origins() }
        }
    }
    func testServer() {
        if demo { server = .on([usualBackup,usualModel]); return }
        if server == .checking { return }
        server = .checking
        let p=port
        Task { let s=await checkServer(p); if port == p { server=s } else { server = .unknown; testServer() } }
    }
    func clearSaved() { if !demo { writeSaved([:],savedFile); writeDayFile(nil,dayFile) }; dayWritten=nil; dayDone=""; savedCount=0 }
    // Anything on its way to the old model is stopped.
    func chooseCloudModel(_ id:String) {
        if id.isEmpty { otherModel=true; return }
        guard let m=usableCloudModel(id) else { fail("The model was not changed",Problem("Use the full name from openrouter.ai, ending in :tee, such as \(usualCloudModel). Without :tee a model does not run on protected hardware.")); return }
        otherModel = !cloudModels.contains{$0.id == m}; modelText=m
        if m != prefs.cloudModel { prefs.cloudModel=m; cloudCheck = .unknown }
    }
    func hide(_ o:Origin,_ on:Bool) {
        if o.tasks { if on { prefs.excludedReminderListIDs.insert(o.id) } else { prefs.excludedReminderListIDs.remove(o.id) } }
        else { if on { prefs.excludedCalendarIDs.insert(o.id) } else { prefs.excludedCalendarIDs.remove(o.id) } }
    }
    func isHidden(_ o:Origin) -> Bool { (o.tasks ? prefs.excludedReminderListIDs : prefs.excludedCalendarIDs).contains(o.id) }
}
struct SettingsView:View {
    @ObservedObject var board:Board
    var height:CGFloat=620
    let days=[2,3,4,5,6,7,1]
    func times(_ from:Int,_ to:Int) -> [Int] { Array(stride(from:from,through:to,by:30)) }
    var body:some View {
        VStack(spacing:0) {
            HStack(spacing:6) {
                ForEach(SettingsTab.allCases,id:\.self) { t in
                    let on=board.settingsTab == t, c=t == .ai || t == .style ? Look.lavender : (t == .research ? Look.mint : Look.blue)
                    Button { board.openTab(t) } label: {
                        VStack(spacing:4) { Image(systemName:t.icon).font(.system(size:17)).frame(height:20); Text(t.rawValue).font(.system(size:12,weight:.medium)) }
                            .foregroundColor(on ? c : .secondary).frame(maxWidth:.infinity).padding(.vertical,8)
                            .background(RoundedRectangle(cornerRadius:9).fill(c.opacity(on ? 0.12 : 0))).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                }
            }.padding(.horizontal,16).padding(.vertical,10)
            Rule()
            Form {
                switch board.settingsTab {
                case .schedule: schedule
                case .research: research
                case .ai: ai
                case .style: StylePage(board:board)
                case .mail: mail
                case .calendars: calendars
                }
            }.formStyle(.grouped)
        }.frame(width:580,height:height)
    }
    @ViewBuilder var schedule:some View {
        Section("Working hours") {
            Picker("Start",selection:$board.prefs.workStart) { ForEach(times(300,840),id:\.self) { Text(clockText($0)).tag($0) } }
            Picker("End",selection:$board.prefs.workEnd) { ForEach(times(720,1410),id:\.self) { Text(clockText($0)).tag($0) } }
            if let s=hoursProblem(board.prefs) { Caution(text:s) }
            ForEach(days,id:\.self) { d in
                HStack {
                    Toggle(["Sunday","Monday","Tuesday","Wednesday","Thursday","Friday","Saturday"][d-1],isOn:Binding(get:{ !board.prefs.daysOff.contains(d) },set:{ if $0 { board.prefs.daysOff.remove(d) } else { board.prefs.daysOff.insert(d) } })).toggleStyle(.checkbox)
                    Spacer()
                    Picker("Earliest start",selection:Binding(get:{ board.prefs.lateStarts[d] ?? 0 },set:{ board.prefs.lateStarts[d]=$0 == 0 ? nil : $0 })) {
                        Text("Usual start").tag(0)
                        ForEach(times(330,900),id:\.self) { Text(clockText($0)).tag($0) }
                    }.labelsHidden().fixedSize().disabled(board.prefs.daysOff.contains(d))
                }
            }
        }
        Section("Window") {
            Toggle("Ignore all-day events",isOn:$board.prefs.ignoreAllDay)
            Toggle("Show “Today at a glance”",isOn:Binding(get:{ board.prefs.showMorningDigest },set:{ board.prefs.showMorningDigest=$0; if $0 { board.digestHidden=nil } }))
            Toggle("Describe my day in a short paragraph",isOn:$board.prefs.daySummary).disabled(!board.prefs.showMorningDigest)
        }
        Section {
            Toggle("Keep in the menu bar when the window is closed",isOn:$board.prefs.menuBar)
            Toggle("Show the next meeting in the menu bar",isOn:$board.prefs.showMenuBarTicker).disabled(!board.prefs.menuBar)
        } header: { Text("Menu bar") } footer: { note("With the next meeting shown, its title is visible to anyone who sees your screen, and Calendar and Reminders are also read while the window is closed. Mail is not.") }
    }
    @ViewBuilder var research:some View {
        Section("Sessions") {
            Picker("Shortest session",selection:$board.prefs.session) { ForEach([30,45,60,90,120,150,180],id:\.self) { Text(lengthText($0)).tag($0) } }
            Picker("Preferred time",selection:$board.prefs.period) { Text("Morning").tag(Period.morning); Text("Afternoon").tag(Period.afternoon); Text("Any").tag(Period.any) }
            Picker("Gap around meetings",selection:$board.prefs.buffer) { ForEach([0,5,10,15,20,30],id:\.self) { Text(lengthText($0)).tag($0) } }
        }
        Section("Teaching") {
            Picker("Gap before teaching",selection:$board.prefs.teachingBuffer) { ForEach([0,15,30,45,60,90],id:\.self) { Text(lengthText($0)).tag($0) } }
            TextField("Words that mean teaching",text:$board.prefs.teachingWords)
        }
        Section {
            Picker("Weekly goal",selection:Binding(get:{ board.prefs.weeklyResearchGoalMinutes },set:{ board.prefs.weeklyResearchGoalMinutes=$0; board.needGoal() })) { Text("Off").tag(0); ForEach([4,6,8,10,12],id:\.self) { Text("\($0) h").tag($0*60) } }
        } header: { Text("Goal") } footer: { note("With a goal, the green label shows how much “Research” is in your calendar from Monday to Sunday. Without one, it shows your open hours over seven days.") }
    }
    @ViewBuilder var ai:some View {
        Section {
            Picker("AI provider",selection:Binding(get:{ board.prefs.provider },set:{ board.prefs.provider=$0; board.openTab(.ai) })) {
                Text("oMLX · on this Mac").tag(Provider.local)
                Text("Apple Intelligence · on this Mac").tag(Provider.apple)
                Text("OpenRouter · in the cloud").tag(Provider.cloud)
            }.pickerStyle(.radioGroup)
            if board.prefs.provider == .cloud { Toggle("Local Only",isOn:$board.prefs.localOnly) }
        } footer: { note(board.prefs.provider != .cloud ? "Your text stays on this Mac." : "Local Only stops all cloud AI and uses oMLX instead. Text already sent cannot be called back.") }
        replySection
        switch board.prefs.provider { case .cloud: cloudPages; case .apple: applePage; case .local: omlx }
    }
    @ViewBuilder var replySection:some View {
        Section {
            Toggle("Suggest replies to unread emails",isOn:$board.prefs.replies)
            if board.prefs.replies {
                Toggle("Prepare them during a refresh",isOn:$board.prefs.replyAhead)
                if board.prefs.useCloud { Toggle("Also suggest a short thank-you where it fits",isOn:$board.prefs.replyThanks) }
            }
        } header: { Text("Suggested replies") } footer: { note("You check, copy and send every reply yourself. The app asks before it says yes or no for you. Drafts are kept only until you quit.") }
    }
    @ViewBuilder var cloudPages:some View {
        let p=board.prefs
        Section {
            HStack(spacing:8) {
                Circle().fill(board.keySaved ? Look.mint : Look.amber).frame(width:8,height:8)
                Text(board.keySaved ? "A key is saved in Keychain" : "No key saved")
                Spacer()
                if board.keySaved { Button("Remove") { board.removeCloudKey() } }
            }
            HStack {
                SecureField("API key",text:$board.keyText,prompt:Text("sk-or-…")).onSubmit { board.saveCloudKey() }
                Button(board.keySaved ? "Replace" : "Save") { board.saveCloudKey() }.disabled(board.keyText.isEmpty)
            }
            HStack(spacing:8) {
                let s=cloudStatus
                Circle().fill(s.1).frame(width:8,height:8)
                Text(s.0).foregroundColor(s.1).fixedSize(horizontal:false,vertical:true)
                Spacer()
                Button("Test connection") { board.testCloud() }.disabled(!board.keySaved || p.localOnly || board.cloudCheck == .checking)
            }
        } header: { Text("OpenRouter") } footer: {
            VStack(alignment:.leading,spacing:6) {
                note("Make a key just for Daily Briefing, with a $5 credit limit to start. The test sends one made-up sentence and nothing of yours.")
                Link("Get a key at OpenRouter",destination:URL(string:"https://openrouter.ai/settings/keys")!).font(.system(size:11.5))
            }
        }
        Section {
            Picker("Model",selection:Binding(get:{ board.otherModel ? "" : p.cloudModel },set:{ board.chooseCloudModel($0) })) {
                ForEach(cloudModels,id:\.id) { Text($0.name+" · "+$0.host).tag($0.id) }
                Text("Other…").tag("")
            }
            if board.otherModel {
                HStack {
                    TextField("Name at OpenRouter",text:$board.modelText,prompt:Text("company/model:tee")).onSubmit { board.chooseCloudModel(board.modelText) }
                    Button("Use") { board.chooseCloudModel(board.modelText) }.disabled(board.modelText.isEmpty || board.modelText == p.cloudModel)
                }
            }
            if p.replies && p.cloudReplies {
                Picker("Advanced model for replies",selection:$board.prefs.cloudAdvanced) { Text("Same model").tag(""); ForEach(cloudModels.filter{$0.id != p.cloudModel},id:\.id) { Text($0.name+" · "+$0.host).tag($0.id) } }
                if !p.cloudAdvanced.isEmpty && p.cloudAdvanced != p.cloudModel {
                    Toggle("Use it by itself for long or complicated emails",isOn:$board.prefs.cloudAutoAdvanced)
                    HStack { note(board.advancedNote.isEmpty ? "Otherwise it is used only when you press Use advanced. It can be slower and cost more." : board.advancedNote); Spacer(); Button("Test") { board.testAdvanced() }.disabled(!board.keySaved || p.localOnly) }
                }
            }
        } header: { Text("Model") } footer: { note("In use: \(p.cloudModel). Press Test connection after a change. Another model must end in :tee and be able to answer without reasoning first. Cohere screens requests and can decline an email, which then shows its first lines.") }
        Section {
            fact("Protected hardware","Required. The host cannot read your text.","The app")
            fact("Hosts","Only Cohere, Confidential AI or Tinfoil, with no fallback.","The app")
            fact("No storage, no training","Required, and checked daily against OpenRouter’s public list.","The app")
            fact("Your account settings",p.cloudConfirmed.isEmpty ? "Not confirmed yet" : "Confirmed by you. The app cannot check them.","You")
            VStack(alignment:.leading,spacing:7) {
                Text("Check these at OpenRouter, then confirm:").font(.system(size:12,weight:.medium))
                ForEach(["Safety Retention is set to “ZDR only”","Prompt logging and training are off","No model or provider is exempt from these rules","“Verified ZDR only” is off, because it can block these hosts"],id:\.self) { note("•  "+$0) }
                HStack(spacing:12) {
                    Link("Open privacy settings",destination:URL(string:"https://openrouter.ai/settings/privacy")!).font(.system(size:12))
                    Spacer()
                    Button(p.cloudConfirmed.isEmpty ? "I have checked these" : "Confirmed") { board.confirmCloud() }.disabled(!board.keySaved || !p.cloudConfirmed.isEmpty)
                }
            }
        } header: { Text("Privacy") } footer: { note("Daily Briefing sends your question and selected excerpts to OpenRouter. OpenRouter can read the request before encrypting it for the host’s protected hardware, and screens requests for child abuse material. The hosts promise to keep nothing, but no outside auditor has checked that. Mailbox passwords and sign-in tokens stay on your Mac.") }
        Section {
            Toggle("Summarise unread mail at each refresh",isOn:$board.prefs.cloudBriefing)
            Toggle("Write suggested replies",isOn:$board.prefs.cloudReplies).disabled(!p.replies)
            Toggle("Describe my day, when something is new",isOn:$board.prefs.cloudDay)
            Toggle("Answer in Ask and Prepare",isOn:$board.prefs.cloudQuestions)
        } header: { Text("Use the cloud for") } footer: { note("Free time, overlaps and counts are always worked out on this Mac.") }
        Section {
            if board.accounts.isEmpty { note("Mail accounts appear here after a refresh with Mail open.") }
            ForEach(board.accounts) { a in allow(\.cloudAccounts,a.id,a.name,"Mail",nil) }
            ForEach(board.origin.filter{!$0.tasks}) { o in allow(\.cloudCalendars,o.id,o.title,"Calendar · "+o.account,o.colour) }
            ForEach(board.origin.filter{$0.tasks}) { o in allow(\.cloudLists,o.id,o.title,"Reminders · "+o.account,o.colour) }
        } header: { Text("May be sent") } footer: {
            VStack(alignment:.leading,spacing:6) {
                Caution(text:"Leave work and university accounts off unless the organisation has approved this.")
                note("Anything with words such as “private” or “confidential” stays here, with its whole conversation. Other apps cannot see that a calendar event is marked private, so untick a calendar that has such events. Links, addresses, phone numbers, passcodes and attachments are never sent.")
            }
        }
        Section("The next request") { note(board.cloudNext) }
    }
    func fact(_ name:String,_ text:String,_ by:String) -> some View {
        HStack(alignment:.firstTextBaseline) {
            VStack(alignment:.leading,spacing:2) { Text(name); note(text) }
            Spacer()
            Text(by == "You" ? "Checked by you" : "Enforced by the app").font(.system(size:11)).foregroundColor(.secondary)
        }
    }
    func allow(_ k:WritableKeyPath<Prefs,Set<String>>,_ id:String,_ name:String,_ kind:String,_ colour:RGB?) -> some View {
        Toggle(isOn:Binding(get:{ board.cloudAllowed(k,id) },set:{ board.allowCloud(k,id,name,$0) })) {
            HStack(spacing:8) { Circle().fill(colour.map(readable) ?? .secondary).frame(width:9,height:9); Text(name); Text(kind).foregroundColor(.secondary) }
        }.toggleStyle(.checkbox)
    }
    var cloudStatus:(String,Color) {
        if board.prefs.localOnly { return ("Local Only is on",.secondary) }
        switch board.cloudCheck {
        case .unknown: return ("Not tested",.secondary)
        case .checking: return ("Testing…",.secondary)
        case .ok(let d): return ("Connected at "+fmt(d,"HH:mm")+". This tests the connection, not your account settings.",Look.mint)
        case .failed(let why): return (why,Look.amber)
        }
    }
    @ViewBuilder var applePage:some View {
        let why=apple.off()
        Section {
            HStack(spacing:8) {
                Circle().fill(why == nil ? Look.mint : Look.amber).frame(width:8,height:8)
                Text(why ?? "Ready").foregroundColor(why == nil ? Look.mint : Look.amber).fixedSize(horizontal:false,vertical:true)
                Spacer()
                if why != nil { Link("Open System Settings",destination:URL(string:"x-apple.systempreferences:com.apple.Siri-Settings.extension")!) }
            }
            savedRow
        } header: { Text("Apple Intelligence") } footer: {
            note("Uses the model built into macOS, with no key or download from this app. Apple’s cloud is never used. Its safety filter can decline an email, which then shows its first lines. macOS updates can change the model, and with it the results.")
        }
    }
    var savedRow:some View { HStack { Text("Saved summaries: \(board.savedCount)"); Spacer(); Button("Clear") { board.clearSaved() }.disabled(board.savedCount == 0 || board.busy) } }
    @ViewBuilder var omlx:some View {
        Section {
            HStack(spacing:8) {
                let s=status
                Circle().fill(s.1).frame(width:8,height:8)
                Text(s.0).foregroundColor(s.1).fixedSize(horizontal:false,vertical:true)
                Spacer()
                Button("Test connection") { board.testServer() }.disabled(board.server == .checking)
            }
            model("Main model",$board.prefs.mailModel,usualModel)
            model("Backup model",$board.prefs.backupModel,usualBackup)
            TextField("Port",value:Binding(get:{ board.prefs.port },set:{ if (1...65535).contains($0) && $0 != board.prefs.port { board.prefs.port=$0; board.server = .unknown } }),format:.number.grouping(.never))
            Toggle("Use the key in Keychain",isOn:$board.prefs.storedKey)
            Toggle("Use Apple Intelligence when oMLX is not running",isOn:$board.prefs.appleSpare)
            savedRow
        } header: { Text("oMLX on this Mac") } footer: {
            VStack(alignment:.leading,spacing:6) {
                if board.prefs.mailModel != usualModel { Caution(text:"Summaries, reply tags, Ask and Prepare were tested with \(usualModel) only. Another model may make more mistakes.") }
                note("Clearing means each listed email is summarised again at the next refresh.")
            }
        }
    }
    @ViewBuilder var mail:some View {
        Section {
            Picker("Unread emails from the last",selection:$board.prefs.mailDays) { ForEach(Array(Set([7,14,30,60,board.prefs.mailDays])).sorted(),id:\.self) { Text(plural($0,"day")).tag($0) } }
            Picker("Longest wait for Mail",selection:$board.prefs.mailTimeoutSeconds) { ForEach(Array(Set([30,45,60,90,120,board.prefs.mailTimeoutSeconds])).sorted(),id:\.self) { Text("\($0) seconds").tag($0) } }
            Toggle("Show how many files are attached",isOn:$board.prefs.showAttachmentBadges)
            Toggle("Include Archive in Prepare",isOn:$board.prefs.includeArchiveInPrepare)
        } header: { Text("Mail") } footer: { note("Attachments are only counted, never opened. Pictures in a signature may count too. Searching Archive can take much longer.") }
        Section { HStack { note("Changes apply at the next refresh."); Spacer(); Button("Refresh now") { board.refresh() }.disabled(board.busy) } }
    }
    @ViewBuilder var calendars:some View {
        Section { Toggle("Use calendar colours in the schedule",isOn:$board.prefs.useCalendarColors) }
        let c=board.origin.filter{!$0.tasks}, r=board.origin.filter{$0.tasks}
        Section {
            if c.isEmpty { note("No calendars to show. Check access in System Settings, Privacy & Security.") }
            ForEach(c) { row($0) }
        } header: { Text("Calendars") } footer: { note("An unticked calendar is left out everywhere in this app: the schedule, free time, overlaps and answers. So a time can look free when that calendar has an event.") }
        Section("Reminder lists") {
            if r.isEmpty { note("No lists to show. Check access in System Settings, Privacy & Security.") }
            ForEach(r) { row($0) }
        }
    }
    func row(_ o:Origin) -> some View {
        Toggle(isOn:Binding(get:{ !board.isHidden(o) },set:{ board.hide(o,!$0) })) {
            HStack(spacing:8) { Circle().fill(o.colour.map(readable) ?? .secondary).frame(width:9,height:9); Text(o.title); Text(o.account).foregroundColor(.secondary) }
        }.toggleStyle(.checkbox)
    }
    func note(_ s:String) -> some View { Text(s).font(.system(size:11.5)).foregroundColor(.secondary).fixedSize(horizontal:false,vertical:true) }
    var status:(String,Color) {
        switch board.server {
        case .unknown: return ("Not checked",.secondary)
        case .checking: return ("Checking…",.secondary)
        case .off: return ("Not running on port \(String(board.prefs.port))",Look.amber)
        case .refused(let why): return (why,Look.amber)
        case .on: return ("Connected on port \(String(board.prefs.port))",Look.mint)
        }
    }
    // A list when oMLX says which models it has, or a box to type in when it does not.
    @ViewBuilder func model(_ name:String,_ b:Binding<String>,_ usual:String) -> some View {
        if case .on(let have)=board.server, !have.isEmpty { Picker(name,selection:b) { ForEach(Array(Set(have+[b.wrappedValue])).sorted(),id:\.self) { Text($0+(have.contains($0) ? "" : " (not installed)")).tag($0) } } }
        else { TextField(name,text:Binding(get:{ b.wrappedValue },set:{ b.wrappedValue=$0.trimmingCharacters(in:.whitespaces) }),prompt:Text(usual)) }  // Left empty, the usual one is used from the next start.
    }
}
