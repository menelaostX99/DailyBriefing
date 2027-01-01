import AppKit
import CryptoKit
import NaturalLanguage
import Security
import SwiftUI

// My Writing Style, the optional part. It learns from sent mail only after you press Build, and from an edit only after you save it.
// What is kept stays on this Mac, encrypted, with its key in the keychain. Emails are read, counted and dropped. Only an excerpt you keep is stored.

struct SentMail { let date:Date, account:String, to:[String], subject, body:String, cut:Bool }
struct StyleGroup:Codable, Equatable { var name="", guessed=true, count=0, mean=0.0, median=0, openings=[String:Int](), closings=[String:Int](), short=0
    var enough:Bool { count >= fewest }
}
struct StyleExample:Codable, Equatable, Identifiable { var id=UUID(), purpose="", group="", text="", date=Date(), account="", cloud=false }
struct StyleEdit:Codable, Equatable, Identifiable { var id=UUID(), before="", after="", note="", date=Date(), account="" }
struct Learned:Codable, Equatable {
    var built:Date?, months=12, accounts=[String](), read=0, used=0, left=[String:Int]()
    var groups=[StyleGroup](), purposes=[StyleGroup](), phrases=[String:Int](), contractions=0
    var examples=[StyleExample](), edits=[StyleEdit]()
    var empty:Bool { built == nil && examples.isEmpty && edits.isEmpty }
}
let sentMost=600  // Enough to describe how you write, and it keeps the wait short.
let fewest=10   // Below this a group says too little to describe.

// MARK: Reading and counting

