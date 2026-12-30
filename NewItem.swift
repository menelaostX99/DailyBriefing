import AppKit
import EventKit
import SwiftUI

// New events and tasks. The form fills in what it can, and nothing is saved until you press Add.

struct Draft {
    var key=UUID()                // Tells one form from the next.
    var task=false, title="", place=""
    var start=Date(), end=Date()  // A task uses start as its due date.
    var dated=true, timed=true    // Tasks only.
    var note="", saving=false
    var about="", withAbout=false // From an answer: its text and sources, for the notes.
    var links=[TaskLink]()
    var fromMail=false            // Made from an email, so about is its summary.
    var allDay=false              // Events only.
    var userNote=""
    var target=""                 // The calendar or list. Empty means the default one.
    var ready:Bool { !title.trimmingCharacters(in:.whitespaces).isEmpty && (task || allDay || end > start) && !saving }
}
private func at(_ day:Date,_ minutes:Int) -> Date { time(day,minutes) ?? day }
// The end is a time of day. One before the start means the next day, if that gives at most 12 hours. Otherwise it is a mistake, and the form says so.
func endTime(_ start:Date,_ picked:Date) -> Date {
    let c=cal.dateComponents([.hour,.minute],from:picked), m=(c.hour ?? 0)*60+(c.minute ?? 0), day=cal.startOfDay(for:start), same=at(day,m), next=at(addDays(day,1),m)
    return same <= start && next.timeIntervalSince(start) <= 12*3600 ? next : same
}
// The next half hour today, or the start of the working day.
func newDraft(_ day:Date,_ now:Date,_ p:Prefs) -> Draft {
    var d=Draft()
    let base=max(cal.startOfDay(for:day),cal.startOfDay(for:now)), soon=Date(timeIntervalSinceReferenceDate:(now.timeIntervalSinceReferenceDate/1800).rounded(.up)*1800)
    d.start=max(at(base,p.workStart),soon); d.end=d.start.addingTimeInterval(3600); d.timed=false
    return d
}

