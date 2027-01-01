import AppKit
import SwiftUI

// The app: its window, menus, menu bar icon and settings window.

@MainActor final class WindowApp:NSObject,NSApplicationDelegate,NSWindowDelegate {
    let board:Board
    var window:NSWindow?, settings:NSWindow?, item:NSStatusItem?, timer:Timer?
    var panel:NSPopover?, ticker:Timer?, keys:Any?
    init(_ board:Board) { self.board=board }
    @objc func refresh(_ sender:Any?) { board.refresh() }
    @objc func ask(_ sender:Any?) { show(nil); board.open(.ask) }
    @objc func newItem(_ sender:Any?) { show(nil); board.newItem() }
    @objc func today(_ sender:Any?) { show(nil); board.goToday() }
    @objc func month(_ sender:Any?) { show(nil); board.openMonth() }
    @objc func weekBack(_ sender:Any?) { board.week(-1) }
    @objc func weekOn(_ sender:Any?) { board.week(1) }
    @objc func show(_ sender:Any?) {
        let hidden = !(window?.isVisible ?? false)
        if window == nil { makeWindow() }
        NSApp.setActivationPolicy(.regular)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
        if hidden { board.opened() }
        if timer == nil {  // Moves the time line. It stops when the window closes.
            timer=Timer.scheduledTimer(withTimeInterval:30,repeats:true) { [weak self] _ in Task { @MainActor in self?.board.tick() } }
        }
    }
    @objc func filterAll(_ sender:Any?) { board.setFilter(.all) }
    @objc func filterReply(_ sender:Any?) { board.setFilter(.reply) }
    @objc func filterNew(_ sender:Any?) { board.setFilter(.new) }
    @objc func showSettings(_ sender:Any?) {
        board.openTab(board.settingsTab)
        if settings == nil {
            let w=NSWindow(contentRect:NSRect(x:0,y:0,width:580,height:620),styleMask:[.titled,.closable],backing:.buffered,defer:false)
            w.title="Settings"; w.isReleasedWhenClosed=false
            w.contentView=NSHostingView(rootView:SettingsView(board:board))
            w.center()
            settings=w
        }
        settings?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
    }
    func makeWindow() {
        let w=NSWindow(contentRect:NSRect(x:0,y:0,width:1120,height:760),styleMask:[.titled,.closable,.resizable,.miniaturizable,.fullSizeContentView],backing:.buffered,defer:false)
        w.title="Daily Briefing"
        w.titlebarAppearsTransparent=true
        w.isReleasedWhenClosed=false
        w.contentMinSize=NSSize(width:580,height:460)
        w.contentView=NSHostingView(rootView:BriefingRoot(board:board))
        let side=NSTitlebarAccessoryViewController(), buttons=NSHostingView(rootView:TitleButtons(board:board) { [weak self] in self?.showSettings(nil) })
        buttons.frame.size=buttons.fittingSize
        side.view=buttons; side.layoutAttribute = .trailing
        w.addTitlebarAccessoryViewController(side)
        w.delegate=self
        w.center()
        if !board.demo { w.setFrameAutosaveName("briefing") }
        window=w
    }
    func setMenuBar(_ on:Bool) {
        if on && item == nil {
            let i=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
            i.button?.image=NSImage(systemSymbolName:"sun.horizon",accessibilityDescription:"Daily Briefing")
            i.button?.imagePosition = .imageLeading
            i.button?.target=self; i.button?.action=#selector(clicked(_:))
            i.button?.sendAction(on:[.leftMouseUp,.rightMouseUp])
            item=i
        } else if !on, let i=item { panel?.close(); NSStatusBar.system.removeStatusItem(i); item=nil }
        // The next meeting comes from what is already loaded.
        let tick=item != nil && board.prefs.showMenuBarTicker
        if tick && ticker == nil {
            ticker=Timer.scheduledTimer(withTimeInterval:30,repeats:true) { [weak self] _ in Task { @MainActor in self?.showNext() } }
        } else if !tick { ticker?.invalidate(); ticker=nil }
        showNext()
    }
    func showNext() {
        guard let b=item?.button else { return }
        board.checkZone()
        let now=board.demo ? board.clock : Date()
        b.title=board.prefs.showMenuBarTicker ? tickerText(board.shown,now).map{" "+$0} ?? "" : ""
        if board.prefs.showMenuBarTicker && !board.demo && board.agendaReady && !cal.isDate(board.now,inSameDayAs:now) && !(window?.isVisible ?? false) { Task { await board.reloadAgenda() } }  // A new day.
    }
    @objc func clicked(_ sender:Any?) {
        guard let b=item?.button else { return }
        if NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true {
            panel?.close()
            let menu=NSMenu()
            menu.addItem(withTitle:"Open Daily Briefing",action:#selector(show(_:)),keyEquivalent:"").target=self
            menu.addItem(withTitle:"Settings…",action:#selector(showSettings(_:)),keyEquivalent:"").target=self
            menu.addItem(.separator())
            menu.addItem(withTitle:"Quit Daily Briefing",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"")
            menu.popUp(positioning:nil,at:NSPoint(x:0,y:b.bounds.maxY+5),in:b)
            return
        }
        if let p=panel, p.isShown { p.close(); return }
        if panel == nil {
            let p=NSPopover(), host=NSHostingController(rootView:MenuPanel(board:board,act:actions()))
            host.sizingOptions = .preferredContentSize
            p.behavior = .transient; p.contentViewController=host
            panel=p
        }
        if !board.demo { board.checkZone(); board.clock=Date() }
        if let p=panel, let v=p.contentViewController?.view { v.layoutSubtreeIfNeeded(); p.contentSize=v.fittingSize }  // Without a size it would not open.
        panel?.show(relativeTo:b.bounds,of:b,preferredEdge:.minY)
        if panel?.isShown != true { show(nil); return }  // For example, when the menu bar has no room for the icon.
        panel?.contentViewController?.view.window?.makeKey()
        Task { await board.reloadAgenda() }  // Calendar and Reminders only.
    }
    func actions() -> PopoverActions {
        func then(_ f:@escaping ()->Void)->()->Void { { [weak self] in self?.panel?.close(); self?.show(nil); f() } }
        let b=board
        return PopoverActions(open:then{},ask:then{ if b.panel != .ask { b.open(.ask) } },new:then{ if b.panel != .new { b.newItem() } },
                              settings:{ [weak self] in self?.panel?.close(); self?.showSettings(nil) },tasks:then{ b.goToday(); b.jump="tasks" },mail:then{ b.setFilter(.reply); b.jump="mail" },
                              prepare:{ [weak self] e in self?.panel?.close(); self?.show(nil); b.prepare(e) },reserve:{ [weak self] s in self?.panel?.close(); b.chooseLength(s) })
    }
    // Esc and the arrow keys, unless you are typing.
    func key(_ e:NSEvent) -> Bool {
        guard let w=window, e.window === w || (e.keyCode == 53 && board.showMonth), e.modifierFlags.intersection([.command,.option,.control,.shift]).isEmpty else { return false }
        let typing=w.firstResponder is NSText || w.firstResponder is NSDatePicker
        if e.keyCode == 53 {
            if typing && e.window === w { w.makeFirstResponder(nil); return true }
            return board.escape()
        }
        if typing || board.showMonth || !(e.keyCode == 123 || e.keyCode == 124) { return false }
        board.step(e.keyCode == 123 ? -1 : 1)
        return true
    }
    func applicationDidFinishLaunching(_ n:Notification) {
        board.onPrefs={ [weak self] p in self?.setMenuBar(p.menuBar && !(self?.board.demo ?? false)) }
        board.looking={ [weak self] in self?.window?.isVisible == true || self?.panel?.isShown == true || self?.ticker != nil }
        board.onScreen={ [weak self] in self?.window?.isVisible == true }
        board.watch()
        keys=NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] e in MainActor.assumeIsolated { self?.key(e) ?? false } ? nil : e }
        setMenuBar(board.prefs.menuBar && !board.demo)
        show(nil)
    }
    func windowWillClose(_ n:Notification) {
        guard n.object as? NSWindow === window else { return }
        timer?.invalidate(); timer=nil
        board.stopMail()
        settings?.close()  // Otherwise it would keep the app open without its window.
        if item != nil { NSApp.setActivationPolicy(.accessory) }  // Leaves only the menu bar icon.
    }
    func applicationShouldHandleReopen(_ a:NSApplication,hasVisibleWindows:Bool) -> Bool { show(nil); return false }
    func applicationShouldTerminateAfterLastWindowClosed(_ a:NSApplication) -> Bool { item == nil }
}
@MainActor func openWindow(_ demo:Bool,_ load:@escaping (Board) async -> Void) {
    let app=NSApplication.shared
    // A second copy brings the first one forward.
    if !demo, let id=Bundle.main.bundleIdentifier, let other=NSRunningApplication.runningApplications(withBundleIdentifier:id).first(where:{$0.processIdentifier != getpid() && $0.bundleURL?.pathExtension == "app"}), let u=other.bundleURL {
        NSWorkspace.shared.openApplication(at:u,configuration:NSWorkspace.OpenConfiguration()) { _,_ in exit(0) }
        RunLoop.main.run(until:Date().addingTimeInterval(5))
        return
    }
    let board=Board(demo ? demoMoment() : Date(),load)
    if demo { board.startDemo() }
    let delegate=WindowApp(board), bar=NSMenu()
    app.setActivationPolicy(.regular)
    func menu(_ title:String,_ items:[(String,Selector,String,AnyObject?)]) {
        let top=NSMenuItem(), m=NSMenu(title:title)
        for (t,a,k,target) in items { m.addItem(withTitle:t,action:a,keyEquivalent:k).target=target }
        top.submenu=m; bar.addItem(top)
    }
    menu("Daily Briefing",[("Settings…",#selector(WindowApp.showSettings(_:)),",",delegate),("Quit Daily Briefing",#selector(NSApplication.terminate(_:)),"q",nil)])
    menu("Edit",[("Cut",#selector(NSText.cut(_:)),"x",nil),("Copy",#selector(NSText.copy(_:)),"c",nil),("Paste",#selector(NSText.paste(_:)),"v",nil),("Select All",#selector(NSText.selectAll(_:)),"a",nil)])
    menu("File",[("New Event or Task…",#selector(WindowApp.newItem(_:)),"n",delegate),("Open Window",#selector(WindowApp.show(_:)),"o",delegate)])
    menu("Go",[("Today",#selector(WindowApp.today(_:)),"t",delegate),("Month…",#selector(WindowApp.month(_:)),"m",delegate),("Previous Week",#selector(WindowApp.weekBack(_:)),"[",delegate),("Next Week",#selector(WindowApp.weekOn(_:)),"]",delegate)])
    menu("Mail",[("All Unread",#selector(WindowApp.filterAll(_:)),"1",delegate),("May Need a Reply",#selector(WindowApp.filterReply(_:)),"2",delegate),("New",#selector(WindowApp.filterNew(_:)),"3",delegate)])
    menu("Window",[("Ask Briefing",#selector(WindowApp.ask(_:)),"k",delegate),("Refresh",#selector(WindowApp.refresh(_:)),"r",delegate),("Close",#selector(NSWindow.performClose(_:)),"w",nil)])
    app.mainMenu=bar
    app.delegate=delegate
    withExtendedLifetime(delegate) { app.run() }
}

// MARK: Fictional examples

func demoMoment() -> Date { cal.date(from:DateComponents(year:2027,month:2,day:8,hour:10,minute:10))! }
func demoWeek(_ now:Date) -> ([Event],[TaskRow]) {
    let d=cal.startOfDay(for:now)
    func at(_ day:Int,_ h:Int,_ m:Int=0)->Date { addDays(d,day).addingTimeInterval(Double(h*60+m)*60) }
    func ev(_ day:Int,_ a:(Int,Int),_ b:(Int,Int),_ t:String,_ p:String="",_ j:Bool=false)->Event {
        let teaching=["lecture","seminar","Tutorial","supervision","board","office hours"].contains{t.contains($0)}
        return Event(start:at(day,a.0,a.1),end:at(day,b.0,b.1),allDay:false,title:t,place:p,id:"demo-\(day)-\(a.0)",join:j ? URL(string:"https://teams.microsoft.com/l/meetup-join/example") : nil,
                     calendarID:teaching ? "teaching" : "work",calendar:teaching ? "Teaching" : "Work",colour:teaching ? RGB(r:0.60,g:0.40,b:0.88) : RGB(r:0.15,g:0.42,b:0.93))
    }
    return ([ev(0,(9,0),(9,45),"Team catch-up","Room 1.07"),ev(0,(12,0),(12,30),"Meeting with Mark","Microsoft Teams",true),ev(0,(13,30),(15,0),"Programme board","Boardroom 2"),
             ev(0,(16,0),(17,0),"Student office hours","",true),ev(1,(10,0),(12,0),"Finance lecture","Main Hall"),ev(1,(11,30),(12,30),"Department meeting","Room 2.14"),
             ev(2,(14,0),(15,0),"Research seminar","Main Hall"),ev(3,(9,30),(11,0),"Tutorial","Room 3.02"),ev(4,(13,0),(14,0),"PhD supervision","Office"),
             Event(start:addDays(d,2),end:addDays(d,3),allDay:true,title:"Reading day")],
            [TaskRow(due:addDays(d,-3),timed:false,title:"Submit expenses",id:"demo-expenses"),TaskRow(due:at(0,14),timed:true,title:"Release workshop materials"),TaskRow(due:d,timed:false,title:"Review revised manuscript"),
             TaskRow(due:addDays(d,2),timed:false,title:"Send teaching preferences"),TaskRow(due:nil,timed:false,title:"Read working paper")])
}
// What the demo window and the pictures show: an ordinary week in a small office. The checks and AI tests keep their own examples.
func showWeek(_ now:Date) -> ([Event],[TaskRow]) {
    let d=cal.startOfDay(for:now)
    func at(_ day:Int,_ h:Int,_ m:Int=0)->Date { addDays(d,day).addingTimeInterval(Double(h*60+m)*60) }
    func ev(_ day:Int,_ a:(Int,Int),_ b:(Int,Int),_ t:String,_ p:String="",_ client:Bool=false,_ j:Bool=false)->Event {
        Event(start:at(day,a.0,a.1),end:at(day,b.0,b.1),allDay:false,title:t,place:p,id:"demo-\(day)-\(a.0)",join:j ? URL(string:"https://teams.microsoft.com/l/meetup-join/example") : nil,
              calendarID:client ? "clients" : "work",calendar:client ? "Clients" : "Work",colour:client ? RGB(r:0.60,g:0.40,b:0.88) : RGB(r:0.15,g:0.42,b:0.93))
    }
    return ([ev(0,(9,0),(9,45),"Team catch-up","Meeting room 2"),ev(0,(12,0),(12,30),"Meeting with Mark","Microsoft Teams",false,true),ev(0,(13,30),(15,0),"Website review","Studio",true),
             ev(0,(16,0),(17,0),"Call with Harbour Café","",true,true),ev(1,(10,0),(12,0),"Project kick-off","Main office",true),ev(1,(11,30),(12,30),"Budget review","Meeting room 1"),
             ev(2,(14,0),(15,0),"Supplier visit","Warehouse"),ev(3,(9,30),(11,0),"Planning workshop","Meeting room 1"),ev(4,(13,0),(14,0),"Team lunch","Harbour Café")],
            [TaskRow(due:addDays(d,-3),timed:false,title:"Submit expenses",id:"demo-expenses"),TaskRow(due:at(0,14),timed:true,title:"Send the photos to the printer"),TaskRow(due:d,timed:false,title:"Book train tickets"),
             TaskRow(due:addDays(d,2),timed:false,title:"Renew the car insurance"),TaskRow(due:nil,timed:false,title:"Choose a new office chair")])
}
func showMail(_ now:Date) -> [MailRow] {
    func m(_ n:Int,_ ago:Double,_ who:String,_ subject:String,_ text:String,_ files:Int=0)->MailRow { MailRow(id:"M0\(n)",received:fmt(now.addingTimeInterval(-ago*3600),"yyyy-MM-dd HH:mm"),sender:who,subject:subject,preview:text,link:"M0\(n)@demo.example",attachments:files) }
    return [
        m(1,0.3,"Oakfield Dental <desk@example.org>","Your appointment on Thursday","Your check-up is booked for Thursday at 08:30. Please reply by 10:00 tomorrow to confirm that you can still come. Otherwise we will offer the time to someone else."),
        m(2,0.9,"Priya Example <priya@example.org>","New homepage","Hi, I have attached the new homepage. The pricing section is the part I am least sure about. Could you look at it when you have time? Any day this week is fine.",1),
        m(3,1.4,"Riverside Gym <hello@example.org>","Pool closed for repairs","For information only. The pool is closed on 15 February and reopens at 07:00 on 17 February. The gym and classes are open as usual."),
        m(4,2,"Shoe Shop <offers@example.com>","Winter sale","Save 20% on all boots this week, in our shops and online."),
        m(5,17,"Harbour Café <cafe@example.org>","Quote for the menu boards","Thanks for the quote. We would like to go ahead, but with 12 boards instead of 10. Could you send us a new price by 12 February?"),
        m(6,18,"Parcel Post <parcels@example.com>","Your parcel is on its way","Your parcel will arrive on Wednesday between 09:00 and 13:00. You do not need to be at home."),
        m(7,20,"Building Office <building@example.org>","Moving to the second floor","Dear all, thank you for your patience during the building work. The second floor is now finished, with new desks, better lighting and two extra meeting rooms. The move takes place at the end of the month, and boxes will be delivered to every desk the week before. A plan of the new floor is attached, together with a short guide to packing. Please send me your choice of desk by 16 February, and tell me if you need any special equipment. If we hear nothing by then, we will choose a desk for you.",2),
        m(8,22,"Northside Fair <team@example.org>","Your stand is confirmed","Thank you for applying to this year's fair. We are pleased to say that you have a stand near the main entrance. To keep it, please pay the fee of 250 euros by 20 February. The text for the printed guide is due on 1 March.")
    ]
}
func showLetters(_ now:Date) -> [Letter] {
    func l(_ out:Bool,_ ago:Int,_ subject:String,_ body:String)->Letter { Letter(sent:out,date:addDays(now,-ago),people:"Mark Ellis <mark@example.org>",subject:subject,link:"demo\(ago)@demo.example",body:body,files:subject.hasPrefix("Draft") ? 1 : 0) }
    return [l(false,27,"Spring launch","Shall we aim for a launch in March? Could you write the announcement?"),
            l(true,26,"Re: Spring launch","March works for me. I will write the announcement by the end of January."),
            l(false,18,"Re: Spring launch","I will send you the final photos by 12 February. Do we need a printed leaflet?"),
            l(true,10,"Draft announcement","The announcement is attached. I will check the prices before we meet."),
            l(false,7,"Re: Draft announcement","Thanks, it reads very well.")]
}
// Saves a picture of the fictional page only, for checking the layout.
@MainActor func demoImage(_ path:String,_ options:Set<String>) async throws {
    let now=demoMoment(), board=Board(now), dark=options.contains("dark"), wide = !options.contains("narrow")
    board.startDemo()
    if options.contains("offline") { board.checkPort=9 }  // Nothing listens here, so this shows the page without oMLX.
    await board.loadDemo(useAI:true)
    if options.contains("find") { board.panel = .find }
    if options.contains("ask") {
        board.panel = .ask
        for q in ["What do I need to prepare for tomorrow?","When can I fit in two hours of research this week?"] {
            var t=await board.reply(q); t.busy=false; board.turns.append(t)
        }
    }
    if options.contains("prepare") {
        board.prepare(board.events?.first{$0.title == "Meeting with Mark"})
        if !options.contains("form") { board.runPrepare(); await board.prepTask?.value }
    }
    if options.contains("kept") || options.contains("fromanswer") {
        board.panel = .ask
        var t=await board.reply("What do I need to prepare for tomorrow?"); t.items=Array(t.items.dropFirst(2).prefix(3))
        t.question="Who is waiting for something from me?"; t.answer="Confirm your appointment by 10:00 tomorrow [1].\nPriya would like you to look at the pricing section [2]."; t.ai=true
        board.turns=[t]
        if options.contains("fromanswer") { board.newItem(followUpDraft(t,board.day,now,board.prefs)); board.draft.links[2].on=false }
        else { board.keep(t); board.openKept=t.id; board.showKept = !options.contains("answer")
            let d=followUpDraft(t,board.day,now,board.prefs); let row=TaskRow(due:cal.startOfDay(for:now),timed:false,title:d.title); board.tasks?.append(row); board.taskLinks[linkKey(row)]=d.links }
    }
    if options.contains("event"), let e=board.events?.first(where:{$0.title == "Meeting with Mark"}) { board.toggleEvent(e) }
    if options.contains("working") { board.prep?.stage = .working; board.prep?.status="Reading 5 emails…"; board.prep?.at=2; board.prep?.part=0.4 }
    if options.contains("waiting") { board.waiting="M02"; board.summaries["M02"]=nil; board.reasons["M02"]=nil; board.reasons["M05"]="it contained a number that is not in the email"; board.summaries["M05"]=nil }
    if options.contains("email") { board.newFromEmail(board.mail[7],!options.contains("event")) }
    if options.contains("nextweek") { board.week(1) }
    if options.contains("new") { board.newItem(readDraft("Add lunch with Ana tomorrow at 12 for 90 minutes",now,board.prefs)) }
    if options.contains("tomorrow") { board.day=addDays(cal.startOfDay(for:now),1) }
    if options.contains("open") { board.expanded="M07"; board.showAllMail=true }
    if options.contains("reply") || options.contains("decision") {
        board.prefs.replies=true
        func put(_ n:Int,_ s:Suggestion) { board.suggestions[replyKey(board.mail[n])]=s }
        if board.replies.isEmpty { board.replies=["M01","M02","M05"] }
        var ready=Suggestion(state:.ready,by:cloudName); ready.text="Hi Priya,\n\nI can look at the pricing section on Wednesday. Could you send me the old version too?\n\nAll the best,\nSam"; ready.first=options.contains("edited") ? "Hi" : ready.text
        put(0,Suggestion(state:.decision,question:"Do you want to confirm Thursday at 08:30?",deadline:"by 10:00 tomorrow",by:cloudName)); put(1,ready); put(4,Suggestion(state:.context,question:"What is the new price for 12 boards?",by:cloudName))
        board.prefs.learnEdits=options.contains("edited")
        board.replyOpen=replyKey(board.mail[options.contains("decision") ? 0 : 1])
    }
    if options.contains("learned") {
        board.accounts=[MailAccount(id:"a",name:"Personal"),MailAccount(id:"b",name:"Work")]; board.prefs.learnSent=true; board.prefs.learnEdits=true; board.prefs.learnAccounts=["a"]; board.styleNote="Used 214 of 260 emails."
        board.learned=Learned(built:now,months:12,accounts:["a"],read:260,used:214,left:["forwarded":21,"duplicates":14,"bulk or automatic":11],groups:[StyleGroup(name:"Familiar colleague",guessed:false,count:120,mean:38,median:29,openings:["Hi":101,"none":19],closings:["Best":88,"none":32])],contractions:160,examples:[StyleExample(purpose:"Thanks",group:"Familiar colleague",text:"Got it, thank you. That answers my question.",date:now,account:"a")],edits:[StyleEdit(before:"I would be delighted to attend.",after:"Happy to come along.",note:"Prefer this wording",date:now)])
        board.stylePicks=[StyleExample(purpose:"Scheduling",group:"Less formal",text:"Tuesday is fine, but could we start a little later?",date:now,account:"a")]
    }
    let look=NSAppearance(named:dark ? .darkAqua : .aqua)!
    if options.contains("apple") { board.prefs.provider = .apple; apple.off={ nil } }
    if options.contains("settings") {
        for (o,t) in ["research":SettingsTab.research,"ai":.ai,"style":.style,"mail":.mail,"calendars":.calendars] where options.contains(o) { board.settingsTab=t }
        if options.contains("cloud") {
            board.prefs.provider = .cloud; board.keySaved=true; board.accounts=[MailAccount(id:"a",name:"Personal"),MailAccount(id:"b",name:"Work")]; board.prefs.cloudAccounts=["a"]; board.prefs.cloudCalendars=["home"]; board.prefs.cloudQuestions=true
        }
        board.openTab(board.settingsTab)
        return try await windowImage(SettingsView(board:board,height:options.contains("tall") ? 1750 : 620),NSSize(width:580,height:options.contains("tall") ? 1750 : 620),look,path)
    }
    if options.contains("cloud") { board.prefs.provider = .cloud; board.prefs.localOnly=options.contains("local") }
    await board.writeDay()
    if options.contains("closed") { board.digestHidden=board.clock }
    let page=options.contains("popover") ? AnyView(MenuPanel(board:board,act:PopoverActions())) : options.contains("month") ? AnyView(MonthView(board:board).background(Look.page)) : AnyView(BriefingPage(board:board,wide:wide,scrolls:false).frame(width:wide ? 1120 : 600))
    // A text box can only be drawn in a window.
    if options.contains("reply") || options.contains("decision") { return try await windowImage(page,NSSize(width:wide ? 1120 : 600,height:wide ? 1400 : 2150),look,path) }
    let r=ImageRenderer(content:page.environment(\.colorScheme,dark ? .dark : .light))
    r.scale=2
    var png:Data?
    look.performAsCurrentDrawingAppearance { png=(r.nsImage?.tiffRepresentation).flatMap{NSBitmapImageRep(data:$0)?.representation(using:.png,properties:[:])} }
    guard let p=png else { throw Problem("Could not draw the page.") }
    try p.write(to:URL(fileURLWithPath:path))
}
// Settings uses standard controls, which can only be drawn in a window. This one is never shown on screen.
@MainActor func windowImage<V:View>(_ v:V,_ size:NSSize,_ look:NSAppearance,_ path:String) async throws {
    let w=NSWindow(contentRect:NSRect(origin:.zero,size:size),styleMask:[.titled],backing:.buffered,defer:false), host=NSHostingView(rootView:v)
    w.appearance=look; w.contentView=host
    host.layoutSubtreeIfNeeded()
    try await Task.sleep(nanoseconds:400_000_000)
    guard let b=host.bitmapImageRepForCachingDisplay(in:host.bounds) else { throw Problem("Could not draw the page.") }
    look.performAsCurrentDrawingAppearance { host.cacheDisplay(in:host.bounds,to:b) }
    guard let p=b.representation(using:.png,properties:[:]) else { throw Problem("Could not draw the page.") }
    try p.write(to:URL(fileURLWithPath:path))
}
