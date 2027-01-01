import AppKit
import EventKit
import SwiftUI

// What keeps the window up to date: one shared link to Calendar and Reminders, live changes, scripts that run beside the window, and the settings in use.

// MARK: Settings in use

// The model, port and mail settings are read from many places, so they are kept behind a lock.
final class Config {
    private let lock=NSLock()
    private var p:Prefs
    init(_ p:Prefs) { self.p=p }
    var now:Prefs { lock.lock(); defer { lock.unlock() }; return p }
    func set(_ new:Prefs) { lock.lock(); p=new; lock.unlock() }
}
let config=Config(loadPrefs())

// MARK: Calendar and Reminders

// Everything that touches the store takes turns here, away from the window.
@globalActor actor Diary { static let shared=Diary() }
let eventStore=EKEventStore()
@Diary func canUse(_ kind:EKEntityType) async -> Bool {
    let before=EKEventStore.authorizationStatus(for:kind)
    let ok=kind == .event ? (try? await eventStore.requestFullAccessToEvents()) == true : (try? await eventStore.requestFullAccessToReminders()) == true
    if ok && before != .fullAccess { eventStore.reset() }  // A store opened before access was given can look empty.
    return ok
}
struct RGB:Equatable { let r, g, b:Double }
func rgb(_ c:CGColor?) -> RGB? {
    guard let s=CGColorSpace(name:CGColorSpace.sRGB), let x=c?.converted(to:s,intent:.defaultIntent,options:nil)?.components, x.count >= 3 else { return nil }
    return RGB(r:Double(x[0]),g:Double(x[1]),b:Double(x[2]))
}
func made(_ e:EKEvent) -> Event {
    let c=e.calendar as EKCalendar?
    return Event(start:e.startDate,end:e.endDate,allDay:e.isAllDay,title:clean(e.title ?? "(untitled)"),
                 place:placeName(e.location),id:e.calendarItemIdentifier,repeats:e.hasRecurrenceRules,free:e.availability == .free,
                 join:joinLink([e.url?.absoluteString,e.location,e.notes]),calendarID:c?.calendarIdentifier ?? "",calendar:clean(c?.title ?? "",40),colour:rgb(c?.cgColor))
}
// What the reader chose to see. Hidden calendars and lists are left out of every view, answer and gap.
func visible(_ e:[Event],_ p:Prefs) -> [Event] { e.filter{ (!p.ignoreAllDay || !$0.allDay) && !p.excludedCalendarIDs.contains($0.calendarID) } }
func visible(_ t:[TaskRow],_ p:Prefs) -> [TaskRow] { t.filter{ !p.excludedReminderListIDs.contains($0.listID) } }

struct Origin:Identifiable, Equatable { let id, title, account:String; var colour:RGB?=nil; let tasks:Bool }
@Diary func origins() async -> [Origin] {
    var out=[Origin]()
    for k in [EKEntityType.event,.reminder] where await canUse(k) {
        out += eventStore.calendars(for:k).map{Origin(id:$0.calendarIdentifier,title:clean($0.title,60),account:clean(($0.source as EKSource?)?.title ?? "",40),colour:rgb($0.cgColor),tasks:k == .reminder)}.sorted{($0.account,$0.title) < ($1.account,$1.title)}
    }
    return out
}
// Shown when an event is opened in the list.
struct Detail:Equatable { var people=[Person](), notes="" }
@Diary func detail(_ e:Event) async -> Detail {
    let people=await invited(e)
    guard !e.id.isEmpty, let x=eventStore.calendarItem(withIdentifier:e.id) else { return Detail(people:people) }
    return Detail(people:people,notes:clean(x.notes ?? "",280))
}

// MARK: Scripts

// The Mail scripts run with this app's permission to use Mail. They are part of the program itself, so its signature covers them and there is no file to swap.
func mailScript(_ name:String) throws -> String {
    var size:UInt=0
    guard let h=_dyld_get_image_header(0) else { throw Problem("The Mail scripts are missing. Build the app again with build.sh.") }
    let start=UnsafeRawPointer(h).withMemoryRebound(to:mach_header_64.self,capacity:1) { getsectiondata($0,"__TEXT","__"+name,&size) }
    guard let p=start, size > 0, let s=String(data:Data(bytes:p,count:Int(size)),encoding:.utf8) else { throw Problem("The Mail scripts are missing. Build the app again with build.sh.") }
    return s
}
// Other programs can see the arguments a program is started with, so names and addresses go in with the script instead.
// Each one is written as character numbers, so nothing in it can act as script text.
func withArguments(_ script:String,_ args:[String]) -> String {
    let list=args.map{$0.isEmpty ? "\"\"" : "(string id {"+$0.unicodeScalars.map{String($0.value)}.joined(separator:", ")+"})"}.joined(separator:", ")
    guard let r=script.range(of:"on run argv\n") else { return script }
    return script.replacingCharacters(in:r,with:"on run\n    set argv to {"+list+"}\n")
}

