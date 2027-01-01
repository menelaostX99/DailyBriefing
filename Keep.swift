import AppKit
import EventKit
import SwiftUI

// What you can do with an answer: make a task that links to its sources, or save it for later.

// MARK: Links in tasks

struct TaskLink:Codable,Equatable { var title:String, url:String, on=true }
// Only links to emails, events and reminders are ever opened, and only in the exact form this app writes.
func safeLink(_ s:String) -> URL? {
    let id=#"[A-Za-z0-9._~%-]+"#
    guard s.count < 1000, s.range(of:#"^(message://%3C[A-Za-z0-9._~@$=+%-]+%3E|ical://ekevent/(\d{8}T\d{6}Z/)?"#+id+#"\?method=show&options=more|x-apple-reminderkit://REMCDReminder/"#+id+#")$"#,options:.regularExpression) != nil else { return nil }
    return URL(string:s)
}
func linkTitle(_ i:Item) -> String { clean((i.from.isEmpty ? "" : i.from+": ")+i.title,120)+" ("+i.when+")" }
// The notes hold the answer, if wanted, then each source with its link on the next line.
func taskNotes(_ d:Draft) -> String {
    let about=d.withAbout ? d.about.trimmingCharacters(in:.whitespacesAndNewlines) : ""
    let list=d.links.filter{$0.on}.map{"• "+$0.title+($0.url.isEmpty ? "" : "\n"+$0.url)}.joined(separator:"\n")
    return [d.userNote.trimmingCharacters(in:.whitespacesAndNewlines),about,list].filter{!$0.isEmpty}.joined(separator:"\n\n")
}
func readLinks(_ notes:String) -> [TaskLink] {
    let lines=notes.components(separatedBy:.newlines).map{$0.trimmingCharacters(in:.whitespaces)}
    var out=[TaskLink]()
    for (k,l) in lines.enumerated() where safeLink(l) != nil && !out.contains(where:{$0.url == l}) {
        let before=k > 0 && safeLink(lines[k-1]) == nil ? lines[k-1].replacingOccurrences(of:"• ",with:"") : ""
        out.append(TaskLink(title:before.isEmpty ? (l.hasPrefix("message") ? "Email" : (l.hasPrefix("ical") ? "Event" : "Reminder")) : clean(before,120),url:l))
    }
    return out
}
func linkKey(_ t:TaskRow) -> String { t.id.isEmpty ? "title:"+t.title : t.id }
// The links in the notes of open tasks. Nothing else in the notes is kept.
@Diary func openTaskLinks() async -> [String:[TaskLink]] {
    guard await canUse(.reminder) else { return [:] }
    let p=eventStore.predicateForIncompleteReminders(withDueDateStarting:nil,ending:nil,calendars:nil)
    return await withCheckedContinuation { c in
        eventStore.fetchReminders(matching:p) { list in
            var out=[String:[TaskLink]]()
            for r in list ?? [] { let l=readLinks(r.notes ?? ""); if !l.isEmpty { out[r.calendarItemIdentifier]=l } }
            c.resume(returning:out)
        }
    }
}

// MARK: Saved answers

struct Kept:Codable,Identifiable {
    struct Entry:Codable { let kind:Int, title, when, from, url:String }
    var id:UUID, saved:Date, question, answer, note:String, ai:Bool, items:[Entry]
    var pinned:Bool?, by:String?  // Absent in files saved by earlier versions.
    init(_ t:Turn,_ now:Date) {
        id=t.id; saved=now; question=t.question; answer=t.answer; note=t.note; ai=t.ai; by=t.by.isEmpty ? nil : t.by
        items=t.items.map{Entry(kind:$0.kind == .event ? 0 : ($0.kind == .task ? 1 : 2),title:$0.title,when:$0.when,from:$0.from,url:$0.open?.absoluteString ?? "")}
    }
    var turn:Turn {
        var t=Turn(question:question)
        t.id=id; t.answer=answer; t.note=note; t.ai=ai; t.by=by ?? ""
        t.items=items.map{Item(kind:$0.kind == 0 ? .event : ($0.kind == 1 ? .task : .mail),title:$0.title,when:$0.when,line:"",open:safeLink($0.url),from:$0.from)}
        return t
    }
}
// Not in the cache folder, which macOS may empty.
let keptFile=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("local.dailybriefing.reader/answers.json")
// A file that cannot be read is set aside, never overwritten.
func readKept(_ f:URL) -> [Kept] {
    guard let d=try? Data(contentsOf:f) else { return [] }
    if let k=try? JSONDecoder().decode([Kept].self,from:d) { return k }
    try? FileManager.default.moveItem(at:f,to:f.deletingLastPathComponent().appendingPathComponent("answers-unreadable-\(Int(Date().timeIntervalSince1970)).json"))
    return []
}
func writeKept(_ k:[Kept],_ f:URL) throws {
    let m=FileManager.default, folder=f.deletingLastPathComponent()
    if k.isEmpty { if m.fileExists(atPath:f.path) { try m.removeItem(at:f) }; return }
    try m.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
    try JSONEncoder().encode(k).write(to:f,options:.atomic)
    try m.setAttributes([.posixPermissions:0o600],ofItemAtPath:f.path)
}
// Pinned answers first, then the newest. Every word searched for must appear in the question, the answer or a source.
func keptList(_ k:[Kept],_ search:String) -> [Kept] {
    let words=search.lowercased().split(separator:" ").map(String.init)
    return k.filter{ x in let all=([x.question,x.answer]+x.items.flatMap{[$0.title,$0.from]}).joined(separator:" ").lowercased(); return words.allSatisfy(all.contains) }
        .sorted{ ($0.pinned == true ? 1 : 0,$0.saved) > ($1.pinned == true ? 1 : 0,$1.saved) }
}
// An answer as Markdown text, with its sources numbered as in the answer.
func markdownExport(_ t:Turn,_ now:Date) -> String {
    func safe(_ s:String)->String {
        s.replacingOccurrences(of:#"([\\*`\[\]<>!])"#,with:#"\\$1"#,options:.regularExpression)
            .replacingOccurrences(of:#"(?i)\b(https?|ftp)://"#,with:#"$1\\://"#,options:.regularExpression).replacingOccurrences(of:#"(?i)\bwww\."#,with:#"www\\."#,options:.regularExpression)  // Otherwise many apps turn a bare address into a link.
    }
    // Everything but the source numbers is made harmless, so a quoted email cannot add a link or load a picture where this is pasted.
    func line(_ s:String)->String { safe(s).replacingOccurrences(of:#"(?<!!)\\\[(\d+(?:, ?\d+)*)\\\](?![(\[:])"#,with:"[$1]",options:.regularExpression) }
    let heads=Set(sections.map{$0.1}), lines=t.answer.components(separatedBy:"\n").map{$0.trimmingCharacters(in:.whitespaces)}, parted=lines.contains(where:heads.contains)
    let body=lines.map{ l in l.isEmpty ? "" : (heads.contains(l) ? "## "+l+"\n" : (parted || lines.filter{!$0.isEmpty}.count > 1 ? "- "+line(l) : line(l))) }.joined(separator:"\n")
    let list=t.items.enumerated().map{"\($0+1). "+($1.from.isEmpty ? "" : "**\(safe($1.from))** — ")+safe($1.title)+" ("+safe($1.when)+")"}
    return (["# "+safe(clean(t.question,300)),"*"+fmt(now,"d MMMM yyyy, HH:mm")+"*",body.trimmingCharacters(in:.whitespacesAndNewlines)]+(list.isEmpty ? [] : ["## "+(t.ai ? "Sources" : "Items")+"\n\n"+list.joined(separator:"\n")])).filter{!$0.isEmpty}.joined(separator:"\n\n")+"\n"
}
// A Prepare result as one answer, so it can be saved or turned into a task in the same way.
func briefTurn(_ p:Prep) -> Turn {
    var t=Turn(question:(p.event.map{$0.title+": "} ?? "")+"emails with "+p.who)
    t.id=p.id; t.question=t.question.prefix(1).uppercased()+t.question.dropFirst()
    let items=p.letters.map(item)
    guard let b=p.brief else { t.answer="Emails found"; t.items=items.reversed(); return t }
    let order=b.points.flatMap{$0.from}.reduce(into:[Int]()) { if !$0.contains($1) { $0.append($1) } }
    t.answer=sections.compactMap{ s in
        let l=b.points.filter{$0.label == s.0}.map{ x in (x.label == "AGREED" ? x.text : "“\(x.text)”")+" "+x.from.map{"[\(order.firstIndex(of:$0)!+1)]"}.joined() }
        return l.isEmpty ? nil : s.1+"\n"+l.joined(separator:"\n")
    }.joined(separator:"\n\n")
    if b.points.isEmpty { t.answer="Nothing agreed or outstanding was found." }
    t.items=b.points.isEmpty ? items.reversed() : order.map{items[$0-1]}; t.ai = !b.points.isEmpty; t.by=p.by
    t.note=p.note.trimmingCharacters(in:CharacterSet(charactersIn:". "))
    return t
}
func followUpDraft(_ t:Turn,_ day:Date,_ now:Date,_ p:Prefs) -> Draft {
    var d=newDraft(day,now,p)
    d.task=true; d.dated=false
    if let f=t.items.first { d.title="Follow up: "+clean(f.title.replacingOccurrences(of:#"^(\s*(re|fw|fwd)\s*:)+\s*"#,with:"",options:[.regularExpression,.caseInsensitive]),120) }
    d.about=String(t.answer.replacingOccurrences(of:#"\s*\[\d+\]"#,with:"",options:.regularExpression).components(separatedBy:"\n").map{clean($0,400)}.joined(separator:"\n").prefix(1500))
    d.withAbout=t.ai
    d.links=t.items.prefix(20).map{TaskLink(title:linkTitle($0),url:$0.open?.absoluteString ?? "")}
    return d
}
@MainActor extension Board {
    func isKept(_ t:Turn) -> Bool { kept.contains{$0.id == t.id} }
    func loadKept() { if !demo && !keptRead { kept=readKept(keptFile); keptRead=true } }
    func keep(_ t:Turn) {
        loadKept()
        let old=kept
        kept=isKept(t) ? kept.filter{$0.id != t.id} : [Kept(t,clock)]+kept
        if demo { return }
        do { try writeKept(kept,keptFile) } catch { kept=old; fail("The answer was not saved",error) }
    }
    func pin(_ k:Kept) {
        let old=kept
        kept=kept.map{ var x=$0; if x.id == k.id { x.pinned=x.pinned == true ? nil : true }; return x }
        if demo { return }
        do { try writeKept(kept,keptFile) } catch { kept=old; fail("The answer was not pinned",error) }
    }
    func copy(_ t:Turn) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(markdownExport(t,clock),forType:.string)
        copied=t.id
        Task { try? await Task.sleep(nanoseconds:1_800_000_000); if copied == t.id { copied=nil } }
    }
    func removeKept(_ k:Kept) { if demo || confirm("Remove this saved answer?","“\(clean(k.question,120))”\nThe emails, events and tasks it links to stay as they are.","Remove") { keep(k.turn) } }
    func links(_ t:TaskRow) -> [TaskLink] { taskLinks[linkKey(t)] ?? (safeLink(t.mail) == nil ? [] : [TaskLink(title:"Email",url:t.mail)]) }
    func openLinks(_ t:TaskRow) {
        let l=links(t)
        func go(_ k:Int) { if !demo, let u=safeLink(l[k].url) { if u.scheme == "message" { openMessage(u) } else { NSWorkspace.shared.open(u) } } }
        if l.count == 1 { go(0) } else { popUp("Open:",l.map{MenuLine(label:$0.title)}) { go($0) } }
    }
}

// MARK: Views

struct AnswerActions:View {
    @ObservedObject var board:Board
    let turn:Turn
    var body:some View {
        HStack(spacing:8) {
            Button("＋ Task") { board.newItem(followUpDraft(turn,board.day,board.clock,board.prefs)) }.buttonStyle(PillStyle(colour:Look.blue)).help("Make a task with links to these sources")
            Button(board.isKept(turn) ? "Saved ✓" : "Save") { if board.isKept(turn), let k=board.kept.first(where:{$0.id == turn.id}) { board.removeKept(k) } else { board.keep(turn) } }
                .buttonStyle(PillStyle(colour:board.isKept(turn) ? Look.lavender : .secondary)).help(board.isKept(turn) ? "Saved in Ask. Click to remove it." : "Keep this answer under Saved, in Ask")
            Button(board.copied == turn.id ? "Copied ✓" : "Copy Markdown") { board.copy(turn) }.buttonStyle(PillStyle(colour:board.copied == turn.id ? Look.mint : .secondary)).help("Copy this answer and its sources as text")
        }
    }
}
struct KeptList:View {
    @ObservedObject var board:Board
    var scrolls=true
    var body:some View {
        let list=keptList(board.kept,board.keptQuery)
        VStack(alignment:.leading,spacing:0) {
            if board.kept.count > 1 || !board.keptQuery.isEmpty {
                HStack(spacing:7) {
                    Image(systemName:"magnifyingglass").font(.system(size:12)).foregroundColor(.secondary)
                    if scrolls { TextField("Search saved answers…",text:$board.keptQuery).textFieldStyle(.plain) } else { Text("Search saved answers…").foregroundColor(.secondary); Spacer() }
                }.font(.system(size:13)).padding(.horizontal,10).padding(.vertical,7).background(RoundedRectangle(cornerRadius:8).fill(Look.elevated)).overlay(RoundedRectangle(cornerRadius:8).strokeBorder(Look.line)).padding(.bottom,6)
                if list.isEmpty { Small(text:"No saved answer contains that.").padding(.vertical,10) }
            }
            if board.kept.isEmpty { Small(text:"Nothing saved yet. Press Save under an answer to keep it here.") }
            ForEach(Array(list.enumerated()),id:\.element.id) { n,k in
                if n > 0 { Rule() }
                VStack(alignment:.leading,spacing:12) {
                    HStack(alignment:.top,spacing:8) {
                    Button { withAnimation(.easeInOut(duration:0.2)) { board.openKept=board.openKept == k.id ? nil : k.id } } label: {
                        HStack(alignment:.top,spacing:10) {
                            VStack(alignment:.leading,spacing:3) {
                                Text(k.question).font(.system(size:14,weight:.medium)).lineLimit(2).multilineTextAlignment(.leading)
                                Small(text:"Saved "+fmt(k.saved,"d MMM yyyy, HH:mm")+" · "+plural(k.items.count,"source"))
                            }
                            Spacer(minLength:0)
                            Image(systemName:board.openKept == k.id ? "chevron.up" : "chevron.down").font(.system(size:10,weight:.semibold)).foregroundColor(.secondary).padding(.top,4)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    Button { smoothly { board.pin(k) } } label: { Image(systemName:k.pinned == true ? "pin.fill" : "pin").font(.system(size:12)).foregroundColor(k.pinned == true ? Look.lavender : .secondary).frame(width:20,height:20).contentShape(Rectangle()) }
                        .buttonStyle(.plain).help(k.pinned == true ? "Unpin" : "Keep at the top").accessibilityLabel(k.pinned == true ? "Unpin" : "Pin")
                    }
                    if board.openKept == k.id { TurnView(board:board,turn:k.turn,asked:false) }
                }.padding(.vertical,12)
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}
struct DraftSources:View {
    @ObservedObject var board:Board
    var body:some View {
        let d=board.draft
        if !d.links.isEmpty || !d.about.isEmpty {
            VStack(alignment:.leading,spacing:8) {
                Small(text:"Add to its notes")
                if !d.about.isEmpty { tick(d.withAbout,d.fromMail ? "The summary" : "The answer") { board.draft.withAbout.toggle() } }
                ForEach(Array(d.links.enumerated()),id:\.offset) { k,l in tick(l.on,l.title+(l.url.isEmpty ? ", no link" : "")) { board.draft.links[k].on.toggle() } }
                if d.links.count > 2 {
                    let all=d.links.allSatisfy{$0.on}
                    Button(all ? "Untick all sources" : "Tick all sources") { for k in board.draft.links.indices { board.draft.links[k].on = !all } }.buttonStyle(.plain).font(.system(size:12)).foregroundColor(Look.blue)
                }
                Small(text:"If your \(d.task ? "Reminders" : "Calendar") account syncs, these notes sync with it.").opacity(0.85)
            }
        }
    }
    func tick(_ on:Bool,_ s:String,_ act:@escaping ()->Void) -> some View {
        Button(action:act) {
            HStack(alignment:.firstTextBaseline,spacing:8) {
                Image(systemName:on ? "checkmark.circle.fill" : "circle").font(.system(size:14)).foregroundColor(on ? Look.blue : .secondary)
                Text(s).font(.system(size:13)).lineLimit(2).multilineTextAlignment(.leading)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: Checks

func keepTest(_ check:(Bool,String) throws -> Void) throws {
    let now=demoMoment(), mails=summaryExamples(now).prefix(2).map{ r -> Item in var c=r; c.link=r.id+"@demo.example"; return item(c) }
    var e=demoWeek(now).0[1]; e.id="A/B"
    var t=Turn(question:"I mentioned something about a proposal?")
    t.answer="Confirm the room [1].\nRead Section 3 [2][3]"; t.items=mails+[item(e)]; t.ai=true
    var d=followUpDraft(t,now,now,Prefs())
    try check(d.task && !d.dated && d.title == "Follow up: Room for Thursday" && d.about == "Confirm the room.\nRead Section 3" && d.links.count == 3,"task from an answer: \(d.title) / \(d.about)")
    d.links[0].on=false
    let l=readLinks(taskNotes(d))
    try check(l.count == 2 && l[0].url == "message://%3CM02@demo.example%3E" && l[0].title.hasPrefix("Priya Example: Draft paper") && l[1].url.hasPrefix("ical://ekevent/A%2FB"),"only ticked sources are linked")
    d.withAbout=false
    try check(!taskNotes(d).contains("Confirm") && taskNotes(newDraft(now,now,Prefs())).isEmpty,"answer left out")
    try check(readLinks("See\nhttps://example.com\nfile:///etc\nmessage://evil\njavascript:x").isEmpty && readLinks("Email from Li\nmessage://%3Ca@b%3E\nmessage://%3Ca@b%3E").map{$0.title} == ["Email from Li"],"other links ignored")
    let f=FileManager.default.temporaryDirectory.appendingPathComponent("briefing-test-\(UUID().uuidString)/answers.json"), folder=f.deletingLastPathComponent()
    defer { try? FileManager.default.removeItem(at:folder) }
    try writeKept([Kept(t,now)],f)
    let back=readKept(f).first?.turn, mode=(try FileManager.default.attributesOfItem(atPath:f.path)[.posixPermissions] as? Int)
    try check(back?.id == t.id && back?.answer == t.answer && back?.items.map{$0.open} == t.items.map{$0.open} && back?.items.map{$0.from} == t.items.map{$0.from} && mode == 0o600,"saved answer read back")
    try Data("broken".utf8).write(to:f)
    try check(readKept(f).isEmpty && (try FileManager.default.contentsOfDirectory(atPath:folder.path)).contains{$0.hasPrefix("answers-unreadable")},"unreadable file kept aside")
    try writeKept([],f)
    var p=Prep(); p.who="Mark Ellis"; p.letters=demoLetters(now); p.brief=Brief(points:[Point(label:"AGREED",text:"Aim for March",from:[1,2]),Point(label:"YOU",text:"I will check the list.",from:[4])])
    let b=briefTurn(p)
    try check(b.answer == "Previously agreed\nAim for March [1][2]\n\nYour outstanding commitments\n“I will check the list.” [3]" && b.items.count == 3 && b.id == p.id && followUpDraft(b,now,now,Prefs()).about.contains("Aim for March\n\nYour"),"Prepare result as an answer: \(followUpDraft(b,now,now,Prefs()).about)")
}