// Fills in the form from an email. A time is used only with a day found in the same email.
func emailDraft(_ row:MailRow,_ summary:String?,_ task:Bool,_ day:Date,_ now:Date,_ p:Prefs) -> Draft {
    let today=cal.startOfDay(for:now), low=row.preview.lowercased(), got=stampDate(row.received).map{cal.startOfDay(for:$0)} ?? today
    var found=emailDates(row,now).first?.day
    if found == nil, let r=low.range(of:#"\b(today|tonight|tomorrow)\b"#,options:.regularExpression) { let d=addDays(got,low[r] == "tomorrow" ? 1 : 0); if d >= today { found=d } }
    var d=newDraft(found ?? day,now,p)
    d.task=task; d.fromMail=true; d.dated=found != nil || !task
    d.title=clean(row.subject.replacingOccurrences(of:#"^(\s*(re|fw|fwd)\s*(\[\d+\])?:)+\s*"#,with:"",options:[.regularExpression,.caseInsensitive]),160)
    var clock=false
    let times=low.replacingOccurrences(of:#"\b\d+\.\d+\b(?! ?(am|pm)\b)"#,with:" ",options:.regularExpression)  // "Room 2.14" is not a time.
    if let f=found, let m=readClock(times) { let s=at(f,m); if s > now { d.start=s; d.end=s.addingTimeInterval(3600); d.timed=true; clock=true } }
    d.about=summary ?? ""; d.withAbout=summary != nil
    d.links=[TaskLink(title:"Email from "+senderName(row.sender)+": "+row.subject,url:messageURL(row.link)?.absoluteString ?? "")]
    d.note=found == nil ? "I found no day in this email. "+(task ? "Add one if you need it." : "Choose one before you press Add.") : "The \(clock ? "day and time come" : "day comes") from the email and may not be the right \(clock ? "ones" : "one"). Check before you press Add."
    return d
}

// MARK: Reading a request

private func find(_ s:String,_ p:String) -> (Range<String.Index>,[String])? {
    guard let r=try? NSRegularExpression(pattern:p,options:.caseInsensitive), let m=r.firstMatch(in:s,range:NSRange(s.startIndex...,in:s)), let all=Range(m.range,in:s) else { return nil }
    return (all,(0..<m.numberOfRanges).map{ Range(m.range(at:$0),in:s).map{String(s[$0])} ?? "" })
}
// "from 2 to 3:30pm", "14:00–15:00". Needs "from", a colon or am/pm, so "pages 2-3" is left alone.
func readHours(_ s:String) -> (Range<String.Index>,Int,Int)? {
    guard let (r,g)=find(s,#"\b(?:(from|between) )?(\d{1,2})(?:[:.]([0-5]\d))? ?(am|pm)? ?(?:-|–|to|until|till|and) ?(\d{1,2})(?:[:.]([0-5]\d))? ?(am|pm)?\b"#), !(g[1]+g[3]+g[4]+g[6]+g[7]).isEmpty else { return nil }
    func minutes(_ h:String,_ m:String,_ half:String)->Int? {
        guard var x=Int(h), x < 25 else { return nil }
        let k=half.lowercased()
        if k == "pm" && x < 12 { x += 12 } else if k == "am" && x == 12 { x=0 } else if k.isEmpty && m.isEmpty && x < 8 { x += 12 }
        return x*60+(Int(m) ?? 0)
    }
    guard let b=minutes(g[5],g[6],g[7]) else { return nil }
    // "2 to 3pm" means both are pm, but "11 to 1pm" does not.
    var a=minutes(g[2],g[3],g[4])
    if g[4].isEmpty, !g[7].isEmpty, let x=minutes(g[2],g[3],g[7]) { a=x < b ? x : minutes(g[2],g[3],"am") }
    guard let from=a, from < b, b <= 1440 else { return nil }
    return (r,from,b)
}
// Nil unless the sentence asks for something to be added.
func readDraft(_ text:String,_ now:Date,_ p:Prefs) -> Draft? {
    var s=clean(text,300).replacingOccurrences(of:"’",with:"'")
    let lead=#"^(?:please |hey |ok |can you |could you |would you |i want to |i need to |i'd like to )*"#
    let starts=[#"block(?: out| off)?\b"#,#"(?:add|create)\b(?! up\b)(?: me)?(?: to my (?:calendar|reminders|tasks|to-?do list):?)?"#,#"(?:make|set|set up|new)(?: up)?(?: me)?(?= (?:a |an |another )?(?:new )?(?:task|event|reminder|appointment|meeting|call)\b)"#,#"new(?= (?:task|event|reminder|appointment|meeting)\b)"#,
                #"remind me(?: to| about| that)?\b"#,#"schedule(?! (?:for|on|today|tomorrow|this|next|look|is)\b)"#,#"(?:book|put)(?= (?:a|an|my|the|in|out|off|\w+ (?:in|on|at)|\w+ \w+ (?:in|on|at)|\w+ with)\b)"#]
    guard let hit=starts.lazy.compactMap({find(s,lead+$0)}).first, !s.hasSuffix("?") || find(s,#"^(can|could|would) you"#) != nil else { return nil }
    let low=s.lowercased()
    var d=newDraft(now,now,p)
    d.task=find(low,#"\b(task|reminder|remind|to-?do)\b"#) != nil
    s.removeSubrange(hit.0)
    if s.hasSuffix("?") { s.removeLast() }
    // A title in quotation marks is taken as it is.
    var quoted:String?
    if let (r,g)=find(s,#"["“]([^"”]+)["”]"#) { quoted=g[1]; s.replaceSubrange(r,with:" ") }
    let rest=s.lowercased()
    var day=cal.startOfDay(for:now), dated=false, from:Int?, to:Int?
    if let w=readSpan(rest,now), w.to > day { day=find(rest,#"\b(by|before|until)\b"#) != nil ? addDays(w.to,-1) : max(w.from,day); dated=true }
    if let (r,a,b)=readHours(s) { from=a; to=b; s.replaceSubrange(r,with:" ") }
    else if let c=readClock(rest) { from=c }
    let length=readMinutes(rest)
    // Take the day, time and length out of the title.
    let names="(?:sunday|monday|tuesday|wednesday|thursday|friday|saturday)", months="(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*", pre=#"(?:\b(?:on|by|before|until|for|due|due on|due by|from|at|this|in) (?:the )?)?"#
    for x in [pre+#"\b(?:day after tomorrow|tomorrow|today|tonight)\b(?: (?:morning|afternoon|evening))?"#,pre+#"\b(?:next |this |last |coming )?"#+names+#"\b(?: next week)?(?: (?:morning|afternoon|evening))?"#,
              pre+#"\b\d{1,2}(?:st|nd|rd|th)? (?:of )?"#+months+#"\b(?: \d{4})?"#,pre+"\\b(?:january|february|march|april|may|june|july|august|september|october|november|december) \\d{1,2}(?:st|nd|rd|th)?\\b",
              pre+#"\b(?:the )?end of the week\b"#,pre+#"\b(?:next|this) (?:week|month)\b"#,#"(?:\b(?:at|from|around) )?\b(?:[01]?\d|2[0-3])[:.][0-5]\d(?: ?(?:am|pm))?\b"#,#"(?:\b(?:at|from|around) )?\b\d{1,2} ?(?:am|pm)\b"#,#"\bat (?:\d{1,2}|noon)\b"#,
              #"\b(?:for|lasting) (?:half an hour|an hour and a half|(?:\d+(?:\.\d+)?|a|an|one|two|three|four|five|six)(?: and a half)?[ -]?(?:hours?|hrs?|h|minutes?|mins?))\b"#,#"\b(?:\d+(?:\.\d+)?|one|two|three)[ -](?:hours?|hrs?|h|minutes?|mins?)\b"#,
              #"\b(?:in|to|on|into) my (?:calendar|diary|reminders|tasks|to-?do list)\b"#] { while let (r,_)=find(s,x) { s.replaceSubrange(r,with:" ") } }
    s=clean(s,200)
    if let (r,_)=find(s,#"^(?:an? |another |the )?(?:new )?(?:task|event|reminder|to-?do|calendar event)\b(?: (?:to|called|named|for|about|that))?:?"#) { s.removeSubrange(r) }
    s=clean(s,200).replacingOccurrences(of:#"^(?:a|an|that|to|for|:|,) "#,with:"",options:[.regularExpression,.caseInsensitive]).trimmingCharacters(in:CharacterSet(charactersIn:" .,;:-–"))
    let title=quoted ?? s
    d.title=title.prefix(1).uppercased()+title.dropFirst()
    if from == nil && find(rest,#"\bafternoon\b"#) != nil && !d.task { from=13*60 }
    if let a=from {
        var start=at(day,a)
        if !dated && start < now { start=at(addDays(day,1),a) }  // "At 9" said in the evening means tomorrow.
        d.start=start; d.timed=true
        d.end=to.map{start.addingTimeInterval(Double($0-a)*60)} ?? start.addingTimeInterval(Double(length ?? 60)*60)
    } else {
        let n=newDraft(day,now,p)
        d.start=n.start; d.end=n.start.addingTimeInterval(Double(length ?? 60)*60); d.timed=false
    }
    d.dated=dated || from != nil
    let gaps=[d.title.isEmpty ? "a title" : "",!d.task && !dated && from == nil ? "a day" : "",!d.task && from == nil ? "a time" : ""].filter{!$0.isEmpty}
    d.note=gaps.isEmpty ? "Filled in from your request. Check it, then press Add." : "I did not find "+gaps.joined(separator:" or ")+" in your request. Check the form, then press Add."
    return d
}

// MARK: Saving

struct Target:Equatable { let id, title:String }
// Calendars or lists you can add to, the default one first.
@Diary func targets(_ task:Bool) async -> [Target] {
    let s=eventStore
    guard await canUse(task ? .reminder : .event) else { return [] }
    let first=task ? s.defaultCalendarForNewReminders() : s.defaultCalendarForNewEvents
    let all=s.calendars(for:task ? .reminder : .event).filter{$0.allowsContentModifications && $0.calendarIdentifier != first?.calendarIdentifier}.sorted{$0.title < $1.title}
    return ((first.map{[$0]} ?? [])+all).map{Target(id:$0.calendarIdentifier,title:$0.title)}
}
@Diary func save(_ d:Draft) async throws -> (Event?,TaskRow?) {
    let s=eventStore, title=clean(d.title,200), app=d.task ? "Reminders" : "Calendar"
    guard await canUse(d.task ? .reminder : .event) else { throw Problem("\(app) is not available. Check its access in System Settings, Privacy & Security.") }
    guard let c=d.target.isEmpty ? (d.task ? s.defaultCalendarForNewReminders() : s.defaultCalendarForNewEvents) : s.calendar(withIdentifier:d.target) else { throw Problem("\(app) has no \(d.task ? "list" : "calendar") to add this to. Choose a default one in its settings.") }
    if d.task {
        let r=EKReminder(eventStore:s)
        r.calendar=c; r.title=title
        if d.dated {
            r.dueDateComponents=cal.dateComponents(d.timed ? [.year,.month,.day,.hour,.minute] : [.year,.month,.day],from:d.start)
            if d.timed { r.addAlarm(EKAlarm(absoluteDate:d.start)) }  // Without this, Reminders would not notify you.
        }
        let notes=taskNotes(d); if !notes.isEmpty { r.notes=notes }
        try s.save(r,commit:true)
        return (nil,TaskRow(due:d.dated ? (d.timed ? d.start : cal.startOfDay(for:d.start)) : nil,timed:d.dated && d.timed,title:title,id:r.calendarItemIdentifier,mail:mailLink(r.notes),listID:c.calendarIdentifier))
    }
    let e=EKEvent(eventStore:s)
    e.calendar=c; e.title=title; e.startDate=d.allDay ? cal.startOfDay(for:d.start) : d.start; e.endDate=d.allDay ? cal.startOfDay(for:d.start) : d.end; e.isAllDay=d.allDay
    if !d.place.trimmingCharacters(in:.whitespaces).isEmpty { e.location=clean(d.place,200) }
    let notes=taskNotes(d); if !notes.isEmpty { e.notes=notes }
    try s.save(e,span:.thisEvent,commit:true)
    return (made(e),nil)
}
// What Add shows in the demo, where nothing is saved.
private func pretend(_ d:Draft) -> (Event?,TaskRow?) {
    if !d.task { return (Event(start:d.allDay ? cal.startOfDay(for:d.start) : d.start,end:d.allDay ? addDays(cal.startOfDay(for:d.start),1) : d.end,allDay:d.allDay,title:d.title,place:d.place),nil) }
    let due:Date?=d.dated ? (d.timed ? d.start : cal.startOfDay(for:d.start)) : nil
    return (nil,TaskRow(due:due,timed:d.dated && d.timed,title:d.title))
}
@MainActor extension Board {
    func newItem(_ d:Draft?=nil) {
        if panel != .new { back=panel == .ask || panel == .prepare ? panel : .mail }
        // What you typed is never replaced without asking. ＋ New brings it back.
        if unsaved && (d == nil || !askFirst("Replace the form you started?","What you typed in it has not been added.","Replace")) {
            withAnimation(.easeInOut(duration:0.2)) { panel = .new }
            return
        }
        draft=d ?? newDraft(day,clock,prefs); draftBase=draft
        withAnimation(.easeInOut(duration:0.2)) { panel = .new }
        loadTargets()
        if d != nil && (!draft.task || draft.dated) { go(draft.start) }  // Shows that day beside the form.
        if !draft.task { need(cal.startOfDay(for:draft.start),addDays(cal.startOfDay(for:draft.start),1)) }
    }
    func newFromEmail(_ row:MailRow,_ task:Bool) { newItem(emailDraft(row,summaries[row.id],task,day,clock,prefs)) }
    func loadTargets() {
        if demo { places=[Target(id:"",title:draft.task ? "Reminders" : "Calendar")]; return }
        places=[]
        let task=draft.task
        Task { let t=await targets(task); if draft.task == task { places=t } }
    }
    func setTask(_ on:Bool) { if draft.task != on { draft.task=on; draft.target=""; loadTargets() } }
    var clashes:[Event] { draft.task || draft.allDay ? [] : shown.filter{!$0.allDay && !$0.free && $0.start < draft.end && $0.end > draft.start} }
    var unsaved:Bool {
        func typed(_ d:Draft)->[String] { [d.title,d.place,d.userNote,"\(d.start.timeIntervalSince1970)","\(d.end.timeIntervalSince1970)"] }
        // Changed choices count too, but an empty form has nothing worth asking about.
        func chosen(_ d:Draft)->[String] { ["\(d.task)","\(d.allDay)","\(d.dated)","\(d.timed)",d.target,"\(d.withAbout)"]+d.links.map{"\($0.on)"} }
        return typed(draft) != typed(draftBase) || (!draft.title.trimmingCharacters(in:.whitespaces).isEmpty && chosen(draft) != chosen(draftBase))
    }
    // Esc and the cross ask first if you typed something. Cancel does not.
    func dismissNew() { if !unsaved || askFirst("Discard what you typed?","Nothing has been added yet.","Discard") { closeNew() } }
    func closeNew() { draftBase=draft; withAnimation(.easeInOut(duration:0.2)) { panel=back } }
    func addItem() {
        guard draft.ready else { return }
        draft.saving=true; draft.note=""
        let d=draft
        Task {
            do {
                let made=demo ? pretend(d) : try await save(d)
                if let e=made.0 { events=joinEvents(events ?? [],[e]) }
                if let t=made.1 { tasks=(tasks ?? [])+[t]; let l=d.links.filter{$0.on && safeLink($0.url) != nil}; if !l.isEmpty { taskLinks[linkKey(t)]=l }; if t.due == nil { showUndated=true } }
                if draft.key == d.key { draft.saving=false; if panel == .new { closeNew() } else { draftBase=draft } }  // Not if another form was opened meanwhile.
                if !d.task || d.dated { go(d.start) }
            } catch {
                if draft.key == d.key { draft.saving=false; draft.note="Nothing was added. "+((error as? Problem)?.description ?? error.localizedDescription) } else { fail("“\(clean(d.title,60))” was not added",error) }
            }
        }
    }
}

// MARK: The form

struct NewArea:View {
    @ObservedObject var board:Board
    var scrolls=true
    func bind<V>(_ k:WritableKeyPath<Draft,V>) -> Binding<V> { Binding(get:{ board.draft[keyPath:k] },set:{ board.draft[keyPath:k]=$0 }) }
    // Moving the start keeps the length.
    var start:Binding<Date> { Binding(get:{ board.draft.start },set:{ let gap=board.draft.end.timeIntervalSince(board.draft.start); board.draft.start=$0; board.draft.end=$0.addingTimeInterval(gap); board.need(cal.startOfDay(for:$0),addDays(cal.startOfDay(for:$0),1)) }) }
    var end:Binding<Date> { Binding(get:{ board.draft.end },set:{ board.draft.end=endTime(board.draft.start,$0); board.need(cal.startOfDay(for:board.draft.start),addDays(cal.startOfDay(for:board.draft.end),1)) }) }
    var body:some View {
        let d=board.draft
        VStack(alignment:.leading,spacing:18) {
            HStack {
                Heading(text:"New")
                Spacer()
                CloseButton { board.dismissNew() }
            }
            HStack(spacing:6) { pill("Event",!d.task) { board.setTask(false) }; pill("Task",d.task) { board.setTask(true) } }
            field(d.task ? "What needs doing?" : "What is it?",bind(\.title),d.title)
            if d.task {
                HStack(spacing:6) {
                    pill("No date",!d.dated) { board.draft.dated=false }
                    pill("Date",d.dated && !d.timed) { board.draft.dated=true; board.draft.timed=false }
                    pill("Date and time",d.dated && d.timed) { board.draft.dated=true; board.draft.timed=true }
                }
            } else { HStack(spacing:6) { pill("At a time",!d.allDay) { board.draft.allDay=false }; pill("All day",d.allDay) { board.draft.allDay=true } }; field("Place or meeting link (optional)",bind(\.place),d.place) }
            if !d.task || d.dated {
                HStack(spacing:16) {
                    picker("Day",start,.date,fmt(d.start,"dd/MM/yyyy"))
                    if d.task ? d.timed : !d.allDay { picker(d.task ? "Time" : "From",start,.hourAndMinute,fmt(d.start,"HH:mm")) }
                    if !d.task && !d.allDay { picker("To",end,.hourAndMinute,fmt(d.end,"HH:mm")) }
                }
                Small(text:fmt(d.start,"EEEE d MMMM yyyy")+(d.task ? "" : d.allDay ? ", all day" : (d.end > d.start ? ", "+lengthText(Int(d.end.timeIntervalSince(d.start)/60))+(d.end > addDays(cal.startOfDay(for:d.start),1) ? ", ends "+fmt(d.end,"EEEE") : "") : "")))
            }
            if !d.task && d.allDay && board.prefs.ignoreAllDay { Small(text:"All-day events are hidden in Settings, so it will be added to Calendar but not shown here.") }
            if board.demo == false && (d.task ? board.prefs.excludedReminderListIDs : board.prefs.excludedCalendarIDs).contains((board.places.first(where:{$0.id == d.target}) ?? board.places.first)?.id ?? "") { Small(text:"This \(d.task ? "list" : "calendar") is hidden in Settings, so it will be added but not shown here.") }
            if !d.task && !d.allDay {
                HStack(spacing:6) { ForEach([30,60,90,120],id:\.self) { m in pill(lengthText(m),d.end.timeIntervalSince(d.start) == Double(m*60)) { board.draft.end=board.draft.start.addingTimeInterval(Double(m)*60) } } }
                if d.end <= d.start { Small(text:"The end must be after the start.",colour:Look.late) }
                else if !board.known(cal.startOfDay(for:d.start)) || !board.known(cal.startOfDay(for:d.end)) { Small(text:board.missed.contains(monthStart(d.start)) || board.missed.contains(monthStart(d.end)) ? "Calendar could not be read, so overlaps are not checked." : "Checking that day for other events…") }
                else if let c=board.clashes.first { Small(text:"Overlaps with \(c.title), \(fmt(c.start,"HH:mm"))–\(fmt(c.end,"HH:mm"))"+(board.clashes.count > 1 ? " and \(board.clashes.count-1) more." : "."),colour:Look.late) }
            }
            Group {
                if scrolls { TextField("Notes (optional)",text:bind(\.userNote),axis:.vertical).textFieldStyle(.plain).lineLimit(2...5) }
                else { Text(d.userNote.isEmpty ? "Notes (optional)" : d.userNote).foregroundColor(d.userNote.isEmpty ? .secondary : .primary).frame(maxWidth:.infinity,minHeight:34,alignment:.topLeading) }
            }.font(.system(size:14)).padding(.horizontal,10).padding(.vertical,8).background(RoundedRectangle(cornerRadius:8).fill(Look.elevated)).overlay(RoundedRectangle(cornerRadius:8).strokeBorder(Look.line))
            DraftSources(board:board)
            if let now=board.places.first(where:{$0.id == d.target}) ?? board.places.first {
                Button { popUp("",board.places.map{MenuLine(label:$0.title,ticked:$0 == now)}) { board.draft.target=board.places[$0].id } } label: {
                    HStack(spacing:5) { Text((d.task ? "List: " : "Calendar: ")+now.title); Image(systemName:"chevron.down").font(.system(size:9,weight:.semibold)) }.font(.system(size:13)).foregroundColor(.secondary).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(board.places.count < 2)
            }
            HStack(spacing:12) {
                Button(d.saving ? "Adding…" : (d.task ? "Add task" : "Add event")) { board.addItem() }.buttonStyle(PillStyle(colour:Look.blue,filled:true)).disabled(!d.ready).opacity(d.ready ? 1 : 0.45)
                Button("Cancel") { board.closeNew() }.buttonStyle(PillStyle(colour:.secondary))
            }
            if !d.note.isEmpty { Text(d.note).font(.system(size:13)).foregroundColor(.secondary).fixedSize(horizontal:false,vertical:true) }
        }.frame(maxWidth:.infinity,alignment:.topLeading)
    }
    func pill(_ s:String,_ on:Bool,_ act:@escaping ()->Void) -> some View { Button(s,action:act).buttonStyle(PillStyle(colour:on ? Look.blue : .secondary,filled:on)) }
    @ViewBuilder func field(_ hint:String,_ b:Binding<String>,_ now:String) -> some View {
        Group {
            if scrolls { TextField(hint,text:b).textFieldStyle(.plain).onSubmit { board.addItem() } }
            else { Text(now.isEmpty ? hint : now).foregroundColor(now.isEmpty ? .secondary : .primary).frame(maxWidth:.infinity,alignment:.leading) }
        }.font(.system(size:14)).padding(.horizontal,10).padding(.vertical,8).background(RoundedRectangle(cornerRadius:8).fill(Look.elevated)).overlay(RoundedRectangle(cornerRadius:8).strokeBorder(Look.line))
    }
    @ViewBuilder func picker(_ name:String,_ b:Binding<Date>,_ part:DatePickerComponents,_ now:String) -> some View {
        VStack(alignment:.leading,spacing:4) {
            Small(text:name)
            if scrolls { DatePicker(name,selection:b,displayedComponents:part).labelsHidden().datePickerStyle(.field).fixedSize() }
            else { Text(now).font(.system(size:13).monospacedDigit()).padding(.horizontal,6).padding(.vertical,3).overlay(RoundedRectangle(cornerRadius:4).strokeBorder(Look.line)) }
        }
    }
}

// MARK: Checks

func newItemTest(_ check:(Bool,String) throws -> Void) throws {
    let now=demoMoment(), p=Prefs()  // Monday 8 February 2027, 10:10.
    func say(_ s:String)->String {
        guard let d=readDraft(s,now,p) else { return "no" }
        return (d.task ? "T " : "E ")+d.title+" | "+(d.task && !d.dated ? "none" : fmt(d.start,"d MMM")+(d.timed ? fmt(d.start," HH:mm")+(d.task ? "" : fmt(d.end,"-HH:mm")) : ""))
    }
    let cases=["Add lunch with Ana on Friday at 1pm":"E Lunch with Ana | 12 Feb 13:00-14:00","Remind me to call Mark tomorrow at 3":"T Call Mark | 9 Feb 15:00","add a task to submit expenses by Thursday":"T Submit expenses | 11 Feb",
        "Create an event called \"Budget 2 to 3\" on 20 February from 2 to 3:30pm":"E Budget 2 to 3 | 20 Feb 14:00-15:30","Schedule a meeting with Li next Tuesday 14:00-15:00":"E Meeting with Li | 16 Feb 14:00-15:00","Can you add PhD supervision tomorrow at 11 for 90 minutes?":"E PhD supervision | 9 Feb 11:00-12:30",
        "Put dentist in my calendar on Wednesday at 9:30":"E Dentist | 10 Feb 09:30-10:30","new task: read chapters 2-3":"T Read chapters 2-3 | none","Add viva on 3 March 11 to 1pm":"E Viva | 3 Mar 11:00-13:00","Remind me to buy milk":"T Buy milk | none","Add coffee at 9":"E Coffee | 9 Feb 09:00-10:00","Add training on Thursday":"E Training | 11 Feb","Block two hours for grant writing on Wednesday afternoon":"E Grant writing | 10 Feb 13:00-15:00","Remind me to send the tables by the end of the week":"T Send the tables | 14 Feb","Add up my meetings this week":"no",
        "What is on tomorrow?":"no","When can I book a meeting?":"no","schedule for tomorrow":"no","Did I add the meeting?":"no","What did Mark add to the paper?":"no","Which tasks are due?":"no"]
    for (q,want) in cases { try check(say(q) == want,"“\(q)” gave \(say(q))") }
    try check(readDraft("Add training on Thursday",now,p)!.note.contains("a time") && readDraft("Add",now,p)?.ready == false,"missing details")
    let a=newDraft(addDays(now,2),now,p), b=newDraft(now,now,p), c=newDraft(addDays(now,-5),now,p)
    try check(fmt(a.start,"d HH:mm") == "10 09:00" && fmt(b.start,"d HH:mm") == "8 10:30" && c.start == b.start,"starting times")
}
