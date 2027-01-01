import AppKit
import EventKit
import SwiftUI

// Settings, free time for research, and the only code that changes Calendar or ticks off a reminder.

// MARK: Settings

enum Period:String,Codable,CaseIterable { case morning, afternoon, any }
struct Prefs:Codable, Equatable {
    var workStart=9*60, workEnd=17*60  // Minutes after midnight.
    var session=90                        // The shortest gap worth offering for research, in minutes.
    var period=Period.morning
    var buffer=15, teachingBuffer=30      // Minutes kept clear around meetings, and before teaching.
    var teachingWords="lecture, seminar, tutorial, workshop, class"
    var daysOff:Set<Int>=[1,7]            // 1 is Sunday, 7 is Saturday.
    var lateStarts=[Int:Int]()            // Days that start later than usual, such as [4:570] for Wednesday at 09:30.
    var ignoreAllDay=true
    var menuBar=true
    // The local AI.
    var mailModel=usualModel, backupModel=usualBackup
    var port=usualPort
    var storedKey=true                    // False only if oMLX needs no key.
    // The cloud AI. Off until chosen, with nothing allowed to leave this Mac.
    var provider=Provider.local, localOnly=false
    var appleSpare=false                  // Apple's model steps in when oMLX is not running.
    var cloudBriefing=false, cloudQuestions=false, cloudDay=false
    var cloudAccounts:Set<String>=[], cloudCalendars:Set<String>=[], cloudLists:Set<String>=[]
    var cloudConfirmed=""                 // Belongs to one key and set of rules.
    var cloudModel=usualCloudModel, cloudAdvanced=""  // Empty means the same model for everything.
    var cloudReplies=false, cloudAutoAdvanced=false
    // Suggested replies. Off until chosen.
    var replies=false, replyAhead=true, replyThanks=true, signOff=true
    var voiceName:String?=nil, voiceRules:String?=nil  // Your changes to the supplied writing profile.
    var cloudApproved=Set<String>()       // University or work accounts you allowed after the clearer warning.
    var cloudExamples=Set<String>()       // Supplied examples that may be used in the cloud.
    var learnSent=false, learnEdits=false, learnMonths=12, learnAccounts=Set<String>()
    var contacts=[String:String]()        // The kind of contact you chose for a sender, under a fingerprint of the address.
    var useCloud:Bool { provider == .cloud && !localOnly }
    // Sources.
    var mailDays=30, mailTimeoutSeconds=45
    var excludedCalendarIDs:Set<String>=[], excludedReminderListIDs:Set<String>=[]
    var includeArchiveInPrepare=false
    // Display.
    var daySummary=true                   // The paragraph in "Today at a glance".
    var useCalendarColors=true, showMorningDigest=true, showAttachmentBadges=true, showMenuBarTicker=false
    var weeklyResearchGoalMinutes=0       // 0 shows open hours instead.
}
let prefsKey="settings"
// Saved values are laid over the defaults, so a setting added later does not reset the others.
func loadPrefs(_ d:UserDefaults = .standard) -> Prefs {
    guard let saved=d.data(forKey:prefsKey), let old=try? JSONSerialization.jsonObject(with:saved) as? [String:Any],
          let base=try? JSONEncoder().encode(Prefs()), var all=try? JSONSerialization.jsonObject(with:base) as? [String:Any] else { return Prefs() }
    all.merge(old){$1}
    guard var p=(try? JSONSerialization.data(withJSONObject:all)).flatMap({try? JSONDecoder().decode(Prefs.self,from:$0)}) else { return Prefs() }
    if !(1...65535).contains(p.port) { p.port=usualPort }
    p.mailDays=min(max(p.mailDays,1),365); p.mailTimeoutSeconds=min(max(p.mailTimeoutSeconds,15),120)
    if p.mailModel.isEmpty { p.mailModel=usualModel }
    if usableCloudModel(p.cloudModel) == nil { p.cloudModel=usualCloudModel }
    if !p.cloudAdvanced.isEmpty && usableCloudModel(p.cloudAdvanced) == nil { p.cloudAdvanced="" }
    if p.backupModel.isEmpty { p.backupModel=usualBackup }
    return p
}
func savePrefs(_ p:Prefs,_ d:UserDefaults = .standard) { if let x=try? JSONEncoder().encode(p) { d.set(x,forKey:prefsKey) } }
// Said in Settings when the chosen hours leave no time for research.
func hoursProblem(_ p:Prefs) -> String? {
    if p.workStart >= p.workEnd { return "The end must be after the start. Until then, no free time is shown." }
    let days=p.lateStarts.filter{$0.value >= p.workEnd && !p.daysOff.contains($0.key)}.keys.sorted().map{["Sunday","Monday","Tuesday","Wednesday","Thursday","Friday","Saturday"][$0-1]}
    return days.isEmpty ? nil : "No free time is shown on \(days.joined(separator:" or ")), because the earliest start is not before the end."
}
func clockText(_ minutes:Int) -> String { String(format:"%02d:%02d",minutes/60,minutes%60) }
func lengthText(_ m:Int) -> String {
    if m < 120 && m != 60 { return "\(m) min" }
    return "\(m/60) h"+(m%60 == 0 ? "" : " \(m%60) min")
}

