import AppKit
import SwiftUI

// The Settings window. Changes are saved as they are made, and none of them needs a rebuild.

enum SettingsTab:String,CaseIterable {
    case schedule="Schedule", research="Research", ai="AI & Sources", calendars="Calendars"
    var icon:String { switch self { case .schedule: return "clock"; case .research: return "leaf"; case .ai: return "sparkle"; case .calendars: return "calendar" } }
}
@MainActor extension Board {
    // Looks at whatever the chosen page shows.
    func openTab(_ t:SettingsTab) {
        settingsTab=t
        if t == .ai { savedCount=demo ? 12 : readSaved(savedFile).count; if server == .unknown || server == .off { testServer() } }
        if t == .calendars {
            if demo { origin=[Origin(id:"work",title:"Work",account:"Exchange",colour:RGB(r:0.15,g:0.42,b:0.93),tasks:false),Origin(id:"teaching",title:"Teaching",account:"Exchange",colour:RGB(r:0.60,g:0.40,b:0.88),tasks:false),Origin(id:"home",title:"Personal",account:"iCloud",colour:RGB(r:0.1,g:0.6,b:0.5),tasks:false),Origin(id:"list",title:"Reminders",account:"iCloud",colour:RGB(r:0.9,g:0.5,b:0.1),tasks:true)]; return }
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
    func clearSaved() { if !demo { writeSaved([:],savedFile) }; savedCount=0 }
    func hide(_ o:Origin,_ on:Bool) {
        if o.tasks { if on { prefs.excludedReminderListIDs.insert(o.id) } else { prefs.excludedReminderListIDs.remove(o.id) } }
        else { if on { prefs.excludedCalendarIDs.insert(o.id) } else { prefs.excludedCalendarIDs.remove(o.id) } }
    }
    func isHidden(_ o:Origin) -> Bool { (o.tasks ? prefs.excludedReminderListIDs : prefs.excludedCalendarIDs).contains(o.id) }
}
struct SettingsView:View {
    @ObservedObject var board:Board
    let days=[2,3,4,5,6,7,1]
    func times(_ from:Int,_ to:Int) -> [Int] { Array(stride(from:from,through:to,by:30)) }
    var body:some View {
        VStack(spacing:0) {
            HStack(spacing:6) {
                ForEach(SettingsTab.allCases,id:\.self) { t in
                    let on=board.settingsTab == t, c=t == .ai ? Look.lavender : (t == .research ? Look.mint : Look.blue)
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
                case .calendars: calendars
                }
            }.formStyle(.grouped)
        }.frame(width:520,height:620)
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
            HStack { Text("Saved summaries: \(board.savedCount)"); Spacer(); Button("Clear") { board.clearSaved() }.disabled(board.savedCount == 0 || board.busy) }
        } header: { Text("oMLX on this Mac") } footer: {
            VStack(alignment:.leading,spacing:6) {
                if board.prefs.mailModel != usualModel { Caution(text:"Summaries, reply tags, Ask and Prepare were tested with \(usualModel) only. Another model may make more mistakes.") }
                note("Clearing means each listed email is summarised again at the next refresh.")
            }
        }
        Section {
            Picker("Unread emails from the last",selection:$board.prefs.mailDays) { ForEach(Array(Set([7,14,30,60,board.prefs.mailDays])).sorted(),id:\.self) { Text(plural($0,"day")).tag($0) } }
            Picker("Longest wait for Mail",selection:$board.prefs.mailTimeoutSeconds) { ForEach(Array(Set([30,45,60,90,120,board.prefs.mailTimeoutSeconds])).sorted(),id:\.self) { Text("\($0) seconds").tag($0) } }
            Toggle("Show how many files are attached",isOn:$board.prefs.showAttachmentBadges)
            Toggle("Include Archive in Prepare",isOn:$board.prefs.includeArchiveInPrepare)
        } header: { Text("Mail") } footer: { note("Attachments are only counted, never opened. Pictures in a signature may count too. Searching Archive can take much longer.") }
        Section { HStack { note("Changes to the model, port and mail apply at the next refresh."); Spacer(); Button("Refresh now") { board.refresh() }.disabled(board.busy) } }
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