func readSent(_ raw:String) throws -> (mail:[SentMail],skipped:Int,next:Int,total:Int) {
    let rows=raw.trimmingCharacters(in:.newlines).components(separatedBy:"\u{1E}").map{$0.components(separatedBy:"\u{1F}")}
    guard let c=rows.first, c.count == 4, c[0] == "counts", let skipped=Int(c[1]), let next=Int(c[2]), let total=Int(c[3]) else { throw Problem("Mail returned something unexpected, so nothing was learned.") }
    return (try rows.dropFirst().map{ r in
        guard r.count == 6, let d=stampDate(r[0]) else { throw Problem("Mail returned something unexpected, so nothing was learned.") }
        return SentMail(date:d,account:r[1],to:r[2].components(separatedBy:",").filter{!$0.isEmpty},subject:r[3],body:r[4],cut:r[5] == "1")
    },skipped,next,total)
}
struct Own:Equatable { var opening="", body="", closing="" }
// Only your own words: no quoted history, no signature block. Nil when someone else's words cannot be told apart from yours.
func ownWords(_ raw:String,_ subject:String="") -> Own? {
    let all=raw.replacingOccurrences(of:"\r\n",with:"\n").components(separatedBy:CharacterSet(charactersIn:"\n\r\u{2028}\u{2029}\u{0B}")).map{$0.replacingOccurrences(of:"\u{A0}",with:" ").trimmingCharacters(in:.whitespaces)}
    var l=withoutHistory(all,subject)
    if l.contains(where:{ $0.hasPrefix(">") || hit($0,#"^on .{6,250} wrote:$|^\*?from:\*? |original message|^begin forwarded message"#) }) { return nil }
    l=Array(l.drop{$0.isEmpty})
    var o=Own()
    if let f=l.first, f.count < 45, hit(f,#"^(hi|hello|dear|hey|good (morning|afternoon|evening))\b[^.?]*[,!]?$"#) { o.opening=f.components(separatedBy:CharacterSet(charactersIn:" ,!"))[0].capitalized; l.removeFirst() }
    if let k=l.indices.first(where:{ k in (l[k] == "--" || hit(l[k],signOff) || hit(l[k],#"^(all the (very )?best|(kindest|warmest) regards)[,.!]*$"#)) && (l[(k+1)...].first{!$0.isEmpty}.map{$0.count <= 60} ?? true) }) {
        if l[k] != "--" { o.closing=l[k].trimmingCharacters(in:CharacterSet(charactersIn:" ,.!")) }
        l=Array(l[..<k])
    }
    o.body=l.filter{!hit($0,legal)}.joined(separator:"\n").replacingOccurrences(of:#"\n{3,}"#,with:"\n\n",options:.regularExpression).trimmingCharacters(in:.whitespacesAndNewlines)
    return o
}
func purpose(_ s:String) -> String {
    for (p,w) in [("Apology",#"\b(sorry|apolog\w+)\b"#),("Refusal",#"\b(unfortunately|can't|cannot|won't|unable to|not able to|i'm afraid|have to decline)\b"#),("Scheduling",#"\b(monday|tuesday|wednesday|thursday|friday|meet|meeting|call|slot|calendar|available|availability|reschedule)\b"#),
                  ("Request",#"\b(could you|can you|would you|please|any chance|would it be possible)\b"#),("Thanks",#"\b(thanks|thank you|many thanks|appreciated|cheers)\b"#)] where hit(s.replacingOccurrences(of:"’",with:"'"),w) { return p }
    return "Other"
}
private func wordsIn(_ s:String) -> [String] { s.components(separatedBy:CharacterSet.whitespacesAndNewlines).filter{$0.rangeOfCharacter(from:.alphanumerics) != nil} }
private func english(_ s:String) -> Bool { let r=NLLanguageRecognizer(); r.processString(s); guard let l=r.dominantLanguage, s.count > 40 else { return true }; return l == .english }
// Counts everything in one go. "known" gives the kind of contact you chose for an address. The second part holds excerpts for you to look through, and is never saved by itself.
func learn(_ mail:[SentMail],_ known:(String)->String?) -> (Learned,[StyleExample]) {
    var out=Learned(), lengths=[String:[Int]](), groups=[String:StyleGroup](), phrases=[String:Int](), seen=Set<String>(), picks=[StyleExample]()
    out.read=mail.count
    func leave(_ why:String) { out.left[why,default:0] += 1 }
    for m in mail.sorted(by:{$0.date > $1.date}) {
        if hit(m.subject,#"^\s*(fw|fwd)\s*:"#) { leave("forwarded"); continue }
        if m.to.count > 8 || hit(m.subject,#"^(accepted|declined|tentative|automatic reply|out of office|read):"#) || m.to.contains(where:{hit($0,#"^(no-?reply|donotreply|mailer-daemon)"#)}) { leave("bulk or automatic"); continue }
        if isSensitive(m.subject,m.body) || isPrivate(m.subject,m.body) { leave("sensitive or private"); continue }
        guard let o=ownWords(m.body,m.subject) else { leave("your words could not be told apart from quoted text"); continue }
        let w=wordsIn(o.body)
        if w.isEmpty || m.cut { leave(m.cut ? "too long" : "no text"); continue }
        if !english(o.body) { leave("not in English"); continue }
        if !seen.insert(w.joined(separator:" ").lowercased()).inserted { leave("duplicates"); continue }
        out.used += 1
        let who=m.to.count == 1 ? known(m.to[0]) : nil, g=who ?? (o.opening == "Dear" ? "More formal" : (o.opening.isEmpty ? "No greeting" : "Less formal")), why=purpose(o.body), plain=o.body.replacingOccurrences(of:"’",with:"'")
        for (k,guess) in [("g "+g,who == nil),("p "+why,true)] {
            var s=groups[k] ?? StyleGroup(name:String(k.dropFirst(2)),guessed:guess)
            s.count += 1; s.openings[o.opening.isEmpty ? "none" : o.opening,default:0] += 1; s.closings[o.closing.isEmpty ? "none" : o.closing,default:0] += 1
            if hit(plain,#"\b\w+'(m|s|re|ll|ve|d|t)\b"#) { s.short += 1 }
            groups[k]=s; lengths[k,default:[]].append(w.count)
        }
        if hit(plain,#"\b\w+'(m|s|re|ll|ve|d|t)\b"#) { out.contractions += 1 }
        // Runs of three ordinary words. A capital inside a sentence or a number can be a name or a fact, so those are left out.
        var here=Set<String>()
        for s in o.body.components(separatedBy:CharacterSet(charactersIn:".!?,;:()\n")) {
            let t=wordsIn(s); if t.count < 3 { continue }
            for i in 0...(t.count-3) { let p=Array(t[i..<(i+3)]); if p.enumerated().allSatisfy({ n,x in x.rangeOfCharacter(from:.decimalDigits) == nil && (x.first!.isLowercase || (i+n == 0) || hit(x,"^I($|['’])")) && !x.contains("@") && !x.contains("/") }) { here.insert(p.joined(separator:" ").lowercased()) } }
        }
        for p in here { phrases[p,default:0] += 1 }
        if (4...110).contains(w.count), picks.filter({$0.purpose == why}).count < 3, !institutional(o.body) {
            picks.append(StyleExample(purpose:why,group:g,text:cloudText(o.body),date:m.date,account:m.account))
        }
    }
    for (k,var s) in groups { let n=lengths[k]!.sorted(); s.mean=Double(n.reduce(0,+))/Double(n.count); s.median=n.count%2 == 1 ? n[n.count/2] : (n[n.count/2-1]+n[n.count/2])/2; if k.hasPrefix("g ") { out.groups.append(s) } else { out.purposes.append(s) } }
    out.groups.sort{($0.count,$1.name) > ($1.count,$0.name)}; out.purposes.sort{($0.count,$1.name) > ($1.count,$0.name)}
    let often=max(3,Int((Double(out.used)*0.02).rounded(.up)))
    out.phrases=Dictionary(uniqueKeysWithValues:phrases.filter{$0.value >= often}.sorted{($0.value,$1.key) > ($1.value,$0.key)}.prefix(12).map{($0.key,$0.value)})
    return (out,picks)
}
func shares(_ d:[String:Int],_ n:Int,_ most:Int=3) -> String { d.sorted{($0.value,$1.key) > ($1.value,$0.key)}.prefix(most).map{"\($0.key) \($0.value) of \(n)"}.joined(separator:", ") }

// MARK: Keeping it

let styleFile=keptFile.deletingLastPathComponent().appendingPathComponent("style.sealed")
// A key of its own, in the login keychain of this Mac only.
struct StyleVault {
    var read:()throws->Data?={
        var out:CFTypeRef?
        let s=SecItemCopyMatching(StyleVault.item.merging([kSecReturnData as String:true,kSecMatchLimit as String:kSecMatchLimitOne]){$1} as CFDictionary,&out)
        if s == errSecItemNotFound { return nil }
        guard s == errSecSuccess, let d=out as? Data, d.count == 32 else { throw Problem("macOS did not give access to the key for your writing style. Unlock the keychain and allow access, then try again.") }
        return d
    }
    var save:(Data)throws->Void={ d in
        let s=SecItemAdd(StyleVault.item.merging([kSecValueData as String:d,kSecAttrLabel as String:"Daily Briefing (writing style)"]){$1} as CFDictionary,nil)
        guard s == errSecSuccess else { throw Problem("macOS did not save the key for your writing style (\(s)).") }
    }
    var remove:()->Void={ SecItemDelete(StyleVault.item as CFDictionary) }
    static let item:[String:Any]=[kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"DailyBriefing-Style",kSecAttrAccount as String:NSUserName(),kSecAttrSynchronizable as String:false]
}
struct StyleStore {
    var file=styleFile, vault=StyleVault()
    func load() throws -> Learned {
        guard let d=try? Data(contentsOf:file) else { return Learned() }
        guard let k=try vault.read(), let box=try? AES.GCM.SealedBox(combined:d), let p=try? AES.GCM.open(box,using:SymmetricKey(data:k)), let l=try? JSONDecoder().decode(Learned.self,from:p) else { throw Problem("What was learned about your writing could not be opened. The supplied profile still works. Delete the learned profile to start again.") }
        return l
    }
    // Never writes over something it could not read.
    func save(_ l:Learned) throws {
        if l.empty { erase(); return }
        _=try load()
        var k=try vault.read()
        if k == nil { k=SymmetricKey(size:.bits256).withUnsafeBytes{Data($0)}; try vault.save(k!) }
        writePrivate(try AES.GCM.seal(JSONEncoder().encode(l),using:SymmetricKey(data:k!)).combined!,file)
        guard (try? load()) == l else { throw Problem("What was learned could not be saved.") }
    }
    func erase() { try? FileManager.default.removeItem(at:file); vault.remove() }
}

// MARK: The window's part

// The sentences that differ, and nothing else.
func sentenceChange(_ a:String,_ b:String) -> (String,String) {
    func parts(_ s:String) -> [String] { s.replacingOccurrences(of:#"(?<=[.!?])\s+|\n+"#,with:"\u{1}",options:.regularExpression).components(separatedBy:"\u{1}").filter{!$0.isEmpty} }
    var x=parts(bodyOnly(a)), y=parts(bodyOnly(b))
    while let p=x.first, p == y.first { x.removeFirst(); y.removeFirst() }
    while let p=x.last, p == y.last { x.removeLast(); y.removeLast() }
    return (cloudText(String(x.joined(separator:" ").prefix(400))),cloudText(String(y.joined(separator:" ").prefix(400))))
}
@MainActor extension Board {
    // Opens the saved profile the first time it is needed, and only when a part of it is switched on.
    func needStyle() {
        if styleRead || !(prefs.learnSent || prefs.learnEdits) { return }
        styleRead=true
        if demo && styleStore == nil { return }
        do { learned=try (styleStore ?? StyleStore()).load() } catch { styleNote=explain(error) }
    }
    @discardableResult func keepStyle(_ l:Learned) -> Bool {
        if demo && styleStore == nil { learned=l; return true }
        do { try (styleStore ?? StyleStore()).save(l); learned=l; return true } catch { styleNote=explain(error); return false }
    }
    func buildStyle() {
        let who=accounts.map{$0.id}.filter{prefs.learnAccounts.contains($0)}
        if styleBusy || !prefs.learnSent { return }
        if who.isEmpty { styleNote="Tick at least one account first."; return }
        needStyle()
        styleBusy=true; stylePart=0; styleNote="Reading sent mail…"; stylePicks=[]
        let months=prefs.learnMonths, days=months*30, wait=prefs.mailTimeoutSeconds
        styleTask=Task {
            var all=[SentMail](), skipped=0, capped=false, slowly=0
            do {
                var at=1, span=200, stuck=0, total=0
                while at > 0 {
                    try Task.checkCancellation()
                    do {
                        let r=try readSent(try await sentReader([String(at),String(span),String(days),String(wait),"30",String(sentMost-all.count)]+who))
                        guard r.next == 0 || r.next >= at else { throw Problem("Mail returned something unexpected, so nothing was learned.") }
                        all += r.mail.filter{who.contains($0.account)}; skipped += r.skipped; total=r.total
                        stuck=r.next == at ? stuck+1 : 0; at=r.next
                        if all.count >= sentMost { capped=at > 0; at=0 }
                        if stuck == 3 { throw Stopped(late:true) }
                    } catch {
                        // Mail was too slow for a step this size. Try a smaller one, then pass over it, then make do with what there is.
                        try Task.checkCancellation()
                        let slow=(error as? Stopped)?.late == true || explain(error).contains("-1712")
                        if !slow { throw error }
                        if span > 20 { span=span/4; continue }
                        slowly += 1
                        if slowly == 3 || total == 0 { if all.count < 20 { throw Stopped(late:true) }; capped=true; break }
                        skipped += span; at=at+span > total ? 0 : at+span
                    }
                    try Task.checkCancellation()
                    stylePart=at == 0 ? 1 : max(Double(at)/Double(max(total,1)),Double(all.count)/Double(sentMost)); styleNote="Read \(plural(all.count,"email"))…"
                }
                stylePart=1
                if !prefs.learnSent { throw CancellationError() }
                let map=prefs.contacts, kinds=voiceNow(prefs).relations
                let read=all; all=[]
                let (made,picks)=await Task.detached { learn(read){ a in map[contactDigest(a)].flatMap{ id in kinds.first{$0.id == id}?.label } } }.value
                try Task.checkCancellation()
                var l=made; l.built=clock; l.months=months; l.accounts=who; l.examples=learned.examples; l.edits=learned.edits
                if skipped > 0 { l.left["could not be read"]=skipped }
                if keepStyle(l) {
                    let have=Set(l.examples.map{$0.text}); stylePicks=picks.filter{!have.contains($0.text)}
                    styleNote="Used \(l.used) of \(plural(l.read,"email"))."+(slowly > 0 ? " Mail was slow, so some were passed over." : (capped ? " It stops at \(sentMost), which is enough to describe how you write." : ""))
                }
            } catch { styleNote=error is CancellationError ? "Stopped. Nothing was changed." : ((error as? Stopped).map{ $0.late ? "Mail did not answer in time, so nothing was changed. Let it finish syncing, then try again, or allow a longer wait in Settings, Mail." : "Stopped. Nothing was changed." } ?? explain(error)) }
            styleBusy=false
        }
    }
    func stopStyle() { styleTask?.cancel(); styleRun?.stop() }
    func readSentBatch(_ args:[String]) async throws -> String {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.mail").isEmpty else { throw Problem("Mail is closed. Open Mail, let it sync, then try again.") }
        let r=ScriptRun(); styleRun=r; defer { styleRun=nil }
        return try await r.run(try mailScript("sentmail"),args,Double(prefs.mailTimeoutSeconds)*2+45)
    }
    func keepExample(_ e:StyleExample,_ yes:Bool) { if yes { var l=learned; l.examples.append(e); if !keepStyle(l) { return } }; stylePicks.removeAll{$0.id == e.id} }
    func changeStyle(_ f:(inout Learned)->Void) { var l=learned; f(&l); keepStyle(l) }
    func deleteStyle() {
        guard askFirst("Delete everything learned about your writing?","The counts, the kept examples and the remembered edits are erased. The supplied profile stays.","Delete") else { return }
        stopStyle(); if !(demo && styleStore == nil) { (styleStore ?? StyleStore()).erase() }
        learned=Learned(); stylePicks=[]; styleNote="Deleted. The supplied profile is still in use."; for k in suggestions.keys { suggestions[k]?.learned=false }
    }
    // Edits. Nothing is taken from a copied reply, and nothing is saved before you press Save.
    func startRemember(_ row:MailRow) {
        let k=replyKey(row); guard prefs.learnEdits, let s=suggestions[k], s.edited else { return }
        needStyle()
        let (a,b)=sentenceChange(s.first,s.text)
        if a.isEmpty && b.isEmpty { suggestions[k]?.error="Only the greeting or sign-off changed. Set the kind of contact instead."; return }
        if isSensitive(row.subject,a+" "+b) || isPrivate(row.subject,a+" "+b) { suggestions[k]?.error="This looks sensitive, so it is not remembered."; return }
        remembering=StyleEdit(before:a,after:b,note:b.count*4 < a.count*3 ? "Keep it shorter" : "Prefer this wording",date:clock,account:row.account); rememberKey=k
    }
    func saveRemembered() {
        guard let e=remembering, let k=rememberKey else { return }
        var l=learned; l.edits.append(e); if l.edits.count > 100 { l.edits.removeFirst() }
        if keepStyle(l) { suggestions[k]?.learned=true; lastEdit=e.id } else { suggestions[k]?.error=styleNote }
        remembering=nil; rememberKey=nil
    }
    func undoRemembered(_ row:MailRow) { guard let id=lastEdit else { return }; changeStyle{ $0.edits.removeAll{$0.id == id} }; suggestions[replyKey(row)]?.learned=false; lastEdit=nil }
    // What you chose to share, with names of files, links and numbers already taken out.
    func exportStyle() -> Data? {
        struct Out:Codable { let rules:String, groups, purposes:[StyleGroup], phrases:[String:Int], examples, edits:[String] }
        let e=JSONEncoder(); e.outputFormatting=[.prettyPrinted,.sortedKeys]
        return try? e.encode(Out(rules:voiceNow(prefs).rules,groups:learned.groups,purposes:learned.purposes,phrases:learned.phrases,examples:learned.examples.filter{$0.cloud}.map{cloudText($0.text)},edits:learned.edits.map{$0.note}))
    }
    func saveExport() {
        guard !demo, let d=exportStyle() else { return }
        let p=NSSavePanel(); p.nameFieldStringValue="Writing style.json"; p.message="Holds the counts, your style rules, the notes on your edits, and only the examples you allowed in the cloud."
        if p.runModal() == .OK, let u=p.url { do { try d.write(to:u,options:.atomic) } catch { fail("The file was not saved",error) } }
    }

    // What a request gets. On this Mac: how long you usually write, your latest edits and one fitting example.
    func localNotes(_ row:MailRow) -> [String] {
        needStyle()
        var n=[String]()
        if prefs.learnSent, let l=learned.groups.first(where:{ $0.enough && !$0.guessed && $0.name == contact(row)?.label }) { n.append("Replies to this kind of contact are usually about \(l.median) words long.") }
        if prefs.learnEdits { n += learned.edits.filter{ $0.account.isEmpty || $0.account == row.account }.suffix(3).map{ "\($0.note). The owner changed “\($0.before)” to “\($0.after)”. Learn the style only, not the facts." } }
        return n
    }
    func localExamples(_ a:ReplyAsk) -> [VoiceExample] {
        needStyle()
        let mine = !prefs.learnSent ? [] : learned.examples.filter{$0.account == a.row.account}.map{ VoiceExample(id:$0.id.uuidString,title:$0.purpose,relationship:$0.group,situation:"",reply:$0.text,group:$0.group,tags:[$0.purpose.lowercased()]) }
        return fitting(a,mine+a.voice.examples,1)
    }
    func cloudExamples(_ a:ReplyAsk) -> [VoiceExample] {
        needStyle()
        let mine = !prefs.learnSent ? [] : learned.examples.filter{ e in e.cloud && e.account == a.row.account && prefs.cloudAccounts.contains(e.account) && (prefs.cloudApproved.contains(e.account) || !(accounts.first{$0.id == e.account}.map(staysHere) ?? true)) }.map{ VoiceExample(id:$0.id.uuidString,title:$0.purpose,relationship:"",situation:"",reply:$0.text,group:$0.group,tags:[$0.purpose.lowercased()]) }
        let given=a.voice.examples.filter{ !$0.localOnly && prefs.cloudExamples.contains($0.id) }
        return fitting(a,(mine+given).filter{ !isSensitive("",$0.reply) && !isPrivate("",$0.reply) && !institutional($0.reply) },2).map{ VoiceExample(id:$0.id,title:"",relationship:"",situation:"",reply:cloudText($0.reply),group:"",tags:[]) }
    }
}
// The examples closest in purpose, then in kind of contact. None is better than one that does not fit.
func fitting(_ a:ReplyAsk,_ all:[VoiceExample],_ most:Int) -> [VoiceExample] {
    var want=Set<String>()
    switch a.choice { case .accept: want=["accept"]; case .decline: want=["decline","refusal"]; case .clarify: want=["request"]; default:
        want=a.instruction.isEmpty ? ["thanks"] : [purpose(a.instruction).lowercased()]
        if want.contains("scheduling") { want.insert("schedule") }; if want.contains("refusal") { want.insert("decline") } }
    return all.filter{ $0.reply.count <= 600 && !want.isDisjoint(with:$0.tags) && ($0.group != "student" || a.relation?.id == "student") }
        .map{ ($0,(a.relation != nil && ($0.group == a.relation!.id || $0.group == a.relation!.label)) ? 1 : 0) }.sorted{ ($0.1,$1.0.reply.count) > ($1.1,$0.0.reply.count) }.prefix(most).map{$0.0}
}

// MARK: Settings

struct StylePage:View {
    @ObservedObject var board:Board
    func note(_ s:String) -> some View { Text(s).font(.system(size:11.5)).foregroundColor(.secondary).fixedSize(horizontal:false,vertical:true) }
    var body:some View {
        let v=voiceNow(board.prefs), l=board.learned
        Section {
            TextField("Sign off as",text:Binding(get:{ v.name },set:{ board.prefs.voiceName=$0 == suppliedVoice.name ? nil : clean($0,40) }))
            Toggle("Add the sign-off",isOn:$board.prefs.signOff)
            VStack(alignment:.leading,spacing:6) {
                Text("Style rules")
                TextEditor(text:Binding(get:{ board.prefs.voiceRules ?? suppliedVoice.rules },set:{ board.prefs.voiceRules=$0 == suppliedVoice.rules ? nil : String($0.prefix(2500)) })).font(.system(size:12)).frame(height:120).scrollContentBackground(.hidden).padding(5).background(RoundedRectangle(cornerRadius:7).fill(Look.elevated)).overlay(RoundedRectangle(cornerRadius:7).strokeBorder(Look.line)).accessibilityLabel("Style rules")
            }
            HStack { Spacer(); Button("Reset to the supplied profile") { board.prefs.voiceRules=nil; board.prefs.voiceName=nil; board.prefs.cloudExamples=[] }.disabled(board.prefs.voiceRules == nil && board.prefs.voiceName == nil && board.prefs.cloudExamples.isEmpty) }
        } header: { Text("My Writing Style") } footer: { note("These rules go with each request for a reply, also in the cloud. Turn the sign-off off if Mail adds one. Your name is added on this Mac and is not sent.") }
        if !v.examples.isEmpty {
            Section {
                ForEach(v.examples) { e in
                    DisclosureGroup { Text(e.reply).font(.system(size:12)).foregroundColor(.secondary).textSelection(.enabled).fixedSize(horizontal:false,vertical:true); if !e.localOnly { share(e.id) } else { note("Stays on this Mac.") } } label: { Text(e.title) }
                }
            } header: { Text("Supplied examples") } footer: { note("On this Mac, one fitting example can guide the tone. None goes to the cloud unless you allow it.") }
        }
        Section {
            Toggle("Learn from sent mail",isOn:$board.prefs.learnSent)
            if board.prefs.learnSent {
                if board.accounts.isEmpty { note("Mail accounts appear here after a refresh with Mail open.") }
                ForEach(board.accounts) { a in Toggle(a.name,isOn:Binding(get:{ board.prefs.learnAccounts.contains(a.id) },set:{ if $0 { board.prefs.learnAccounts.insert(a.id) } else { board.prefs.learnAccounts.remove(a.id) } })).toggleStyle(.checkbox) }
                Picker("Look back",selection:$board.prefs.learnMonths) { Text("12 months").tag(12); Text("24 months").tag(24) }
                HStack {
                    if board.styleBusy { ProgressView(value:board.stylePart).frame(maxWidth:160); Button("Stop") { board.stopStyle() } } else { Button(l.built == nil ? "Build local profile" : "Refresh") { board.buildStyle() }.disabled(board.prefs.learnAccounts.isEmpty) }
                    Spacer()
                }
                if !board.styleNote.isEmpty { note(board.styleNote) }
                if let d=l.built { counts(l,d) }
            }
        } header: { Text("Sent mail") } footer: { note("Reads your sent emails from the ticked accounts once, when you press the button. It keeps counts, such as how long your replies are, and only the excerpts you choose. The emails themselves are not kept, and nothing is sent or changed.") }
        if board.prefs.learnSent && !board.stylePicks.isEmpty {
            Section {
                ForEach(board.stylePicks) { e in VStack(alignment:.leading,spacing:6) { label(e); Text(e.text).font(.system(size:12)).textSelection(.enabled).fixedSize(horizontal:false,vertical:true); HStack { Button("Keep") { board.keepExample(e,true) }; Button("Skip") { board.keepExample(e,false) } } } }
            } header: { Text("Review examples") } footer: { note("Keep only replies that show how you like to write and hold nothing confidential. Skipped ones are forgotten.") }
        }
        if board.prefs.learnSent && !l.examples.isEmpty {
            Section("Kept examples") {
                ForEach(l.examples) { e in VStack(alignment:.leading,spacing:6) {
                    label(e); Text(e.text).font(.system(size:12)).fixedSize(horizontal:false,vertical:true)
                    HStack { Toggle("May be used in the cloud",isOn:Binding(get:{ e.cloud },set:{ on in board.changeStyle{ x in if let i=x.examples.firstIndex(where:{$0.id == e.id}) { x.examples[i].cloud=on } } })).toggleStyle(.checkbox).disabled(!board.prefs.cloudAccounts.contains(e.account)); Spacer(); Button("Delete") { board.changeStyle{ $0.examples.removeAll{$0.id == e.id} } } }
                } }
            }
        }
        Section {
            Toggle("Let me remember an edit",isOn:$board.prefs.learnEdits)
            if board.prefs.learnEdits { ForEach(l.edits) { e in
                VStack(alignment:.leading,spacing:5) {
                    TextField("Note",text:Binding(get:{ e.note },set:{ s in board.changeStyle{ x in if let i=x.edits.firstIndex(where:{$0.id == e.id}) { x.edits[i].note=String(s.prefix(120)) } } })).labelsHidden()
                    note("“\(e.before)” → “\(e.after)”")
                    HStack { Spacer(); Button("Delete") { board.changeStyle{ $0.edits.removeAll{$0.id == e.id} } } }
                }
            } }
        } header: { Text("My edits") } footer: { note("Adds “Remember this edit” under a reply you have changed. You see what is kept before it is saved. Copying a reply saves nothing.") }
        if !l.empty {
            Section {
                HStack { Button("Export…") { board.saveExport() }; Spacer(); Button("Delete learned profile") { board.deleteStyle() } }
            } footer: { note("Encrypted on this Mac, with its key in Keychain. It is not synced.") }
        }
    }
    func share(_ id:String) -> some View { Toggle("May be used in the cloud",isOn:Binding(get:{ board.prefs.cloudExamples.contains(id) },set:{ if $0 { board.prefs.cloudExamples.insert(id) } else { board.prefs.cloudExamples.remove(id) } })).toggleStyle(.checkbox) }
    func label(_ e:StyleExample) -> some View { Text(e.purpose+" · "+e.group+" · "+fmt(e.date,"MMM yyyy")).font(.system(size:11.5,weight:.medium)).foregroundColor(.secondary) }
    @ViewBuilder func counts(_ l:Learned,_ d:Date) -> some View {
        note("Last built \(fmt(d,"d MMM yyyy, HH:mm")), from \(l.months) months. \(l.used) of \(plural(l.read,"email")) used."+(l.left.isEmpty ? "" : " Left out: "+l.left.sorted{$0.value > $1.value}.map{"\($0.value) \($0.key)"}.joined(separator:", ")+"."))
        DisclosureGroup("What it found") {
            if l.used > 0 { note("Contractions in \(l.contractions) of \(l.used) emails.") }
            ForEach(l.groups+l.purposes,id:\.name) { g in
                VStack(alignment:.leading,spacing:2) {
                    Text(g.name+(g.guessed ? " (guessed)" : "")).font(.system(size:12,weight:.medium))
                    note(g.enough ? "\(g.count) emails. Typical length \(g.median) words, average \(Int(g.mean.rounded())). Opens with \(shares(g.openings,g.count)). Ends with \(shares(g.closings,g.count))." : "\(plural(g.count,"email")), too few to describe.")
                }
            }
            if !l.phrases.isEmpty { note("Phrases you repeat: "+l.phrases.sorted{($0.value,$1.key) > ($1.value,$0.key)}.map{"“\($0.key)” (\($0.value))"}.joined(separator:", ")+".") }
        }
    }
}