// MARK: Free time

let sessionTitle="Research"
struct Slot:Identifiable, Equatable {
    let start, end:Date
    var id:Date { start }
    var minutes:Int { Int(end.timeIntervalSince(start)/60) }
}
func isTeaching(_ title:String,_ p:Prefs) -> Bool {
    let have=Set(title.lowercased().components(separatedBy:CharacterSet.alphanumerics.inverted))
    return p.teachingWords.lowercased().components(separatedBy:",").map{$0.trimmingCharacters(in:.whitespaces)}.contains{ !$0.isEmpty && (have.contains($0) || have.contains($0+"s")) }
}
func time(_ day:Date,_ minutes:Int) -> Date? { cal.date(bySettingHour:minutes/60,minute:minutes%60,second:0,of:day) }
// Gaps of at least `least` minutes in working hours, with buffers around everything marked busy.
func openSlots(_ day:Date,_ now:Date,_ events:[Event],_ p:Prefs,_ least:Int) -> [Slot] {
    let week=cal.component(.weekday,from:day)
    guard !p.daysOff.contains(week), let open=time(day,max(p.workStart,p.lateStarts[week] ?? 0)), let close=time(day,p.workEnd) else { return [] }
    let soon=Date(timeIntervalSinceReferenceDate:(now.timeIntervalSinceReferenceDate/900).rounded(.up)*900)
    var at=max(open,soon), out=[Slot]()
    let busy=events.filter{!$0.allDay && !$0.free && $0.end > $0.start}.map { e -> (Date,Date) in
        let own=e.title == sessionTitle
        let before=own ? 0 : (isTeaching(e.title,p) ? max(p.buffer,p.teachingBuffer) : p.buffer)
        return (e.start.addingTimeInterval(-Double(before)*60),e.end.addingTimeInterval(own ? 0 : Double(p.buffer)*60))
    }.sorted{$0.0 < $1.0}
    func add(_ end:Date) { if end.timeIntervalSince(at) >= Double(max(least,5))*60 { out.append(Slot(start:at,end:end)) } }
    for (a,b) in busy where b > at && a < close { add(min(a,close)); at=max(at,b) }
    add(close)
    return out
}
// One suggestion per gap over seven days. Those in the preferred part of the day come first.
func findTimes(_ minutes:Int,_ now:Date,_ events:[Event],_ p:Prefs) -> (best:[Slot],other:[Slot]) {
    var best=[Slot](), other=[Slot]()
    for i in 0..<7 {
        let day=addDays(cal.startOfDay(for:now),i)
        guard let noon=time(day,12*60) else { continue }
        for s in openSlots(day,now,events,p,minutes) {
            let length=Double(minutes)*60
            let start=p.period == .afternoon && s.start < noon && s.end.timeIntervalSince(noon) >= length ? noon : s.start
            let good=p.period == .any || (start < noon) == (p.period == .morning)
            if good { best.append(Slot(start:start,end:start.addingTimeInterval(length))) } else { other.append(Slot(start:start,end:start.addingTimeInterval(length))) }
        }
    }
    return (best,other)
}

// MARK: One day

