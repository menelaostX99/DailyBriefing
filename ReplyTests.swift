import Foundation

// Checks for suggested replies and for My Writing Style. Made-up emails only. Nothing goes online, and the clipboard, Mail and keychain are not used.

@MainActor func replyTests(_ check:(Bool,String) throws -> Void) async throws {
    let now=demoMoment(), fake=FakeCloud(), oldFetch=cloud.fetch, oldVault=cloud.vault, oldApple=apple, before=config.now, key="sk-or-v1-0123456789abcdef0123"
    var heard=[String](), says:(String)->String={ _ in "DECIDE: Do you want to swap?" }, slow=0.0
    cloud.fetch={ try await fake.fetch($0,$1) }; cloud.vault=Vault(read:{key},save:{ _ in },remove:{},exists:{true})
    apple=AppleLine(off:{nil},ask:{ let s=String(decoding:$0,as:UTF8.self); heard.append(s); let w=slow; if w > 0 { await Task.detached { try? await Task.sleep(nanoseconds:UInt64(w*1e9)) }.value }; return Data(FakeCloud.answer(says(s)).utf8) })
    defer { cloud.stop(); cloud.fetch=oldFetch; cloud.vault=oldVault; apple=oldApple; config.set(before) }
    func mail(_ n:Int,_ subject:String,_ text:String,_ account:String="home",_ who:String="Ana Hill <ana@example.org>") -> MailRow { MailRow(id:"M0\(n)",received:"2027-02-08 09:0\(n)",sender:who,subject:subject,preview:clean(text,1500),link:"m\(n)@example.org",account:account,full:text) }
    let swap=mail(1,"Swap","Could you swap Tuesday and Friday?"), fixed=mail(2,"Printer","The printer works again. I changed the toner."), news=mail(3,"News","The café has a winter menu.")
    func json(_ kind:String,_ state:String,_ q:String?,_ d:String?,_ id:String="M1",_ line:String="A line.") -> String { String(decoding:try! JSONSerialization.data(withJSONObject:["id":id,"summary":line,"kind":kind,"priority":"normal","deadline":NSNull(),"state":state,"question":q as Any? ?? NSNull(),"draft":d as Any? ?? NSNull()] as [String:Any]),as:UTF8.self) }
    func board(_ rows:[MailRow],_ set:(inout Prefs)->Void={ _ in }) -> Board {
        let b=Board(now); b.demo=true; b.checkPort=1; b.keepIn=nil
        var p=Prefs(); p.provider = .cloud; p.replies=true; p.cloudReplies=true; p.cloudBriefing=true; p.cloudAccounts=["home"]; p.cloudConfirmed=confirmation(key); set(&p); b.prefs=p; b.mail=rows; b.agendaReady=true; return b
    }
    func settle(_ b:Board,_ r:MailRow) async { await b.replyTasks[replyKey(r)]?.value }
    func s(_ b:Board,_ r:MailRow) -> Suggestion? { b.suggestions[replyKey(r)] }
    func ask(_ r:MailRow,_ c:Choice?=nil,_ i:String="") -> ReplyAsk { ReplyAsk(row:r,text:r.full,choice:c,instruction:i,voice:plainVoice) }
    func read(_ t:String,_ r:MailRow) -> Reading { readReply(Data(FakeCloud.answer(t).utf8),ask(r)) }
    func draft(_ t:String,_ a:ReplyAsk) -> Reading { readDraft(Data(FakeCloud.answer(t).utf8),a) }

    // Off until chosen, also after an upgrade.
    let suite="local.dailybriefing.replytest", box=UserDefaults(suiteName:suite)!; box.removePersistentDomain(forName:suite); defer { box.removePersistentDomain(forName:suite) }
    box.set(Data(#"{"mailModel":"Mine","port":8123,"provider":"cloud","cloudBriefing":true}"#.utf8),forKey:prefsKey); let up=loadPrefs(box)
    try check(up.mailModel == "Mine" && up.port == 8123 && !up.replies && !up.cloudReplies && !up.learnSent && !up.learnEdits && up.cloudAdvanced.isEmpty && up.cloudExamples.isEmpty,"suggested replies and learning are off after an upgrade")
    fake.body={ _ in FakeCloud.answer("Please answer.") }; let off=board([swap]){ $0.replies=false }; await off.addSummaries(); await off.addNeeds()
    try check(!fake.posts.joined().contains("needs_decision") && off.suggestions.isEmpty,"nothing about replies is asked while they are off")

    // One request per email: a decision, a thank-you, nothing for a newsletter.
    fake.body={ b in FakeCloud.answer(b.contains("swap Tuesday") ? json("QUESTION","needs_decision","Do you want to accept the swap?",nil) : (b.contains("changed the toner") ? json("DONE","ready",nil,"Many thanks for sorting this, much appreciated!") : json("NEWS","no_reply",nil,nil))) }
    fake.clear(); let b1=board([swap,fixed,news]); await b1.addSummaries(); await b1.addNeeds()
    try check(fake.posts.count == 3 && b1.summaries.count == 3 && b1.replies == ["M01"] && s(b1,swap)?.state == .decision && s(b1,swap)?.text == "" && s(b1,fixed)?.text.contains("Many thanks for sorting this") == true && s(b1,news) == nil,"one request gives the summary, the tag and the suggestion: \(fake.posts.count) \(b1.suggestions)")
    let body=try JSONSerialization.jsonObject(with:Data(fake.posts[0].utf8)) as! [String:Any], route=body["provider"] as! [String:Any]
    try check(body["model"] as? String == usualCloudModel && route["zdr"] as? Bool == true && route["only"] as? [String] == cloudHosts && !fake.posts.joined().contains("example.org") && !fake.posts.joined().contains("Ana") && !fake.posts.joined().contains("Hill"),"the reply request keeps the privacy rules and no names")
    fake.clear(); b1.expanded="M01"; b1.replyOpen=replyKey(swap); b1.replyOpen=nil; b1.mail.reverse()
    try check(fake.all.isEmpty && s(b1,swap)?.state == .decision,"opening and reordering ask nothing")
    // Only a choice writes the answer.
    fake.body={ _ in FakeCloud.answer("No problem at all, happy to swap.") }
    b1.choose(swap,.accept); await settle(b1,swap)
    try check(fake.posts.count == 1 && fake.posts[0].contains("Say yes to what the sender asks") && s(b1,swap)?.text.hasPrefix("Hi Ana,\n\nNo problem at all") == true && s(b1,swap)?.state == .ready,"a choice writes the reply: \(s(b1,swap)?.text ?? "")")
    b1.suggestions[replyKey(swap)]!.text += "\nMine."; let mine=s(b1,swap)!.text
    fake.body={ _ in FakeCloud.answer("Happy to swap, no problem.") }; b1.writeReply(swap,again:true); await settle(b1,swap)
    let waits=s(b1,swap)?.text == mine && s(b1,swap)?.waiting?.contains("Happy to swap, no problem") == true
    b1.takeNew(swap,false); let keptMine=s(b1,swap)?.text == mine && s(b1,swap)?.waiting == nil
    await b1.addSummaries()
    try check(waits && keptMine && s(b1,swap)?.text == mine,"your own changes are never replaced without asking")
    fake.clear(); b1.suggestions[replyKey(swap)]!.instruction="shorter"; b1.writeReply(swap); await settle(b1,swap)
    try check(fake.posts.count == 1 && fake.posts[0].contains("Rewrite this reply") && fake.posts[0].contains("shorter") && s(b1,swap)?.instruction == "","a change starts from the text in the box")
    // Copying.
    var clip=[String](), opened=[URL](); b1.copyText={ clip.append($0) }; b1.openOriginal={ opened.append($0) }; b1.keepIn=FileManager.default.temporaryDirectory.appendingPathComponent("none-\(UUID().uuidString)")
    let quiet=clip.isEmpty && opened.isEmpty
    b1.copyReply(swap,open:false); let onlyCopy=clip == [mine] && opened.isEmpty
    b1.copyReply(swap,open:true)
    try check(quiet && onlyCopy && clip.count == 2 && opened == [messageURL("m1@example.org")!],"copying happens only on a click, and opens the right email once: \(clip.count) \(opened)")
    var loose=swap; loose.link="http://evil.example"; b1.suggestions[replyKey(loose)]=Suggestion(state:.ready,text:"x"); b1.copyReply(loose,open:true)
    try check(clip.count == 3 && opened.count == 1,"a link that is not an email link is not opened")
    b1.keepIn=nil
    // Without a decision there is nothing to write.
    fake.clear(); let b2=board([news,swap]); b2.draftAnyway(news); b2.writeReply(news); b2.draftAnyway(swap); b2.writeReply(swap)
    try check(fake.posts.isEmpty && s(b2,news)?.error.contains("Say what") == true && b2.replyOpen == replyKey(swap),"Draft reply still asks what to say")
    b2.dismissReply(swap); try check(s(b2,swap)?.hidden == true && b2.replyOpen == nil,"dismissed")

    // What may not leave.
    let uni=mail(4,"Plan","WORKCANARY plan. Can you come?","work"), mark=mail(5,"My mark","MARKCANARY I want my mark changed."), secret=mail(6,"Private: x","PRIVATECANARY Can you?"), unknown=mail(7,"Hi","UNKNOWNCANARY Can you?","")
    fake.clear(); let b3=board([uni,mark,secret,unknown]); await b3.addSummaries()
    for r in b3.mail { b3.draftAnyway(r); b3.suggestions[replyKey(r)]!.instruction="yes"; b3.writeReply(r); await settle(b3,r) }
    try check(fake.posts.isEmpty && b3.mail.allSatisfy{ s(b3,$0)?.error.contains("AI on this Mac") == true } && b3.heldBack(mark)?.contains("sensitive") == true,"Draft reply cannot get round the limits: \(fake.posts.count)")
    heard=[]; says={ _ in "I have noted this." }; b3.writeReply(uni,here:true); await settle(b3,uni)
    try check(fake.posts.isEmpty && heard.count == 1 && s(b3,uni)?.text.contains("I have noted this") == true && s(b3,uni)?.by == appleName,"it can be written on this Mac instead")
    let uniAccount=[MailAccount(id:"u",name:"Work",own:"a@dept.example.ac.uk "),MailAccount(id:"h",name:"Home",own:"a@example.org")]
    let b4=board([]){ $0.cloudAccounts=["u","h"] }; b4.accounts=uniAccount; var said=[String](), yes=false; b4.askFirst={ said.append($0+$1); _=$2; return yes }; b4.keepInstitutionsHere(); let gone=b4.prefs.cloudAccounts == ["h"]; b4.allowCloud(\.cloudAccounts,"u","Work",true); let refused=b4.prefs.cloudAccounts == ["h"] && b4.prefs.cloudApproved.isEmpty; yes=true; b4.allowCloud(\.cloudAccounts,"u","Work",true); b4.keepInstitutionsHere()
    let uniMail=mail(1,"Plan","Can you come?","u"), uniMark=mail(2,"My mark","Please change my mark.","u"), sent=cloudMail([uniMail,uniMark],b4.prefs).map{$0.id}, held=b4.prefs.cloudAccounts == ["u","h"]
    b4.allowCloud(\.cloudAccounts,"u","Work",false)
    try check(gone && refused && said.count == 2 && said[0].contains("university") && held && sent == ["M01"] && b4.prefs.cloudAccounts == ["h"] && b4.prefs.cloudApproved.isEmpty && staysHere(uniAccount[0]) && !staysHere(uniAccount[1]),"a university account needs a clear yes, and sensitive email still stays: \(said.count) \(sent)")
    try check(["I want my mark changed.","Can you check the marking?","Why did I get a low grade for my essay?","My final grade is wrong","Please see my sick note"].allSatisfy{isSensitive("",$0)} && isSensitive("My mark","") && isSensitive("Essay","Why was my mark so low?") && isSensitive("","I have applied for extenuating circumstances") && !isSensitive("Meeting with Mark","Mark Ellis will join") && !isSensitive("Trade marks","We register marks"),"sensitive cases are recognised")

    // Replies that go too far are not used.
    try check(read(json("QUESTION","ready",nil,"Yes, happy to swap."),swap).state == .decision && read(json("QUESTION","ready",nil,"Yes, happy to swap."),swap).draft == nil && read(json("DONE","ready",nil,"I'll see you there."),fixed).draft == nil,"a yes before your decision becomes a question")
    try check(read(json("DONE","ready",nil,"Thanks!","M2"),fixed).why.contains("form") && read("no json",fixed).state == .none && read(json("ODD","ready",nil,"Thanks!"),fixed).why.contains("form") && read(json("DONE","sent",nil,"Thanks!"),fixed).why.contains("form"),"only the expected form is read")
    let keep=read(json("DONE","ready",nil,"Thanks! I have sent the file."),fixed)
    try check(keep.summary == "A line." && keep.draft == nil && keep.state == .context,"a bad draft does not lose the summary")
    try check(read(json("QUESTION","needs_decision","Pay at http://evil.example?",nil),swap).question == usualAsk && read(json("NEWS","no_reply",nil,nil,"M1","See www.evil.example"),news).summary == nil,"no links from the model")
    for (t,a,why) in [("The file is attached.",ask(swap,.accept),"already done"),("Let's say 15:45.",ask(swap,.accept),"number"),("See https://a.example",ask(swap,.accept),"link"),("That is fine, [Name].",ask(swap,.accept),"gap"),("Wednesday is fine.",ask(swap,.accept),"day"),
                      ("Unfortunately I can't.",ask(swap,.accept),"choice"),("Sorry, I can't, I have another meeting and it would clash.",ask(swap,.decline),"reason"),("Happy to swap.",ask(swap,.decline),"choice"),("Fine by me.",ask(swap,.clarify),"ask anything"),("I have checked the mark again.",ask(mark,nil,"the mark stands"),"already done")] {
        let r=draft(t,a); try check(r.draft == nil && r.why.contains(why),"refused: \(t) -> \(r.why)")
    }
    try check(draft("I have checked it again and the mark stands.",ask(mark,nil,"I checked it again, mark stands")).draft != nil && draft("Tuesday works, but Friday doesn't. Would Thursday suit you?",ask(swap,nil,"Tuesday works, Friday doesn't. Ask about Thursday.")).draft != nil,"what you said yourself is allowed")
    try check(readDraft(Data(FakeCloud.answer("Cut","length").utf8),ask(swap,.accept)).why.contains("cut off"),"a cut-off reply is refused")
    // Longer emails.
    let long=String(repeating:"The shelves are long and the plan is old. ",count:45)+"Correction: it is Thursday, not Tuesday.", far=String(repeating:"One more line of text here. ",count:200)
    var deep=mail(8,"Plan",long), cut=mail(9,"Plan",far); cut.cut=true; deep.cut=false
    let raw=["counts","0","0","0"].joined(separator:"\u{1F}")+"\u{1E}"+["2027-02-08 09:00","Li","Plan",far,"a@b","0","A1","1"].joined(separator:"\u{1F}"), got=try readInbox(raw,true,1500).0[0]
    try check(String(decoding:try replyDraftPayload(jointAsk(deep,Prefs()),now),as:UTF8.self).contains("Correction: it is Thursday") && !replyText(deep).1 && replyText(cut).1 && replyText(cut).0.count <= replySent && replyText(cut).0.hasSuffix(".") && got.cut && got.preview.count <= 1501 && got.full.count > 5000,"a correction far down is read, and a cut is noticed")
    try check(readReply(Data(FakeCloud.answer(json("QUESTION","needs_decision","Yes?",nil)).utf8),jointAsk(cut,Prefs())).question == cutText,"a cut email asks you to open it")
    // Greeting and sign-off are added here.
    let named=Voice(name:"Sam",initial:"S",rules:"",relations:plainVoice.relations); func full(_ who:String,_ re:String="",_ rel:String?=nil,_ body:String="Thanks for this.") -> String { assembled(body,ReplyAsk(row:mail(1,re+"Plan","x","home",who),text:"x",relation:named.relations.first{$0.id == rel},voice:named)) }
    try check(full("Ana Hill <a@b.c>") == "Hi Ana,\n\nThanks for this.\n\nAll the best,\nSam" && full("Billing Team <a@b.c>").hasPrefix("Hello,") && full("Prof. Carl Winter <a@b.c>").hasPrefix("Dear Professor Winter,") && full("Hill, Ana <a@b.c>",  "",  "student").hasPrefix("Dear Ana,") && full("Ana Hill <a@b.c>","Re: ") == "Thanks for this.","greetings and sign-off: \(full("Prof. Carl Winter <a@b.c>"))")
    try check(bodyOnly("Hi Ana,\n\nFine — thanks.\n\nBest wishes,\nSam") == "Fine - thanks.","a greeting from the model is taken off")

    // Stopping and problems.
    fake.body={ _ in FakeCloud.answer("Happy to swap.") }; fake.clear(); fake.wait=0.3; let b5=board([swap]); b5.draftAnyway(swap); b5.choose(swap,.accept); b5.choose(swap,.decline)
    for _ in 0..<100 where fake.posts.isEmpty { try await Task.sleep(nanoseconds:5_000_000) }
    b5.prefs.localOnly=true; await settle(b5,swap)
    try check(fake.posts.count == 1 && s(b5,swap)?.text == "" && s(b5,swap)?.busy == false,"a second click sends nothing more, and Local Only drops the late reply: \(fake.posts.count) \(s(b5,swap)?.error ?? "")")
    fake.clear(); let b6=board([swap]); b6.draftAnyway(swap); b6.choose(swap,.accept); for _ in 0..<100 where fake.posts.isEmpty { try await Task.sleep(nanoseconds:5_000_000) }; let job=b6.replyTasks[replyKey(swap)]; b6.dismissReply(swap); await job?.value
    try check(s(b6,swap)?.text == "" && s(b6,swap)?.hidden == true,"a dismissed reply does not come back")
    fake.wait=0
    for (code,words) in [(401,"did not accept"),(402,"credit"),(404,noHost),(429,"too many"),(500,"problem")] { fake.clear(); fake.code=code; let b=board([swap]); b.draftAnyway(swap); b.choose(swap,.accept); await settle(b,swap); try check(fake.posts.count == 1 && s(b,swap)?.error.contains(words) == true && s(b,swap)?.text == "","reply error \(code): \(s(b,swap)?.error ?? "")") }
    fake.code=200; let b7=board([swap]); b7.suggestions[replyKey(swap)]=Suggestion(state:.ready,text:"x",first:"x",by:cloudName); b7.prefs.cloudAccounts=[]
    try check(s(b7,swap) == nil,"unticking an account clears what the cloud wrote for it")
    // The advanced model.
    fake.clear(); let adv=cloudModels.first{$0.id != usualCloudModel}!.id, rows=try JSONSerialization.data(withJSONObject:["data":[usualCloudModel,adv].flatMap{ m in cloudHosts.map{["model_id":m,"tag":$0+"/fp8","safety_retention":false] as [String:Any]} }]); fake.list=rows; cloud.stop()
    let b8=board([swap,deep]){ $0.cloudAdvanced=adv }; for r in [swap,deep] { b8.draftAnyway(r); b8.choose(r,.accept); await settle(b8,r) }; let plain=fake.posts.filter{$0.contains(adv)}.count
    b8.writeReply(swap,advanced:true); await settle(b8,swap); let chosen=fake.posts.filter{$0.contains(adv)}.count; b8.prefs.cloudAutoAdvanced=true; b8.writeReply(deep,again:true); await settle(b8,deep)
    try check(plain == 0 && chosen == 1 && fake.posts.filter{$0.contains(adv)}.count == 2 && fake.posts.allSatisfy{$0.contains("\"zdr\":true") && $0.contains("\"allow_fallbacks\":false")},"the advanced model is used only when chosen: \(plain) \(chosen) \(fake.posts.filter{$0.contains(adv)}.count)")
    fake.list=FakeCloud.rows(cloudHosts); cloud.stop()

    // On this Mac: one short question per tagged email, kept with its summary.
    let file=FileManager.default.temporaryDirectory.appendingPathComponent("briefing-\(UUID().uuidString)/s.json"); defer { try? FileManager.default.removeItem(at:file.deletingLastPathComponent()) }
    says={ $0.contains("best describes") ? ($0.contains("winter menu") ? "NEWS" : "QUESTION") : ($0.contains("DECIDE") ? "DECIDE: Do you want to swap?" : "Please answer.") }
    heard=[]; fake.clear(); let c1=board([swap,news,mark]){ $0.provider = .apple }; c1.keepIn=file; await c1.addSummaries(); await c1.addNeeds(); let n=heard.count
    let c2=board([swap,news,mark]){ $0.provider = .apple }; c2.keepIn=file; await c2.addSummaries(); await c2.addNeeds(); let stored=try String(contentsOf:file,encoding:.utf8)
    try check(n == 7 && heard.count == 7 && s(c2,swap)?.question == "Do you want to swap?" && s(c2,news) == nil && s(c2,mark)?.question?.contains("sensitive") == true && fake.all.isEmpty && !stored.contains("Could you swap Tuesday"),"on this Mac, asked once and remembered: \(n) \(heard.count) \(c2.suggestions)")
    try check(readNeed(Data(FakeCloud.answer("MISSING: The layout is not in the email.").utf8),ask(swap)).state == .context && readNeed(Data(FakeCloud.answer("whatever").utf8),ask(swap)).question == usualAsk && readNeed(Data(FakeCloud.answer("DECIDE: Pay 900?").utf8),ask(swap)).question == usualAsk,"what an email needs")

    try await styleTests(check,now,swap)
}

@MainActor private func styleTests(_ check:(Bool,String) throws -> Void,_ now:Date,_ row:MailRow) async throws {
    let u="\u{1F}", e="\u{1E}"
    func m(_ day:Int,_ to:String,_ subject:String,_ text:String,_ account:String="home",_ cut:String="0") -> String { [fmt(addDays(now,-day),"yyyy-MM-dd HH:mm"),account,to,subject,text,cut].joined(separator:u) }
    let quote="\n\nOn 21 December 2026, at 10:14, Sam wrote:\n> QUOTECANARY is what Sam said"
    var made=[m(1,"ana@example.org","Re: Plan","Hi Ana,\n\nMany thanks for this, much appreciated!\n\nBest,\nAlex\nProfessor of SIGNCANARY\n+44 20 7946 0000"+quote),
              m(2,"ana@example.org","Re: Plan","Hi Ana,\n\nMany thanks for this, much appreciated!\n\nBest,\nAlex"),                                   // A duplicate.
              m(3,"ana@example.org","Fwd: Note","See below. FORWARDCANARY"),m(4,(1...12).map{"p\($0)@example.org"}.joined(separator:","),"All","BULKCANARY to everyone"),
              m(5,"jo@example.org","Your mark","MARKCANARY your mark stands."),m(6,"li@example.org","Plan","Vielen Dank für Ihre Nachricht, ich melde mich nächste Woche bei Ihnen mit einer Antwort."),
              m(7,"bo@example.org","Re: Plan","My answers are in red below.\n\nFrom: Sam\nSent: Monday\nTo: Alex\n\nINLINECANARY Yes."),m(8,"cy@example.org","Other","OTHERCANARY text.","work")]
    for i in 0..<10 { made.append(m(10+i,"ana@example.org","Re: Item \(i)","Hi Ana,\n\n"+["I'm happy with that one.","I'm happy with that idea too.","I'm happy with that as it stands now."][i%3]+String(repeating:" Right",count:i)+".\n\nBest,\nAlex")) }
    let raw=([["counts","2","0","18"].joined(separator:u)]+made).joined(separator:e), all=try readSent(raw)
    try check(all.mail.count == 18 && all.skipped == 2 && all.next == 0 && all.total == 18 && (try? readSent("nonsense")) == nil,"sent mail is read")
    let (l,picks)=learn(all.mail.filter{$0.account == "home"}){ $0 == "ana@example.org" ? "Familiar colleague" : nil }
    let kept=String(decoding:try JSONEncoder().encode(l),as:UTF8.self)+picks.map{$0.text}.joined(), g=l.groups.first{$0.name == "Familiar colleague"}
    try check(l.read == 17 && l.used == 11 && l.left == ["duplicates":1,"forwarded":1,"bulk or automatic":1,"sensitive or private":1,"not in English":1,"your words could not be told apart from quoted text":1],"what is left out: \(l.used) \(l.left)")
    try check(!kept.contains("CANARY") && !kept.contains("Alex") && !kept.contains("ana@") && g?.count == 11 && g?.guessed == false && g?.openings == ["Hi":11] && g?.closings == ["Best":11] && g?.enough == true && l.contractions == 10,"only your words are counted: \(kept)")
    let words=[6]+(0..<10).map{ [5,6,8][$0%3]+$0 }, sorted=words.sorted()
    try check(g?.median == sorted[5] && abs((g?.mean ?? 0)-Double(words.reduce(0,+))/11) < 0.001 && l.phrases["i'm happy with"] == 10 && !l.phrases.keys.contains{$0.contains("ana")} && picks.count <= 15 && l.purposes.reduce(0){$0+$1.count} == 11,"the numbers add up: \(g?.median ?? 0) \(g?.mean ?? 0) \(l.phrases)")
    try check(!StyleGroup(name:"x",count:9).enough,"a small group is not described")

    // Kept encrypted, with its own key.
    var secret:Data?; let file=FileManager.default.temporaryDirectory.appendingPathComponent("briefing-\(UUID().uuidString)/style.sealed"); defer { try? FileManager.default.removeItem(at:file.deletingLastPathComponent()) }
    let store=StyleStore(file:file,vault:StyleVault(read:{secret},save:{secret=$0},remove:{secret=nil}))
    func board(_ set:(inout Prefs)->Void={ _ in }) -> Board { let b=Board(now); b.demo=true; b.checkPort=1; b.styleStore=store; var p=Prefs(); p.provider = .apple; p.replies=true; p.learnSent=true; p.learnEdits=true; p.learnAccounts=["home"]; set(&p); b.prefs=p; b.accounts=[MailAccount(id:"home",name:"Home"),MailAccount(id:"work",name:"Work")]; b.mail=[row]; b.askFirst={ _,_,_ in true }; return b }
    var calls=[[String]](); let first=raw.replacingOccurrences(of:["counts","2","0","18"].joined(separator:u),with:["counts","2","201","450"].joined(separator:u)), none=["counts","0","0","18"].joined(separator:u); func more(_ n:Int) -> String { ["counts","0",String(n),"450"].joined(separator:u) }
    let b1=board(); b1.sentReader={ calls.append($0); return calls.count == 1 ? first : (calls.count == 2 ? more(401) : none) }
    try check(calls.isEmpty && !b1.styleBusy,"nothing is read by itself")
    b1.buildStyle(); await b1.styleTask?.value
    let sealed=(try? Data(contentsOf:file)) ?? Data(), mode=(try FileManager.default.attributesOfItem(atPath:file.path)[.posixPermissions] as? NSNumber)?.intValue
    try check(calls.map{$0[0]} == ["1","201","401"] && calls.allSatisfy{ $0.last == "home" && !$0.contains("work") && $0[2] == "360" } && b1.learned.used == 11 && b1.learned.examples.isEmpty && !b1.stylePicks.isEmpty && b1.stylePart == 1,"built in small steps from the ticked account: \(calls.count) \(b1.styleNote)")
    try check(mode == 0o600 && secret?.count == 32 && String(data:sealed,encoding:.utf8) == nil && sealed.range(of:Data("happy".utf8)) == nil && (try store.load()) == b1.learned,"saved encrypted")
    b1.keepExample(b1.stylePicks[0],true); b1.keepExample(b1.stylePicks[0],false)
    let b2=board(); b2.needStyle(); let one=b2.learned.examples.count == 1 && !b2.learned.examples[0].cloud
    calls=[]; b2.sentReader={ calls.append($0); if calls.count == 3 { b2.stopStyle() }; return more(calls.count*10+1) }; b2.buildStyle(); await b2.styleTask?.value
    try check(one && calls.count == 3 && b2.learned == b1.learned && b2.styleNote.contains("Stopped") && !b2.styleBusy,"stopping changes nothing: \(calls.count) \(b2.styleNote)")
    b2.sentReader={ _ in none }; b2.buildStyle(); await b2.styleTask?.value
    try check(b2.learned.used == 0 && b2.learned.examples.count == 1,"a refresh counts again and keeps your examples")
    // A slow Mail: smaller steps, then one part is passed over, and what was read is kept.
    let b5=board(); var sizes=[String](); b5.sentReader={ a in sizes.append(a[0]+"/"+a[1]); if a[0] == "201" { throw Stopped(late:true) }; return a[0] == "1" ? first : none }; b5.buildStyle(); await b5.styleTask?.value
    try check(sizes == ["1/200","201/200","201/50","201/12","213/12"] && b5.learned.used == 11 && b5.learned.left["could not be read"] == 14 && b5.styleNote.contains("slow"),"a slow part is passed over: \(sizes) \(b5.styleNote)")
    let b6=board(), held=try store.load(); var tries=0; b6.sentReader={ _ in tries += 1; throw Problem("Mail error -1712") }; b6.buildStyle(); await b6.styleTask?.value
    try check(tries == 3 && b6.styleNote.contains("did not answer") && b6.learned == held && !b6.styleBusy,"a Mail that never answers ends the run: \(tries) \(b6.styleNote)")
    let off=board{ $0.learnSent=false }; off.sentReader={ _ in calls=[]; return none }; calls=[["x"]]; off.buildStyle()
    try check(off.styleTask == nil && calls.count == 1,"nothing is read while it is off")

    // Edits are kept only after Save, and can be undone.
    let k=replyKey(row), b3=board(); b3.suggestions[k]=Suggestion(state:.ready,text:"Hi Ana,\n\nThanks. Short now, call +44 20 7946 0000.\n\nBest,\nA",first:"Hi Ana,\n\nThanks. This is a much longer sentence that says the same thing twice over.\n\nBest,\nA")
    b3.startRemember(row); let shown=b3.remembering, count=b3.learned.edits.count; b3.copyReply(row,open:false)
    try check(shown?.before.hasPrefix("This is a much longer") == true && shown?.after == "Short now, call [number]." && shown?.note == "Keep it shorter" && count == 0 && b3.learned.edits.isEmpty,"the edit is shown before it is kept: \(shown.map{"\($0.before) -> \($0.after)"} ?? "none")")
    b3.saveRemembered(); let noted=b3.localNotes(row).joined(); let saved=try store.load().edits.count; b3.undoRemembered(row)
    try check(saved == 1 && noted.contains("Keep it shorter") && b3.learned.edits.isEmpty && (try store.load()).edits.isEmpty,"remembered, used and undone")
    b3.suggestions[k]!.text="Hi Ana,\n\nYour mark stands.\n\nBest,\nA"; b3.startRemember(row)
    try check(b3.remembering == nil && b3.suggestions[k]!.error.contains("sensitive"),"a sensitive edit is not kept")
    // What was learned reaches the cloud only example by example.
    let x=StyleExample(purpose:"Thanks",group:"g",text:"LEARNEDCANARY thanks.",account:"home"); b3.changeStyle{ $0.examples=[x] }
    b3.prefs.provider = .cloud; b3.prefs.cloudAccounts=["home"]
    let ask=ReplyAsk(row:row,text:"x",voice:Voice(examples:[VoiceExample(id:"s1",title:"",relationship:"",situation:"",reply:"SUPPLIEDCANARY",group:"peer",tags:["thanks"],localOnly:false),VoiceExample(id:"s2",title:"",relationship:"",situation:"",reply:"STUDENTCANARY",group:"student",tags:["thanks"],localOnly:true)]))
    let bare=b3.cloudExamples(ask); b3.prefs.cloudExamples=["s1","s2"]; b3.changeStyle{ $0.examples[0].cloud=true }; let allowed=b3.cloudExamples(ask).map{$0.reply}; b3.accounts=[MailAccount(id:"home",name:"Home",own:"a@x.ac.uk ")]
    try check(bare.isEmpty && Set(allowed) == ["SUPPLIEDCANARY","LEARNEDCANARY thanks."] && b3.cloudExamples(ask).map{$0.reply} == ["SUPPLIEDCANARY"],"examples stay here unless you allow each one: \(allowed)")
    let out=String(decoding:b3.exportStyle() ?? Data(),as:UTF8.self); try check(out.contains("LEARNEDCANARY") && !out.contains("\"account"),"an export holds only what you allowed")
    // A file that cannot be opened is not overwritten, and deleting brings back the supplied profile.
    let good=secret; secret=Data(repeating:1,count:32); let b4=board(); b4.needStyle(); let was=try Data(contentsOf:file); b4.changeStyle{ $0.edits=[StyleEdit(note:"n")] }
    try check(b4.styleNote.contains("could not be opened") && b4.learned.empty && (try Data(contentsOf:file)) == was,"an unreadable profile is left alone")
    secret=good; b4.deleteStyle()
    try check(!FileManager.default.fileExists(atPath:file.path) && secret == nil && b4.learned.empty && voiceNow(b4.prefs) == suppliedVoice,"deleted, with the supplied profile intact")
    let sent=try mailScript("sentmail"), plainScript=sent.components(separatedBy:"\n").filter{!$0.trimmingCharacters(in:.whitespaces).hasPrefix("--")}.joined(separator:"\n")
    try check(!["delete ","move ","send ","make new","set read status","set flag","save ","open "].contains{plainScript.contains($0)} && plainScript.contains("sent mailbox") && !plainScript.contains("inbox"),"the sent mail script only reads")
}