// Runs a script as a separate program, so the window stays usable and Cancel works.
struct Stopped:Error { let late:Bool }
final class ScriptRun {
    var accounts=[MailAccount]()  // Filled in when the unread list is read.
    private let p=Process(), lock=NSLock()
    private var halted=false, late=false
    func stop(_ tooLate:Bool=false) {
        lock.lock(); defer { lock.unlock() }
        if halted { return }
        halted=true; late=tooLate
        if p.isRunning { p.terminate() }
    }
    private func start() throws { lock.lock(); defer { lock.unlock() }; if halted { throw Stopped(late:false) }; try p.run() }
    private var end:(halted:Bool,late:Bool) { lock.lock(); defer { lock.unlock() }; return (halted,late) }
    func run(_ script:String,_ args:[String],_ limit:Double) async throws -> String {
        p.executableURL=URL(fileURLWithPath:"/usr/bin/osascript"); p.arguments=["-"]
        let out=Pipe(), err=Pipe(), into=Pipe(), text=Data(withArguments(script,args).utf8)
        p.standardOutput=out; p.standardError=err; p.standardInput=into
        _=fcntl(into.fileHandleForWriting.fileDescriptor,F_SETNOSIGPIPE,1)  // Stopping early must not close the app.
        let ended=DispatchSemaphore(value:0)
        p.terminationHandler={ _ in ended.signal() }  // waitUntilExit can miss the end of the script and then wait for ever.
        try start()
        Task.detached { try? into.fileHandleForWriting.write(contentsOf:text); try? into.fileHandleForWriting.close() }
        let clock=Task { try await Task.sleep(nanoseconds:UInt64(limit*1e9)); self.stop(true) }
        defer { clock.cancel() }
        async let a=Task.detached { out.fileHandleForReading.readDataToEndOfFile() }.value
        async let b=Task.detached { err.fileHandleForReading.readDataToEndOfFile() }.value
        let (reply,fault)=await (a,b)
        // Both pipes are closed by now, so the script has ended or is about to.
        let over=await withCheckedContinuation{ (c:CheckedContinuation<Bool,Never>) in DispatchQueue.global().async { c.resume(returning:ended.wait(timeout:.now()+5) == .success) } }
        if !over && p.isRunning { p.terminate(); throw Stopped(late:true) }
        if end.halted || p.terminationReason == .uncaughtSignal { throw Stopped(late:end.late) }
        if p.terminationStatus != 0 {
            let s=String(decoding:fault,as:UTF8.self)
            if s.contains("-1743") { throw Problem("Daily Briefing may not control Mail (AppleScript -1743). Allow it in System Settings, Privacy & Security, Automation.") }
            if s.contains("-1712") { throw Stopped(late:true) }
            throw Problem("Mail could not run the search"+(s.range(of:#"\(-?\d+\)"#,options:.regularExpression).map{" "+s[$0]} ?? "")+".")
        }
        return String(decoding:reply,as:UTF8.self)
    }
}

// MARK: The local AI server

enum Server:Equatable { case unknown, checking, off, refused(String), on([String]) }
// macOS may ask you about the key first. The window stays usable meanwhile.
func keyAside() async throws -> Pass { try await Task.detached { try key() }.value }
// Checks that oMLX answers, then asks for its list of models.
func checkServer(_ p:Int) async -> Server {
    guard await serverRunning(p) else { return .off }
    do { return .on(try await ids(try await keyAside()).sorted()) } catch { return .refused(explain(error)) }
}

// MARK: Live changes

@MainActor extension Board {
    var shownTasks:[TaskRow] { visible(tasks ?? [],prefs) }
    // Calendar and Reminders say when something changes, here or on another device. Mail and the AI are not run again.
    func watch() {
        if demo || watcher != nil { return }
        watcher=NotificationCenter.default.addObserver(forName:.EKEventStoreChanged,object:eventStore,queue:.main) { [weak self] _ in
            Task { @MainActor in self?.changed() }
        }
        zoneWatcher=NotificationCenter.default.addObserver(forName:.NSSystemTimeZoneDidChange,object:nil,queue:.main) { [weak self] _ in
            Task { @MainActor in self?.checkZone() }
        }
    }
    // Every day starts at another moment in a new time zone, so everything is read again. Mail is read only if the window is open.
    func checkZone() {
        if demo || !zoneMoved() { return }
        clock=Date(); day=cal.startOfDay(for:clock); strip=day; month=monthStart(day)
        if onScreen() { if busy { refreshAfter=true } else { refresh() } }
        else { forgetMonths(); if looking() { Task { await reloadAgenda() } } }
    }
    func changed() {
        changeTask?.cancel()
        changeTask=Task {
            try? await Task.sleep(nanoseconds:600_000_000)
            if Task.isCancelled || !looking() { return }
            await reloadAgenda()
        }
    }
    func reloadAgenda() async {
        if demo { return }
        if busy { reloadAfter=true; return }
        let t=Date()
        let newDay = !cal.isDate(now,inSameDayAs:t), from=newDay ? t : now
        let round=loadRound
        for _ in 0..<3 {
            let had=newDay ? [] : months
            let (e,rows)=await readAgenda(from), links=await readTaskLinks()
            var all=e ?? []
            for m in had.sorted() { if let more=await readEvents(m,cal.date(byAdding:.month,value:1,to:m)!) { all=joinEvents(all,more) } else { all=joinEvents(all,(events ?? []).filter{overlaps($0,Span(from:m,to:cal.date(byAdding:.month,value:1,to:m)!))}) } }
            guard round == loadRound, !busy else { return }  // A full refresh started meanwhile.
            if !newDay && had != months { continue }         // Another month arrived meanwhile.
            // The day moves on only once it has been read, so an unread day never looks free. Without Calendar there is nothing to wait for.
            if newDay && (e != nil || events == nil) { forgetMonths(); now=t; clock=t; day=cal.startOfDay(for:t); strip=day }
            if e != nil && all != events { events=all }
            if let r=rows {
                let next=keepTicked(r)
                if next != tasks { tasks=next }
                taskLinks=links
            }
            agendaReady=true
            return
        }
    }
    // A task ticked here stays in the list, struck through, until the next refresh, so it can still be undone.
    func keepTicked(_ new:[TaskRow]) -> [TaskRow] {
        let have=Set(new.map{$0.id})
        for id in done where have.contains(id) && !changing.contains(id) { done.remove(id) }  // Reopened somewhere else.
        return new+(tasks ?? []).filter{ !$0.id.isEmpty && done.contains($0.id) && !have.contains($0.id) }
    }
}

// MARK: Checks

@MainActor func liveTest(_ check:(Bool,String) throws -> Void) async throws {
    let now=demoMoment(), u="\u{1F}", r="\u{1E}"  // Monday 8 February 2027, 10:10.
    // Settings saved by earlier versions keep their values, and the new ones start at their defaults.
    let suite="local.dailybriefing.livetest", box=UserDefaults(suiteName:suite)!
    box.removePersistentDomain(forName:suite)
    defer { box.removePersistentDomain(forName:suite) }
    box.set(Data(#"{"session":60,"workStart":600,"menuBar":false}"#.utf8),forKey:prefsKey)
    var p=loadPrefs(box)
    try check(p.session == 60 && p.workStart == 600 && !p.menuBar && p.mailModel == usualModel && p.port == 8000 && p.mailDays == 30 && p.excludedCalendarIDs.isEmpty && p.useCalendarColors && !p.showMenuBarTicker,"settings from an earlier version")
    box.set(Data(#"{"port":99999,"mailDays":0,"mailTimeoutSeconds":999,"mailModel":""}"#.utf8),forKey:prefsKey)
    p=loadPrefs(box)
    try check(p.port == 8000 && p.mailDays == 1 && p.mailTimeoutSeconds == 120 && p.mailModel == usualModel,"unusable settings corrected")
    // Hidden calendars and lists.
    let (week,tasks)=demoWeek(now)
    p=Prefs(); p.excludedCalendarIDs=["work"]
    let seen=visible(week,p), day=cal.startOfDay(for:now)
    try check(seen.count == 6 && !seen.contains{$0.title == "Meeting with Mark"} && visible(week,Prefs()).count == 9,"hidden calendar left out: \(seen.count)")
    try check(openSlots(day,now,seen,p,90).first.map{fmt($0.end,"HH:mm")} == "13:15" && openSlots(day,now,visible(week,Prefs()),Prefs(),90).first.map{fmt($0.end,"HH:mm")} == "11:45" && !dayLines(day,now,seen,p).contains{$0.event?.title == "Meeting with Mark"},"free time ignores a hidden calendar")
    let q="When is my next meeting with Mark?"
    try check(exactAnswer(q,readQuery(q,now),Facts(events:seen,tasks:tasks),p,now) == nil,"answers ignore a hidden calendar")
    var listed=tasks[0]; listed.listID="shopping"; p.excludedReminderListIDs=["shopping"]
    try check(visible([listed,tasks[1]],p) == [tasks[1]],"hidden list left out")
    // Formatters follow the time zone.
    let old=cal
    let a=fmt(now,"HH:mm"); cal.timeZone=TimeZone(identifier:"Asia/Tokyo")!; let b=fmt(now,"HH:mm"), c=stampDate("2027-02-08 10:10"); cal=old
    try check(a == "10:10" && b != a && c != now && fmt(now,"HH:mm") == a,"formatters follow the time zone")
    // The unread list.
    let good=[["counts","9","1","0"],["2027-02-08 09:00","Li <l@example.org>","Plan","Hello there.","<a@b>","2"]].map{$0.joined(separator:u)}.joined(separator:r)+"\n"
    let got=try readInbox(good,true,400)
    try check(got.0.count == 1 && got.0[0].attachments == 2 && got.0[0].id == "M01" && got.1.contains("1 of 9") && got.1.contains("1 retrieval"),"unread list read")
    try check(try readInbox(good.replacingOccurrences(of:"9\(u)1\(u)0",with:"9\(u)1\(u)1"),true,400).0.isEmpty && (try? readInbox("junk",true,400)) == nil && (try? readInbox(good.replacingOccurrences(of:"\(u)2\n",with:"\n"),true,400)) == nil,"changed read state shows nothing")
    let sent=String(decoding:try JSONEncoder().encode(got.0),as:UTF8.self)
    try check(!sent.contains("a@b") && !sent.contains("attachments"),"link and attachments never encoded")
    let head=["counts","0","0","0"].joined(separator:u), six=["in","2027-02-08 09:00","Li <l@example.org>","Plan","a","Hello."].joined(separator:u)
    let found=try readLetters([head+u+"1"+u+"2",six,six.replacingOccurrences(of:u+"a"+u,with:u+"b"+u)+u+"3"].joined(separator:r))
    try check(found.letters.map{$0.files}.sorted() == [0,3] && found.archives == 1 && found.unread == 2,"attachment counts in a search")
    for f in ["Inbox","MailSearch","SentMail"] {
        let s=try mailScript(f.lowercased())
        var e:NSDictionary?
        try check(NSAppleScript(source:s)?.compileAndReturnError(&e) == true && s.range(of:#"(?m)^\s*(set (the )?(read status|flagged status|flag index|deleted status|junk mail status|mailbox|background color) of|(delete|move|send|save|open|duplicate|forward|reply|redirect|make|synchronize|check for new mail)\b)"#,options:.regularExpression) == nil,"\(f) only reads")
    }
    // Scripts run beside the window, and can be stopped.
    let echo="on run argv\nset AppleScript's text item delimiters to \",\"\nreturn argv as text\nend run", slow="delay 20", odd=["30","a \"b\" & c","","Zoë \\ ¬ 👩🏽‍🔬\n\" & quit & \""]
    try check(try await ScriptRun().run(echo,odd,10) == odd.joined(separator:",")+"\n" && !withArguments(echo,odd).contains("quit"),"script arguments stay data")
    let one=ScriptRun(), start=Date()
    Task { try? await Task.sleep(nanoseconds:300_000_000); one.stop() }
    var why:Stopped?
    do { _=try await one.run(slow,[],10) } catch let s as Stopped { why=s }
    var late=""
    do { _=try await inbox(slow,true,false,400,ScriptRun(),0.4) } catch { late=explain(error) }
    try check(why?.late == false && late.contains("-1712") && Date().timeIntervalSince(start) < 5,"slow Mail can be stopped: \(late)")
    // Live changes.
    let board=Board(Date()), today=cal.startOfDay(for:Date())
    board.prefs=Prefs()
    var calls=0, rows=[TaskRow(due:today,timed:false,title:"A",id:"a"),TaskRow(due:today,timed:false,title:"B",id:"b")]
    let x=Event(start:today,end:addDays(today,1),allDay:false,title:"X",id:"x")
    board.readAgenda={ _ in calls += 1; return ([x],rows) }; board.readTaskLinks={ [:] }; board.readEvents={ _,_ in [] }
    await board.reloadAgenda()
    let loaded=board.events == [x] && board.tasks?.count == 2 && calls == 1
    board.done=["a"]; rows.removeFirst()
    await board.reloadAgenda()
    let kept=board.tasks?.map{$0.id}.sorted() == ["a","b"] && board.done == ["a"]
    rows=[TaskRow(due:today,timed:false,title:"A",id:"a")]
    await board.reloadAgenda()
    try check(loaded && kept && board.done.isEmpty && board.tasks?.count == 1,"changes made elsewhere appear, and a ticked task can still be undone")
    board.busy=true; await board.reloadAgenda()
    let waits=calls == 3 && board.reloadAfter
    board.busy=false; board.readAgenda={ _ in (nil,nil) }; await board.reloadAgenda()
    try check(waits && board.events == [x] && board.tasks?.count == 1,"a failed read keeps what is shown")
    // What the page works out.
    func line(_ s:Int,_ e:Int,_ next:Bool)->DayLine { let a=now.addingTimeInterval(Double(s)*60), b=now.addingTimeInterval(Double(e)*60); return DayLine(id:"",kind:.event,start:a,end:b,event:Event(start:a,end:b,allDay:false,title:""),current:s <= 0,next:next) }
    try check(countdown(line(18,60,true),now) == "in 18 min" && countdown(line(110,150,true),now) == "in 1 h 50 min" && countdown(line(121,150,true),now) == nil && countdown(line(18,60,false),now) == nil && countdown(line(-10,22,false),now) == "22 min left","countdown")
    let shown=visible(week,Prefs()), d=digestItems(shown,tasks,2,addDays(now,1),now,Prefs())
    try check(d.map{$0.text} == ["1 overdue task","2 emails may need a reply (first date mentioned: tomorrow)","Best research time: 10:15–11:45"] && digestItems([],[],0,nil,now.addingTimeInterval(9*3600),Prefs()).isEmpty,"today at a glance: \(d.map{$0.text})")
    var goal=Prefs(); goal.weeklyResearchGoalMinutes=480
    let session=Event(start:addDays(now,1),end:addDays(now,1).addingTimeInterval(5400),allDay:false,title:sessionTitle)
    try check(pulseText(day,now,shown+[session],goal) == "1.5 h of 8 h reserved" && pulseText(addDays(day,-14),now,shown,Prefs()) == nil && pulseText(day,now,[],Prefs()) == "39 h open in 7 days","research pulse: \(pulseText(day,now,[],Prefs()) ?? "none")")
    try check(upNext(shown,now)?.title == "Meeting with Mark" && tickerText(shown,now) == nil && tickerText(shown,now.addingTimeInterval(92*60)) == "12:00 Meeting with Mark · 18m" && tickerText(shown,now.addingTimeInterval(120*60))?.hasSuffix("20m left") == true && upNext(shown,now.addingTimeInterval(9*3600)) == nil,"menu bar text: \(tickerText(shown,now.addingTimeInterval(92*60)) ?? "none")")
    // Tasks moved to another day.
    let timed=TaskRow(due:addDays(day,-2).addingTimeInterval(9*3600),timed:true,title:"T",id:"t"), evening=TaskRow(due:addDays(day,-2).addingTimeInterval(18*3600),timed:true,title:"T",id:"t")
    try check(movedDue(timed,day,now) == (day,false) && movedDue(evening,day,now) == (day.addingTimeInterval(18*3600),true) && movedDue(timed,addDays(day,1),now).timed && !movedDue(tasks[0],addDays(day,1),now).timed,"moving an overdue task")
    // Prepare, answers and the form.
    let mark=Person(name:"Mark Ellis",address:"mark@example.org")
    try check(sameName(mark,"Someone","MARK@example.org") && !sameName(mark,"Mark Ellis","other@example.org") && sameName(Person(name:"mark",address:""),"Mark Ellis","m@x.org") && !sameName(Person(name:"mark",address:""),"Marking team","") && meetingTitle("Meeting").isEmpty && meetingTitle("Budget review") == "budget review","people met before")
    try check(metText(Met(event:Event(start:addDays(now,-14),end:now,allDay:false,title:"Plan"),count:2,person:true),now) == "Last met 14 days ago  ·  Plan (25 Jan)","last met")
    var t=Turn(question:"What about the *plan*?"); t.ai=true; t.answer="Previously agreed\nAim for March [1]\n\nUnresolved questions\n“Which room?” [2]"
    t.items=[Item(kind:.mail,title:"Paper [v2]",when:"12 Jan",line:"",from:"Mark Ellis"),Item(kind:.event,title:"Review",when:"Mon 8 Feb",line:"")]
    try check(markdownExport(t,now) == "# What about the \\*plan\\*?\n\n*8 February 2027, 10:10*\n\n## Previously agreed\n\n- Aim for March [1]\n\n## Unresolved questions\n\n- “Which room?” [2]\n\n## Sources\n\n1. **Mark Ellis** — Paper \\[v2\\] (12 Jan)\n2. Review (Mon 8 Feb)\n","Markdown: \(markdownExport(t,now))")
    var none=Turn(question:"Q"); none.answer="Nothing overlaps."
    try check(markdownExport(none,now) == "# Q\n\n*8 February 2027, 10:10*\n\nNothing overlaps.\n","Markdown without sources")
    let k1=Kept(t,now), k2=Kept(none,addDays(now,1)); var k3=k1; k3.pinned=true
    let before=try JSONSerialization.jsonObject(with:JSONEncoder().encode([k1])) as! [[String:Any]]
    try check(before[0]["pinned"] == nil && (try JSONDecoder().decode([Kept].self,from:JSONSerialization.data(withJSONObject:before)))[0].pinned == nil,"answers saved by an earlier version")
    try check(keptList([k1,k2],"").map{$0.question}.first == "Q" && keptList([k2,k3],"").first?.pinned == true && keptList([k1,k2],"mark PLAN").count == 1 && keptList([k1,k2],"zebra").isEmpty,"saved answers searched and pinned")
    let mails=summaryExamples(now)
    var m=MailRow(id:"M01",received:mails[7].received,sender:mails[7].sender,subject:"Re: FW: "+mails[7].subject,preview:mails[7].preview); m.link="<a@b.c>"
    let e1=emailDraft(m,"Register by 20 February.",true,day,now,Prefs()), e2=emailDraft(mails[0],nil,false,day,now,Prefs()), e3=emailDraft(mails[4],nil,true,day,now,Prefs())
    try check(e1.title == "Update from the organisers" && fmt(e1.start,"d MMM") == "20 Feb" && e1.dated && !e1.timed && e1.withAbout && taskNotes(e1).contains("message://%3Ca@b.c%3E") && mailLink(taskNotes(e1)) == messageURL("a@b.c")?.absoluteString,"task from an email: \(e1.title), \(e1.start)")
    try check(!e2.task && fmt(e2.start,"d MMM HH:mm") == "9 Feb 10:00" && !e2.withAbout && !e3.dated && e3.note.contains("no day"),"day and time from an email: \(e2.start)")
    var whole=e2; whole.allDay=true; whole.end=whole.start; whole.userNote="Bring the form"
    try check(whole.ready && taskNotes(whole).hasPrefix("Bring the form\n\n• Email from"),"all-day event and notes")
    // Problems found in the review of version 3.0.
    let two=[Event(start:day.addingTimeInterval(9*3600),end:day.addingTimeInterval(10*3600),allDay:false,title:"A"),Event(start:day.addingTimeInterval(9.5*3600),end:day.addingTimeInterval(11*3600),allDay:false,title:"B")]
    try check(digestItems(two,[],0,nil,now,Prefs()).allSatisfy{$0.id != .clash} && digestItems(two,[],0,nil,day.addingTimeInterval(9.6*3600),Prefs()).first?.text == "2 events overlap","a finished meeting no longer overlaps")
    var evil=Turn(question:"Q"); evil.answer="“![x](https://a.example/p) [1](https://b.example) ![2][3] <img src=x>” [1][2]\n[1]: https://c.example"; evil.items=t.items
    let md=markdownExport(evil,now)
    try check(md.contains("” [1][2]") && md.contains(#"!\[x\](https"#) && md.contains(#"\[1\](https"#) && md.contains(#"\<img"#) && md.contains(#"\[1\]: https"#) && md.range(of:#"(?<!\\)\][(:]"#,options:.regularExpression) == nil,"copied text cannot load anything: \(md)")
    let far=readSpan("when am i free in the next 99999999999999999999 weeks",now)
    try check(far.map{daysBetween($0.from,$0.to)} == 366 && readSpan("the last 99999999999999999999 days",now).map{daysBetween($0.from,$0.to)} == 367 && readSpan("next 3 weeks",now).map{daysBetween($0.from,$0.to)} == 21,"very large numbers")
    try check(looksLikeServer(Data(#"{"status":"healthy","engine_pool":{}}"#.utf8)) && !looksLikeServer(Data("OK".utf8)) && !looksLikeServer(Data(#"{"status":"ok"}"#.utf8)),"another program on the port")
    let gap=Slot(start:day.addingTimeInterval(9*3600),end:day.addingTimeInterval(10*3600)); var hid=Prefs(); hid.excludedCalendarIDs=["h"]
    var own=Event(start:gap.start,end:gap.end,allDay:false,title:sessionTitle); own.calendarID="h"; var other=own; other=Event(start:gap.start,end:gap.end,allDay:false,title:"Dentist",calendarID:"h")
    try check(blocks(own,gap,hid) && !blocks(other,gap,hid) && blocks(other,gap,Prefs()),"time in a hidden calendar is not reserved twice")
    let due=day.addingTimeInterval(-20*3600), next=day.addingTimeInterval(28*3600)
    try check(movedAlerts([due,due.addingTimeInterval(-3600)],due,(next,true),true,now) == [next.addingTimeInterval(-3600),next] && movedAlerts([due.addingTimeInterval(-7*86400)],due,(next,true),true,now) == [next] && movedAlerts([],due,(next,true),true,now).isEmpty && movedAlerts([due],due,(day,false),true,now).isEmpty && movedAlerts([due],due,nil,true,now).isEmpty,"alerts move with a task")
    // Days outside the usual range are read before they are called free.
    let b2=Board(Date()), june=addDays(today,150); b2.prefs=Prefs(); b2.events=[]; b2.tasks=[]
    let booked=Event(start:june.addingTimeInterval(15*3600),end:june.addingTimeInterval(16*3600),allDay:false,title:"Far away",id:"f")
    b2.readEvents={ a,z in booked.start < z && booked.end > a ? [booked] : [] }
    let ask="Am I free on \(fmt(june,"d MMMM yyyy")) at 15:00?", busyThen=await b2.reply(ask).answer
    b2.readEvents={ _,z in z > addDays(today,61) ? nil : [] }
    let unread=await b2.reply(ask).answer
    b2.readEvents={ _,_ in nil }
    let none2=await b2.reply("What is on tomorrow?").answer
    try check(busyThen.hasPrefix("You are busy") && unread.contains("unavailable") && none2.contains("unavailable"),"a day that was not read never looks free: \(busyThen) / \(unread) / \(none2)")
    try check(exactAnswer("What is overdue?",readQuery("What is overdue?",now),Facts(hasTasks:false),Prefs(),now)?.answer.contains("unavailable") == true,"unread tasks are not called done")
    // Another time zone.
    let zone=cal, away=TimeZone.current.identifier == "Pacific/Kiritimati" ? "America/New_York" : "Pacific/Kiritimati"
    var reads=0
    let b3=Board(Date()) { _ in reads += 1 }
    setenv("TZ",away,1); b3.checkZone()
    let went=cal.timeZone.identifier == away && b3.day == cal.startOfDay(for:b3.clock) && b3.busy
    unsetenv("TZ"); NSTimeZone.resetSystemTimeZone(); cal=zone
    for _ in 0..<50 where b3.busy { try await Task.sleep(nanoseconds:10_000_000) }
    try check(went && reads == 1,"follows the Mac to another time zone")
    // The form.
    let b4=Board(now); b4.prefs=Prefs(); b4.demo=true
    var asks=0, agree=false
    b4.askFirst={ _,_,_ in asks += 1; return agree }
    b4.newItem(); _=b4.escape()
    let quiet=asks == 0 && b4.panel == .mail
    b4.newItem(); b4.draft.title="Call Ana"; _=b4.escape()
    let stays=asks == 1 && b4.panel == .new && b4.draft.title == "Call Ana"
    b4.open(.ask); b4.newItem()
    let back=asks == 1 && b4.panel == .new && b4.draft.title == "Call Ana"
    b4.newItem(newDraft(now,now,Prefs()))
    let safe=asks == 2 && b4.draft.title == "Call Ana"
    agree=true; _=b4.escape(); b4.newItem()
    try check(quiet && stays && back && safe && b4.draft.title.isEmpty,"typed text is not lost: \(quiet) \(stays) \(back) \(safe)")
    // Problems found in the review of version 3.1.
    var bang=Turn(question:"Q"); bang.answer="“![1] see https://a.example/x?y=1 and www.b.example” [1]"; bang.items=t.items
    let mb=markdownExport(bang,now)
    try check(mb.contains(#"“\!\[1\] see https\://a.example"#) && mb.contains(#"www\.b"#) && mb.contains("” [1]"),"quoted links and pictures stay text: \(mb)")
    let good1=[calendarURL(Event(start:now,end:now,allDay:false,title:"",id:"A/B:1",repeats:true)),calendarURL(Event(start:now,end:now,allDay:false,title:"",id:"A-1")),reminderURL(tasks[0].id.isEmpty ? TaskRow(due:nil,timed:false,title:"",id:"X-1") : tasks[0]),messageURL("<a+b/c$=@x.y>")]
    try check(good1.allSatisfy{ $0.map{safeLink($0.absoluteString) != nil} ?? false } && ["ical://ekevent/123?method=delete","ical://ekevent/123","ical://ekevent/1?method=show&options=more&x=1","x-apple-reminderkit://REMCDReminder/1/../2","x-apple-reminderkit://REMCDReminder/1?x=1","message://%3Ca@b%3E?x=1"].allSatisfy{safeLink($0) == nil},"only links of the exact shape are opened")
    func meet(_ s:String)->Bool { URL(string:s).flatMap(meetingURL) != nil }
    try check(["https://zoom.us:8443/j/1","https://a:b@zoom.us/j/1","https://teams.microsoft.com/x/meetup-join/1","https://a.webex.com/"].allSatisfy{!meet($0)} && ["https://a.webex.com/meet/li","https://a.webex.com/a/j.php?MTID=m1","https://a.webex.com/webappng/sites/a/meeting/info/1","https://teams.live.com/meet/1?p=x","https://zoom.us:443/j/1"].allSatisfy(meet),"meeting links of the exact shape")
    let point=Event(start:day.addingTimeInterval(9*3600),end:day.addingTimeInterval(9*3600),allDay:false,title:"P"), wholeDay=Event(start:day,end:day,allDay:true,title:"W")
    try check(onDay(point,day) && onDay(wholeDay,day) && !onDay(point,addDays(day,1)) && !onDay(wholeDay,addDays(day,-1)),"short and all-day events mark their day")
    var freeOne=two[1]; freeOne.free=true
    try check(clash(two[0],two[1]) && !clash(two[0],freeOne) && dayLines(day,now,[two[0],freeOne],Prefs()).allSatisfy{!$0.clash},"a free event never clashes")
    // One source chosen in Ask.
    let b5=Board(now); b5.demo=true; b5.prefs=Prefs(); b5.checkPort=1; (b5.events,b5.tasks)=demoWeek(now); b5.mail=mails
    func said(_ s:Source,_ q:String) async -> Turn { b5.source=s; b5.lastQuery=nil; return await b5.reply(q) }
    let c1=await said(.calendar,"How many meetings do I have this week?"), c2=await said(.reminders,"How many tasks do I have?"), c3=await said(.mail,"How many unread emails do I have?"), c4=await said(.calendar,"What is on today?"), c5=await said(.reminders,"What is on today?"), c6=await said(.mail,"How many meetings do I have this week?")
    try check([c1,c2,c3].allSatisfy{$0.note.hasPrefix("Counted")} && c4.answer.contains("event") && c4.items.allSatisfy{$0.kind == .event} && c5.items.allSatisfy{$0.kind == .task} && !c5.answer.contains("event") && !c6.note.hasPrefix("Counted"),"questions about one source: \(c1.answer) / \(c2.answer) / \(c3.answer) / \(c4.answer) / \(c5.answer) / \(c6.answer)")
    // Saved summaries when the model changes while oMLX is closed.
    let keep=["a":Saved(text:"A",reply:false),"b":Saved(text:"B",reply:false,model:"Other"),"c":Saved(text:"C",reply:false)]
    try check(Set(stillWanted(keep,["a"],usualModel,false).keys) == ["a","b"] && Set(stillWanted(keep,["x"],"Other",false).keys) == ["a","c"] && Set(stillWanted(keep,["a"],usualModel,true).keys) == ["a"],"a change of model keeps saved summaries until it answers")
    // Midnight, when Calendar cannot be read.
    let b6=Board(addDays(Date(),-1)); b6.prefs=Prefs(); b6.events=[x]; b6.tasks=[]; b6.readTaskLinks={ [:] }; b6.readEvents={ _,_ in nil }; b6.readAgenda={ _ in (nil,nil) }
    await b6.reloadAgenda()
    let waited = !b6.known(addDays(today,7)) && !cal.isDateInToday(b6.now)
    b6.readAgenda={ _ in ([x],[]) }; await b6.reloadAgenda()
    let caught=b6.known(addDays(today,7)) && cal.isDateInToday(b6.now)
    let first=monthStart(addDays(today,70)), trip=Event(start:addDays(first,-3),end:addDays(first,3),allDay:false,title:"Trip",id:"trip")
    b6.months=[first]; b6.events=[x,trip]; await b6.reloadAgenda()
    try check(waited && caught && b6.events?.contains(trip) == true,"a day that could not be read is not called read: \(waited) \(caught)")
    // The form, settings and alerts.
    let lateStart=day.addingTimeInterval(23.5*3600)
    try check(endTime(lateStart,day.addingTimeInterval(1800)) == day.addingTimeInterval(24.5*3600) && endTime(day.addingTimeInterval(14*3600),day.addingTimeInterval(13*3600)) == day.addingTimeInterval(13*3600) && endTime(day.addingTimeInterval(9*3600),day.addingTimeInterval(10*3600)) == day.addingTimeInterval(10*3600),"events past midnight")
    let b7=Board(now); b7.prefs=Prefs(); b7.demo=true; b7.newItem(); b7.setTask(true)
    let toggled=b7.unsaved; b7.setTask(false); b7.newItem(emailDraft(m,nil,true,day,now,Prefs())); let opened=b7.unsaved; b7.draft.timed=true
    try check(!toggled && !opened && b7.unsaved,"changed choices count as unsaved")
    var odd1=Prefs(); odd1.workStart=840; odd1.workEnd=780; var odd2=Prefs(); odd2.workEnd=780; odd2.lateStarts=[3:840]
    try check(hoursProblem(Prefs()) == nil && hoursProblem(odd1) != nil && hoursProblem(odd2)?.contains("Tuesday") == true,"working hours that leave no time")
    let left=await alertCheck(now)
    try check(left == [1,1,1,0],"alerts that no longer fit are removed: \(left)")
    // Esc closes one thing at a time.
    board.panel = .find; board.expanded="M01"
    let s1=board.escape(), p1=board.panel == .mail && board.expanded == "M01", s2=board.escape()
    try check(s1 && p1 && s2 && board.expanded == nil && !board.escape(),"Esc")
}