struct DayLine:Identifiable {
    enum Kind { case event, slot, now }
    let id:String, kind:Kind, start, end:Date
    var event:Event?=nil
    var clash=false, past=false, current=false, next=false
}
func dayLines(_ day:Date,_ clock:Date,_ events:[Event],_ p:Prefs) -> [DayLine] {
    let end=addDays(day,1), today=cal.isDate(day,inSameDayAs:clock)
    let list=events.filter{$0.start < end && ($0.end > day || ($0.start == $0.end && $0.start >= day))}.sorted{($0.allDay ? 0 : 1,$0.start) < ($1.allDay ? 0 : 1,$1.start)}
    let next=today ? list.first{!$0.allDay && $0.start > clock}?.start : nil
    var lines=list.enumerated().map { k,a -> DayLine in
        let hit=list.enumerated().contains { j,b in j != k && clash(a,b) }
        return DayLine(id:"e\(k)",kind:.event,start:a.start,end:a.end,event:a,clash:hit,past:today && !a.allDay && a.end <= clock,
                       current:today && !a.allDay && a.start <= clock && a.end > clock,next:!a.allDay && a.start == next)
    }
    lines += openSlots(day,clock,events,p,p.session).enumerated().map{DayLine(id:"s\($0)",kind:.slot,start:$1.start,end:$1.end)}
    lines.sort { (($0.event?.allDay ?? false) ? 0 : 1,$0.start) < (($1.event?.allDay ?? false) ? 0 : 1,$1.start) }
    if today {
        let i=lines.firstIndex{$0.start > clock && !($0.event?.allDay ?? false)} ?? lines.count
        lines.insert(DayLine(id:"now",kind:.now,start:clock,end:clock),at:i)
    }
    return lines
}
// Today's list also holds everything overdue.
func dueTasks(_ day:Date,_ clock:Date,_ tasks:[TaskRow]) -> [TaskRow] {
    let end=addDays(day,1), today=cal.isDate(day,inSameDayAs:clock)
    return tasks.filter { t in t.due.map{$0 < end && (today || $0 >= day)} ?? false }.sorted{$0.due! < $1.due!}
}
func isLate(_ t:TaskRow,_ clock:Date) -> Bool { t.due.map{$0 < cal.startOfDay(for:clock) || (t.timed && $0 < clock)} ?? false }

// MARK: Changes to Calendar and Reminders

@MainActor func confirm(_ title:String,_ text:String,_ button:String) -> Bool {
    let a=NSAlert()
    a.messageText=title; a.informativeText=text
    a.addButton(withTitle:button); a.addButton(withTitle:"Cancel")
    NSApp.activate(ignoringOtherApps:true)  // It may be asked from the menu bar.
    return a.runModal() == .alertFirstButtonReturn
}
// Adds one event to the default calendar, after asking. Nil if the user cancels.
@MainActor func reserve(_ s:Slot,_ p:Prefs) async throws -> Event? {
    let (name,hidden)=try await reserveTarget(p)
    let when=fmt(s.start,"EEEE d MMMM, HH:mm")+"–"+fmt(s.end,"HH:mm")
    guard confirm("Reserve this time for research?",when+"\nIt will be added to the calendar “\(name)”."+(hidden ? "\nThat calendar is hidden in Settings, so you will see it in Calendar but not here." : ""),"Reserve") else { return nil }
    return try await saveSlot(s,p)
}
@Diary func reserveTarget(_ p:Prefs) async throws -> (String,Bool) {
    guard await canUse(.event) else { throw Problem("Calendar is not available. Check its access in System Settings, Privacy & Security.") }
    guard let target=eventStore.defaultCalendarForNewEvents else { throw Problem("Calendar has no default calendar. Choose one in the settings of the Calendar app.") }
    return (target.title,p.excludedCalendarIDs.contains(target.calendarIdentifier))
}
// Hidden calendars do not count, except for research time that was already reserved in one.
func blocks(_ e:Event,_ s:Slot,_ p:Prefs) -> Bool { !e.allDay && !e.free && e.start < s.end && e.end > s.start && (e.title == sessionTitle || !p.excludedCalendarIDs.contains(e.calendarID)) }
@Diary func saveSlot(_ s:Slot,_ p:Prefs) async throws -> Event {
    guard await canUse(.event), let target=eventStore.defaultCalendarForNewEvents else { throw Problem("Calendar is not available.") }
    let taken=eventStore.events(matching:eventStore.predicateForEvents(withStart:s.start,end:s.end,calendars:nil))
    if taken.contains(where:{$0.status != .canceled && blocks(made($0),s,p)}) {
        throw Problem("Something else is now in your calendar at that time. Refresh and choose again.")
    }
    let e=EKEvent(eventStore:eventStore)
    e.calendar=target; e.title=sessionTitle; e.startDate=s.start; e.endDate=s.end
    try eventStore.save(e,span:.thisEvent,commit:true)
    return made(e)
}
@Diary private func reminder(_ t:TaskRow) async throws -> EKReminder {
    guard await canUse(.reminder), let r=eventStore.calendarItem(withIdentifier:t.id) as? EKReminder else { throw Problem("Reminders could not find that task. Refresh and try again.") }
    return r
}
@Diary func setDone(_ t:TaskRow,_ done:Bool) async throws {
    let r=try await reminder(t)
    r.isCompleted=done
    try eventStore.save(r,commit:true)
}

// MARK: Moving an overdue task

// Keeps the time of day, unless that time has already passed.
func movedDue(_ t:TaskRow,_ day:Date,_ now:Date) -> (due:Date,timed:Bool) {
    let start=cal.startOfDay(for:day)
    guard t.timed, let old=t.due else { return (start,false) }
    let c=cal.dateComponents([.hour,.minute],from:old), at=time(start,(c.hour ?? 0)*60+(c.minute ?? 0)) ?? start
    return at > now ? (at,true) : (start,false)
}
// Alerts keep their distance from the due time, such as an hour before. One that would already have passed is dropped, but a timed task keeps at least one.
func movedAlerts(_ old:[Date],_ was:Date?,_ new:(due:Date,timed:Bool)?,_ timed:Bool,_ now:Date) -> [Date] {
    guard let n=new, n.timed == timed, !old.isEmpty else { return [] }
    let kept=Set(old.map{n.due.addingTimeInterval($0.timeIntervalSince(was ?? n.due))}.filter{$0 > now}).sorted()
    return kept.isEmpty && n.timed ? [n.due] : kept
}
// Alerts at set times move with the task. Alerts for places are left alone. One set as "an hour before" follows by itself, but means nothing once the time is gone.
@Diary func moveAlerts(_ r:EKReminder,_ was:Date?,_ new:(due:Date,timed:Bool)?,_ timed:Bool,_ now:Date) {
    let all=(r.alarms ?? []).filter{$0.structuredLocation == nil}, old=all.filter{$0.absoluteDate != nil}
    old.forEach(r.removeAlarm)
    if new == nil || new!.timed != timed { all.filter{$0.absoluteDate == nil}.forEach(r.removeAlarm) }
    movedAlerts(old.compactMap{$0.absoluteDate},was,new,timed,now).forEach{r.addAlarm(EKAlarm(absoluteDate:$0))}
}
// For the checks: how many alerts are left on a made-up task that is never saved.
@Diary func alertCheck(_ now:Date) -> [Int] {
    func left(_ a:EKAlarm,_ new:(due:Date,timed:Bool)?)->Int { let r=EKReminder(eventStore:eventStore); r.addAlarm(a); moveAlerts(r,now.addingTimeInterval(-3600),new,true,now); return r.alarms?.count ?? 0 }
    let place=EKAlarm(); place.structuredLocation=EKStructuredLocation(title:"Office")
    return [left(EKAlarm(relativeOffset:-3600),(addDays(now,1),true)),left(EKAlarm(absoluteDate:now),(addDays(now,1),true)),left(place,nil),left(EKAlarm(relativeOffset:-3600),nil)]
}
@Diary func reschedule(_ t:TaskRow,_ day:Date?,_ now:Date) async throws -> TaskRow {
    let r=try await reminder(t)
    if day == nil && r.hasRecurrenceRules { throw Problem("A repeating task needs a date. Change it in Reminders.") }
    let new=day.map{movedDue(t,$0,now)}
    r.startDateComponents=nil
    r.dueDateComponents=new.map{cal.dateComponents($0.timed ? [.year,.month,.day,.hour,.minute] : [.year,.month,.day],from:$0.due)}
    moveAlerts(r,t.due,new,t.timed,now)
    try eventStore.save(r,commit:true)
    return TaskRow(due:new?.due,timed:new?.timed ?? false,title:t.title,id:r.calendarItemIdentifier,mail:t.mail,listID:t.listID,repeats:t.repeats)
}
@MainActor extension Board {
    func chooseDay(_ t:TaskRow) {
        let today=cal.startOfDay(for:clock), monday=cal.nextDate(after:today,matching:DateComponents(weekday:2),matchingPolicy:.nextTime)!
        var days:[(String,Date?)]=[(t.timed && !movedDue(t,today,clock).timed ? "Today, without a time" : "Today",today),("Tomorrow",addDays(today,1))]
        if monday != addDays(today,1) { days.append(("Next Monday, "+fmt(monday,"d MMMM"),monday)) }
        if !t.repeats { days.append(("Remove date",nil)) }
        popUp("Move due date to:",days.map{MenuLine(label:$0.0,gap:$0.1 == nil)}) { self.move(t,days[$0].1) }
    }
    func move(_ t:TaskRow,_ day:Date?) {
        func swap(_ n:TaskRow) { withAnimation(.easeInOut(duration:0.2)) { tasks=(tasks ?? []).map{$0 == t ? n : $0} } }
        if demo { let n=day.map{movedDue(t,$0,clock)}; swap(TaskRow(due:n?.due,timed:n?.timed ?? false,title:t.title,id:t.id,mail:t.mail)); return }
        Task { do { swap(try await reschedule(t,day,clock)) } catch { fail("The task was not moved",error) } }
    }
}
