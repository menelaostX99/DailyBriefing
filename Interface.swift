import AppKit
import SwiftUI

// The look of the window. Blue is for meetings, mint for free research time, and lavender only for AI.

// MARK: Style

func adaptive(_ light:(Double,Double,Double),_ dark:(Double,Double,Double)) -> Color {
    Color(nsColor:NSColor(name:nil) { a in
        let c=a.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua ? dark : light
        return NSColor(srgbRed:c.0,green:c.1,blue:c.2,alpha:1)
    })
}
enum Look {
    static let blue=adaptive((0.15,0.42,0.93),(0.45,0.66,1.0))
    static let mint=adaptive((0.13,0.55,0.35),(0.42,0.82,0.62))
    static let lavender=adaptive((0.46,0.33,0.86),(0.71,0.62,1.0))
    static let late=adaptive((0.80,0.24,0.20),(1.0,0.50,0.46))
    static let amber=adaptive((0.68,0.41,0.03),(0.96,0.72,0.30))        // Cautions.
    static let page=adaptive((1,1,1),(0.105,0.110,0.125))
    static let surface=adaptive((0.972,0.976,0.984),(0.135,0.142,0.165)) // The right-hand column.
    static let elevated=adaptive((1,1,1),(0.165,0.175,0.205))            // Cards and pills.
    static let digest=adaptive((0.982,0.980,0.972),(0.145,0.150,0.172))
    static let field=adaptive((1,1,1),(0.125,0.132,0.153))
    static let onColour=adaptive((1,1,1),(0.08,0.09,0.11))
    static let line=Color.primary.opacity(0.09)
    static let hover=Color.primary.opacity(0.04)
}
// A calendar's own colour, made darker on white and lighter on black so it stays visible.
func readable(_ c:RGB) -> Color {
    func light(_ x:(Double,Double,Double))->Double { 0.2126*x.0+0.7152*x.1+0.0722*x.2 }
    func mix(_ to:Double,_ enough:((Double,Double,Double))->Bool)->(Double,Double,Double) {
        var x=(c.r,c.g,c.b)
        for _ in 0..<12 where !enough(x) { x=(x.0+(to-x.0)*0.12,x.1+(to-x.1)*0.12,x.2+(to-x.2)*0.12) }
        return x
    }
    return adaptive(mix(0){light($0) < 0.62},mix(1){light($0) > 0.42})
}
// Movement is left out when Reduce Motion is on in System Settings.
@MainActor func smoothly(_ act:()->Void) {
    withAnimation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .spring(response:0.28,dampingFraction:0.86),act)
}
final class Hover:ObservableObject { @Published var on=false }
struct Rule:View { var body:some View { Rectangle().fill(Look.line).frame(height:1) } }
struct PillStyle:ButtonStyle {
    var colour:Color = .primary, filled=false
    func makeBody(configuration c:Configuration) -> some View {
        c.label.font(.system(size:12,weight:.medium)).foregroundColor(filled ? Look.onColour : colour)
            .padding(.horizontal,11).padding(.vertical,5)
            .background(RoundedRectangle(cornerRadius:7).fill(filled ? colour : Look.elevated))
            .overlay(RoundedRectangle(cornerRadius:7).strokeBorder(filled ? Color.clear : colour.opacity(0.28)))
            .opacity(c.isPressed ? 0.6 : 1).fixedSize()
    }
}
// A small rounded label, such as "in 18 min".
struct Badge:View {
    let text:String
    var colour:Color = .secondary, icon:String?=nil, outlined=false
    var body:some View {
        HStack(spacing:3) { if let i=icon { Image(systemName:i).font(.system(size:9.5)) }; Text(text) }
            .font(.system(size:11,weight:.semibold).monospacedDigit()).foregroundColor(colour).lineLimit(1).fixedSize()
            .padding(.horizontal,7).padding(.vertical,2)
            .background(Capsule().fill(outlined ? Look.elevated : colour.opacity(0.13)))
            .overlay(Capsule().strokeBorder(outlined ? Look.line : .clear))
    }
}
struct FileBadge:View {
    let count:Int
    var body:some View { Badge(text:"\(count)",icon:"paperclip",outlined:true).help(plural(count,"attachment")).accessibilityLabel(plural(count,"attachment")) }
}
struct Caution:View {
    let text:String
    var body:some View {
        HStack(alignment:.firstTextBaseline,spacing:6) { Image(systemName:"exclamationmark.triangle.fill").font(.system(size:10)); Text(text).fixedSize(horizontal:false,vertical:true) }
            .font(.system(size:12,weight:.medium)).foregroundColor(Look.amber).padding(.horizontal,9).padding(.vertical,4)
            .background(RoundedRectangle(cornerRadius:7).fill(Look.amber.opacity(0.13)))
    }
}
struct CloseButton:View {
    let act:()->Void
    var body:some View {
        Button(action:act) { Image(systemName:"xmark").font(.system(size:13)).foregroundColor(.secondary).frame(width:22,height:22).contentShape(Rectangle()) }.buttonStyle(.plain).help("Close (Esc)").accessibilityLabel("Close")
    }
}
// Moves gently while the AI works.
struct Shimmer:View {
    @Environment(\.accessibilityReduceMotion) var still
    var height:CGFloat=10
    var body:some View {
        TimelineView(.animation(minimumInterval:1/30,paused:still)) { t in
            let x=still ? 0.5 : -0.3+1.6*(t.date.timeIntervalSinceReferenceDate/1.8).truncatingRemainder(dividingBy:1), low=Look.lavender.opacity(0.14)
            RoundedRectangle(cornerRadius:4).fill(LinearGradient(stops:[(x-0.3,low),(x,Look.lavender.opacity(0.36)),(x+0.3,low)].map{Gradient.Stop(color:$0.1,location:min(max($0.0,0),1))},startPoint:.leading,endPoint:.trailing))
        }.frame(height:height).accessibilityHidden(true)
    }
}
// Places items in a row and starts a new row when there is no room.
struct Wrap:Layout {
    var spacing:CGFloat=8
    private func place(_ width:CGFloat,_ s:Subviews) -> ([CGPoint],CGSize) {
        var at=[CGPoint](), x:CGFloat=0, y:CGFloat=0, row:CGFloat=0, widest:CGFloat=0
        for v in s {
            let z=v.sizeThatFits(ProposedViewSize(width:width,height:nil))
            if x > 0 && x+z.width > width { x=0; y += row+spacing; row=0 }
            at.append(CGPoint(x:x,y:y)); x += z.width+spacing; row=max(row,z.height); widest=max(widest,x-spacing)
        }
        return (at,CGSize(width:widest,height:y+row))
    }
    func sizeThatFits(proposal p:ProposedViewSize,subviews s:Subviews,cache:inout ()) -> CGSize { place(p.width ?? .infinity,s).1 }
    func placeSubviews(in b:CGRect,proposal p:ProposedViewSize,subviews s:Subviews,cache:inout ()) {
        for (v,o) in zip(s,place(b.width,s).0) { v.place(at:CGPoint(x:b.minX+o.x,y:b.minY+o.y),proposal:ProposedViewSize(width:b.width,height:nil)) }
    }
}
struct Small:View {
    let text:String
    var colour:Color = .secondary
    var body:some View { Text(text).font(.system(size:12)).foregroundColor(colour).fixedSize(horizontal:false,vertical:true) }
}
struct Heading:View { let text:String; var body:some View { Text(text).font(.system(size:20,weight:.bold)) } }

// MARK: Header

struct DayButton:View {
    @ObservedObject var board:Board
    let day:Date, mark:Namespace.ID
    var body:some View {
        let on=cal.isDate(day,inSameDayAs:board.day), known=board.known(day), events = !known ? [] : board.shown.filter{onDay($0,day)}
        let free = known && !openSlots(day,board.clock,board.shown,board.prefs,board.prefs.session).isEmpty
        let due = !dueTasks(day,board.clock,board.shownTasks).isEmpty
        Button { board.go(day) } label: {
            VStack(spacing:4) {
                Text(fmt(day,cal.component(.day,from:day) == 1 ? "EEE, MMM" : "EEE")).font(.system(size:12)).foregroundColor(on ? Look.blue : .secondary).lineLimit(1)
                Text(fmt(day,"d")).font(.system(size:18,weight:on ? .bold : .medium)).foregroundColor(on ? Look.blue : .primary)
                HStack(spacing:3) {
                    if !events.isEmpty { Capsule().fill(Look.blue.opacity(0.55)).frame(width:14,height:4) }
                    if free { Capsule().fill(Look.mint.opacity(0.55)).frame(width:14,height:4) }
                    if due { Capsule().fill(Color.secondary.opacity(0.5)).frame(width:5,height:4) }
                }.frame(height:4)
            }
            .frame(maxWidth:.infinity).padding(.vertical,8)
            .background { if on { RoundedRectangle(cornerRadius:10).fill(Look.blue.opacity(0.11)).overlay(RoundedRectangle(cornerRadius:10).strokeBorder(Look.blue.opacity(0.28))).matchedGeometryEffect(id:"day",in:mark) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help([events.isEmpty ? "" : plural(events.count,"event"),free ? "time for research" : "",due ? "tasks due" : ""].filter{!$0.isEmpty}.joined(separator:", "))
        .accessibilityLabel(fmt(day,"EEEE d MMMM")).accessibilityAddTraits(on ? .isSelected : [])
    }
}
struct HeaderArea:View {
    @ObservedObject var board:Board
    let wide:Bool
    @Namespace var mark
    var body:some View {
        let layout=wide ? AnyLayout(HStackLayout(spacing:24)) : AnyLayout(VStackLayout(alignment:.leading,spacing:14))
        layout {
            VStack(alignment:.leading,spacing:4) {
                Button { board.openMonth() } label: {
                    HStack(spacing:8) {
                        Text(fmt(board.day,cal.isDate(board.day,equalTo:board.clock,toGranularity:.year) ? "EEEE, d MMMM" : "EEE, d MMMM yyyy")).font(.system(size:27,weight:.bold)).lineLimit(1).minimumScaleFactor(0.7)
                        Image(systemName:"chevron.down").font(.system(size:13,weight:.semibold)).foregroundColor(.secondary)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).help("Show the month (⌘M)").accessibilityLabel(fmt(board.day,"EEEE d MMMM yyyy")+", show the month")
                    .popover(isPresented:$board.showMonth,arrowEdge:.bottom) { MonthView(board:board) }
                ViewThatFits(in:.horizontal) { status(2); status(1); status(0) }.frame(height:26)
            }.frame(width:wide ? 392 : nil,alignment:.leading)
            if wide { Rectangle().fill(Look.line).frame(width:1,height:54) }
            HStack(spacing:4) {
                StepButton(icon:"chevron.left",name:"Previous week (⌘[)") { board.week(-1) }
                ForEach(0..<7,id:\.self) { DayButton(board:board,day:addDays(board.strip,$0),mark:mark) }
                StepButton(icon:"chevron.right",name:"Next week (⌘])") { board.week(1) }
            }.frame(maxWidth:.infinity)
        }
    }
    func status(_ room:Int) -> some View {
        HStack(spacing:10) {
            if !board.onToday { Button { board.goToday() } label: { HStack(spacing:4) { Image(systemName:"arrow.uturn.backward").font(.system(size:10,weight:.semibold)); Text("Today") } }.buttonStyle(PillStyle(colour:Look.blue)).help("Back to today (⌘T)") }
            Text(board.headline).font(.system(size:14)).foregroundColor(.secondary).lineLimit(1)
            if room > 0, let p=board.pulse { Button { if board.panel != .find { board.open(.find) } } label: { Badge(text:room == 2 ? p : p.replacingOccurrences(of:" in 7 days",with:"").replacingOccurrences(of:" reserved",with:""),colour:Look.mint,icon:"leaf.fill") }.buttonStyle(.plain).help("Research time in your working hours. Click to find a time.") }
        }
    }
}

// MARK: Today at a glance

struct DigestBar:View {
    @ObservedObject var board:Board
    var body:some View {
        let items=board.digest, words=board.wantsDay && !board.dayText.isEmpty
        VStack(spacing:0) {
            if board.canDigest && board.digestClosed {
                Button { withAnimation(.easeInOut(duration:0.16)) { board.digestHidden=nil } } label: {
                    HStack(spacing:14) {
                        Image(systemName:"sun.horizon.fill").font(.system(size:14)).foregroundColor(Look.amber)
                        Text("Today at a glance").font(.system(size:13,weight:.semibold))
                        Spacer(minLength:0)
                        Image(systemName:"chevron.down").font(.system(size:11,weight:.semibold)).foregroundColor(.secondary).frame(width:20,height:16)
                    }.padding(.horizontal,14).padding(.vertical,8).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("Show today at a glance").accessibilityLabel("Show today at a glance")
                .background(RoundedRectangle(cornerRadius:10).fill(Look.digest)).overlay(RoundedRectangle(cornerRadius:10).strokeBorder(Look.line))
                .padding(.horizontal,28).padding(.bottom,16)
            } else if words || !items.isEmpty {
                HStack(alignment:.firstTextBaseline,spacing:14) {
                    Image(systemName:"sun.horizon.fill").font(.system(size:14)).foregroundColor(Look.amber)
                    VStack(alignment:.leading,spacing:9) {
                        if words { Text("Today at a glance").font(.system(size:13,weight:.semibold)); DayText(board:board) }
                        if !items.isEmpty {
                            Wrap(spacing:14) {
                                if !words { Text("Today at a glance").font(.system(size:13,weight:.semibold)) }
                                ForEach(items) { i in
                                    Button { board.follow(i) } label: {
                                        HStack(alignment:.firstTextBaseline,spacing:6) { Circle().fill(i.colour).frame(width:7,height:7).alignmentGuide(.firstTextBaseline){$0[.bottom]+1}; Text(i.text).font(.system(size:13).monospacedDigit()).foregroundColor(.primary.opacity(0.75)).multilineTextAlignment(.leading) }.contentShape(Rectangle())
                                    }.buttonStyle(.plain).help(i.help)
                                }
                            }
                        }
                    }.frame(maxWidth:.infinity,alignment:.leading)
                    Button { withAnimation(.easeInOut(duration:0.16)) { board.digestHidden=board.clock } } label: { Image(systemName:"chevron.up").font(.system(size:11,weight:.semibold)).foregroundColor(.secondary).frame(width:20,height:16).contentShape(Rectangle()) }
                        .buttonStyle(.plain).help("Close. Click again to open it.").accessibilityLabel("Close today at a glance")
                }
                .padding(.horizontal,14).padding(.vertical,10)
                .background(RoundedRectangle(cornerRadius:10).fill(Look.digest)).overlay(RoundedRectangle(cornerRadius:10).strokeBorder(Look.line))
                .padding(.horizontal,28).padding(.bottom,16)
            }
        }.onChange(of:board.dayKey,initial:true) { board.needDay() }
    }
}

// MARK: Schedule

struct NowLine:View {
    let clock:Date
    var body:some View {
        HStack(spacing:8) {
            Text(fmt(clock,"HH:mm")).font(.system(size:12,weight:.medium).monospacedDigit())
            Circle().frame(width:7,height:7)
            Rectangle().frame(height:1).opacity(0.5)
        }.foregroundColor(Look.late).padding(.leading,12).accessibilityLabel("Now, "+fmt(clock,"HH:mm"))
    }
}
struct SlotRow:View {
    let slot:Slot, busy:Bool, action:()->Void
    var body:some View {
        HStack(spacing:12) {
            Text(fmt(slot.start,"HH:mm")+"–"+fmt(slot.end,"HH:mm")).font(.system(size:13,weight:.medium).monospacedDigit()).fixedSize()
            Image(systemName:"leaf").font(.system(size:13)).foregroundColor(Look.mint)
            Text(lengthText(slot.minutes)+" for research").font(.system(size:14)).lineLimit(1)
            Spacer(minLength:6)
            Button("Reserve",action:action).buttonStyle(PillStyle(colour:Look.mint)).disabled(busy).help("Add a research session to Calendar")
        }
        .padding(.horizontal,12).padding(.vertical,10)
        .background(RoundedRectangle(cornerRadius:10).fill(Look.mint.opacity(0.10))).overlay(RoundedRectangle(cornerRadius:10).strokeBorder(Look.mint.opacity(0.22)))
    }
}
struct PrepareButton:View {
    let act:()->Void
    var body:some View {
        Button(action:act) { HStack(spacing:4) { Image(systemName:"sparkle").font(.system(size:10)); Text("Prepare") }.font(.system(size:12,weight:.medium)).foregroundColor(Look.lavender).padding(.horizontal,9).padding(.vertical,5).background(RoundedRectangle(cornerRadius:7).fill(Look.lavender.opacity(0.12))).contentShape(Rectangle()).fixedSize() }
            .buttonStyle(.plain).help("Look through earlier emails for this meeting")
    }
}
struct EventRow:View {
    @ObservedObject var board:Board
    let line:DayLine, day:Date
    var named=false  // Shows which calendar it is in.
    @StateObject var hover=Hover()
    var body:some View {
        let e=line.event!, own=e.title == sessionTitle, tint=own ? Look.mint : Look.blue, open=board.expandedEvent == eventKey(e), live=line.current || line.next
        let bar=own || !board.prefs.useCalendarColors ? tint : (e.colour.map(readable) ?? tint)
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:10) {
                Button { board.toggleEvent(e) } label: {
                    HStack(alignment:.top,spacing:14) {
                        VStack(alignment:.leading,spacing:2) {
                            Text(e.allDay ? "All day" : (e.start < day ? "ongoing" : fmt(e.start,"HH:mm"))).font(.system(size:13,weight:.semibold).monospacedDigit())
                            if !e.allDay { Text(e.end > addDays(day,1) ? "continues" : (e.end == addDays(day,1) ? "24:00" : fmt(e.end,"HH:mm"))).font(.system(size:12).monospacedDigit()).foregroundColor(.secondary) }
                        }.frame(width:62,alignment:.leading)
                        RoundedRectangle(cornerRadius:2).fill(bar.opacity(live || e.colour != nil ? 1 : 0.45)).frame(width:3.5)
                        VStack(alignment:.leading,spacing:3) {
                            HStack(alignment:.firstTextBaseline,spacing:8) {
                                Text(e.title).font(.system(size:14,weight:.semibold)).fixedSize(horizontal:false,vertical:true)
                                if let c=countdown(line,board.clock) { Badge(text:c,colour:line.current ? Look.late : tint) }
                            }
                            let place=e.place.isEmpty ? (e.join != nil ? "Online" : "") : e.place, extra=named ? e.calendar : ""
                            if !(place+extra).isEmpty {
                                HStack(spacing:5) {
                                    if !place.isEmpty { Image(systemName:e.join != nil ? "video" : "mappin.and.ellipse").font(.system(size:11)) }
                                    Text([place,extra].filter{!$0.isEmpty}.joined(separator:"  ·  ")).font(.system(size:12)).lineLimit(2)
                                }.foregroundColor(.secondary)
                            }
                            if line.clash { Small(text:"Overlaps with another event",colour:Look.late) }
                        }
                        Spacer(minLength:0)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).help(open ? "Show less" : "Show details").accessibilityHint(open ? "Shows less" : "Shows who is invited and the notes")
                if e.end > board.clock && !e.allDay && !own {
                    let shows=live || open || hover.on
                    PrepareButton { board.prepare(e) }.opacity(shows ? 1 : 0).allowsHitTesting(shows).animation(.easeInOut(duration:0.15),value:shows)
                }
                if let u=e.join, e.end > board.clock { Button("Join") { if !board.demo { NSWorkspace.shared.open(u) } }.buttonStyle(PillStyle(colour:Look.blue,filled:live)).help("Join at "+(u.host ?? "")) }
            }.fixedSize(horizontal:false,vertical:true)
            if open { EventDetail(board:board,event:e).padding(.leading,76).padding(.top,10).transition(.opacity) }
            if line.current && e.end > e.start {
                GeometryReader { g in ZStack(alignment:.leading) { Capsule().fill(tint.opacity(0.15)); Capsule().fill(tint.opacity(0.7)).frame(width:g.size.width*min(1,max(0,board.clock.timeIntervalSince(e.start)/e.end.timeIntervalSince(e.start)))) } }
                    .frame(height:2).padding(.top,8).accessibilityHidden(true)
            }
        }
        .padding(.horizontal,12).padding(.vertical,10)
        .background(RoundedRectangle(cornerRadius:10).fill(live ? tint.opacity(0.09) : (hover.on || open ? Look.hover : .clear)))
        .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(live ? tint.opacity(0.26) : (open ? Look.line : .clear)))
        .opacity(line.past && !open ? 0.45 : 1).onHover{hover.on=$0}
    }
}
struct EventDetail:View {
    @ObservedObject var board:Board
    let event:Event
    var body:some View {
        let d=board.details[eventKey(event)]
        VStack(alignment:.leading,spacing:10) {
            Rule()
            if let d=d {
                if !d.people.isEmpty {
                    Wrap(spacing:6) {
                        ForEach(d.people.prefix(8),id:\.self) { p in
                            HStack(spacing:5) { Image(systemName:"person.crop.circle.fill").font(.system(size:12)).foregroundColor(.secondary); Text(p.label).lineLimit(1) }
                                .font(.system(size:12)).padding(.horizontal,8).padding(.vertical,3).background(Capsule().fill(Look.elevated)).overlay(Capsule().strokeBorder(Look.line)).help(p.address)
                        }
                        if d.people.count > 8 { Small(text:"and \(d.people.count-8) more").padding(.vertical,3) }
                    }
                }
                if !d.notes.isEmpty { Text(d.notes).font(.system(size:12.5)).foregroundColor(.primary.opacity(0.8)).lineSpacing(2).fixedSize(horizontal:false,vertical:true).textSelection(.enabled) }
                if d.people.isEmpty && d.notes.isEmpty { Small(text:"No one else is invited, and there are no notes.") }
            } else { Small(text:"Reading…") }
            if let u=calendarURL(event) {
                Button { if !board.demo { NSWorkspace.shared.open(u) } } label: { HStack(spacing:4) { Text("Open in Calendar"); Image(systemName:"arrow.up.right").font(.system(size:10,weight:.semibold)) }.font(.system(size:12,weight:.medium)).foregroundColor(Look.blue).contentShape(Rectangle()) }.buttonStyle(.plain)
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}
struct TaskLine:View {
    @ObservedObject var board:Board
    let task:TaskRow
    @StateObject var hover=Hover()
    var body:some View {
        let done=board.done.contains(task.id) && !task.id.isEmpty, late=isLate(task,board.clock) && !done
        HStack(spacing:12) {
            Button { board.toggle(task) } label: {
                Image(systemName:done ? "checkmark.circle.fill" : "circle").font(.system(size:17)).foregroundColor(done ? Look.mint : .secondary).contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(task.id.isEmpty).help(done ? "Mark as not done" : "Mark as done in Reminders").accessibilityLabel(done ? "Mark as not done" : "Mark as done")
            Button { if !board.demo, let u=reminderURL(task) { NSWorkspace.shared.open(u) } } label: {
                HStack {
                    Text(task.title).font(.system(size:14)).strikethrough(done).foregroundColor(done ? .secondary : .primary).fixedSize(horizontal:false,vertical:true)
                    Spacer(minLength:8)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).help("Open in Reminders")
            if late && !task.id.isEmpty {
                Button { board.chooseDay(task) } label: { HStack(spacing:4) { Image(systemName:"calendar.badge.clock").font(.system(size:10)); Text("Reschedule") } }
                    .buttonStyle(PillStyle(colour:.secondary)).opacity(hover.on ? 1 : 0).allowsHitTesting(hover.on).animation(.easeInOut(duration:0.15),value:hover.on).help("Move the due date in Reminders")
            }
            if let d=task.due {
                Text(d < cal.startOfDay(for:board.clock) ? fmt(d,"d MMM") : (task.timed ? fmt(d,"HH:mm") : "")).font(.system(size:12,weight:late ? .semibold : .regular).monospacedDigit()).foregroundColor(late ? Look.late : .secondary)
            }
            if case let l=board.links(task), !l.isEmpty {
                Button { board.openLinks(task) } label: { Image(systemName:"link").font(.system(size:12)).foregroundColor(Look.blue).frame(width:20,height:20).contentShape(Rectangle()) }
                    .buttonStyle(.plain).help(l.count == 1 ? "Open "+l[0].title : "Open one of \(l.count) linked items").accessibilityLabel("Open linked items")
            }
        }.padding(.vertical,7).frame(minHeight:38).contentShape(Rectangle()).onHover{hover.on=$0}
            .contextMenu { if late && !task.id.isEmpty { Button("Reschedule…") { board.chooseDay(task) } } }
    }
}
struct ScheduleArea:View {
    @ObservedObject var board:Board
    var body:some View {
        let today=cal.isDate(board.day,inSameDayAs:board.clock)
        let lines=dayLines(board.day,board.clock,board.shown,board.prefs), due=dueTasks(board.day,board.clock,board.shownTasks)
        let named=Set(board.shown.map{$0.calendarID}).count > 1
        let undated=board.shownTasks.filter{$0.due == nil}.sorted{$0.title < $1.title}
        VStack(alignment:.leading,spacing:0) {
            HStack {
                Heading(text:"Schedule").id("schedule")
                Spacer()
                Button { board.newItem() } label: {
                    HStack(spacing:5) { Image(systemName:"plus"); Text("New") }.font(.system(size:13)).foregroundColor(board.panel == .new ? Look.blue : .primary).contentShape(Rectangle())
                }.buttonStyle(.plain).help("Add an event or task (⌘N)").padding(.trailing,14)
                Button { board.open(.find) } label: {
                    HStack(spacing:6) { Image(systemName:"viewfinder"); Text("Find time") }.font(.system(size:13)).foregroundColor(board.panel == .find ? Look.mint : .primary).contentShape(Rectangle())
                }.buttonStyle(.plain).help("Find time for research in the next seven days")
            }.padding(.bottom,12)
            if !board.agendaReady || (board.events != nil && !board.known(board.day)) { Small(text:board.missed.contains(monthStart(board.day)) ? "Calendar could not be read for this day. Refresh to try again." : "Reading Calendar and Reminders…") }
            else {
                if board.events == nil { Small(text:"Calendar is unavailable. Check its access in System Settings, Privacy & Security.",colour:Look.late).padding(.bottom,8) }
                VStack(spacing:6) {
                    ForEach(lines) { l in
                        switch l.kind {
                        case .now: NowLine(clock:l.start)
                        case .slot: SlotRow(slot:Slot(start:l.start,end:l.end),busy:board.reserving) { board.chooseLength(Slot(start:l.start,end:l.end)) }
                        case .event: EventRow(board:board,line:l,day:board.day,named:named)
                        }
                    }
                }
                if board.events != nil && !lines.contains(where:{$0.kind != .now}) { Small(text:today ? "Nothing else scheduled today." : "Nothing scheduled.").padding(.top,6) }
                Rule().padding(.vertical,18)
                Text(today ? "Due today" : (board.day < board.today ? "Still open from " : "Due on ")+fmt(board.day,"EEEE d MMMM")).font(.system(size:16,weight:.bold)).padding(.bottom,4).id("tasks")
                if board.tasks == nil { Small(text:"Reminders is unavailable. Check its access in System Settings, Privacy & Security.",colour:Look.late) }
                else if due.isEmpty { Small(text:"No tasks due.").padding(.vertical,6) }
                ForEach(Array(due.enumerated()),id:\.offset) { k,t in
                    if k > 0 { Rule() }
                    TaskLine(board:board,task:t)
                }
                if !undated.isEmpty {
                    Button { withAnimation(.easeInOut(duration:0.2)) { board.showUndated.toggle() } } label: {
                        HStack(spacing:5) {
                            Text(plural(undated.count,"task")+" without a date").font(.system(size:12))
                            Image(systemName:board.showUndated ? "chevron.up" : "chevron.down").font(.system(size:9,weight:.semibold))
                        }.foregroundColor(.secondary).contentShape(Rectangle())
                    }.buttonStyle(.plain).padding(.top,10)
                    if board.showUndated {
                        ForEach(Array(undated.prefix(20).enumerated()),id:\.offset) { _,t in TaskLine(board:board,task:t) }
                        if undated.count > 20 { Small(text:"\(undated.count-20) more in Reminders") }
                    }
                }
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}

// MARK: Unread mail

struct MailLine:View {
    @ObservedObject var board:Board
    let row:MailRow
    var body:some View {
        let summary=board.summaries[row.id], open=board.expanded == row.id, added=board.reminder(for:row), dates=board.dates[row.id] ?? []
        HStack(alignment:.top,spacing:10) {
            Circle().fill(board.fresh.contains(row.id) ? Look.blue : .clear).frame(width:8,height:8).padding(.top,5)
                .help("New since you last opened the briefing").accessibilityLabel("New").accessibilityHidden(!board.fresh.contains(row.id))
            VStack(alignment:.leading,spacing:3) {
                Button { withAnimation(.easeInOut(duration:0.2)) { board.expanded=open ? nil : row.id } } label: {
                    VStack(alignment:.leading,spacing:3) {
                        HStack(spacing:7) {
                            Text(senderName(row.sender)).font(.system(size:14,weight:.semibold)).lineLimit(1).help(row.sender)
                            if row.attachments > 0 && board.prefs.showAttachmentBadges { FileBadge(count:row.attachments) }
                        }
                        Text(row.subject).font(.system(size:13)).lineLimit(open ? nil : 1)
                        if let s=summary {
                            HStack(alignment:.firstTextBaseline,spacing:6) {
                                Image(systemName:"sparkle").font(.system(size:10)).foregroundColor(Look.lavender).help("Written by \(board.writer)")
                                Text(s).font(.system(size:12.5)).foregroundColor(.secondary).fixedSize(horizontal:false,vertical:true)
                            }
                        } else if board.waiting == row.id {
                            HStack(spacing:6) { Image(systemName:"sparkle").font(.system(size:10)); Text(board.prefs.useCloud ? "Summarising with OpenRouter…" : "Summarising on this Mac…").font(.system(size:12.5,weight:.medium)) }.foregroundColor(Look.lavender)
                            Shimmer().frame(maxWidth:280).padding(.vertical,2)
                        } else {
                            if let r=board.reasons[row.id], r != "not reached" { Caution(text:"No AI summary: \(r).").padding(.vertical,2) }
                            if !row.preview.isEmpty && !open { Small(text:clean(row.preview,120)) }
                        }
                        if board.replies.contains(row.id) { Text("May need a reply").font(.system(size:11.5,weight:.medium)).foregroundColor(Look.lavender).padding(.horizontal,8).padding(.vertical,3).background(RoundedRectangle(cornerRadius:6).fill(Look.lavender.opacity(0.12))).padding(.top,2).help("Suggested by \(board.writer). It can be wrong.") }
                    }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                }.buttonStyle(.plain).help(open ? "Show less" : "Show more")
                ReplyArea(board:board,row:row)
                if open {
                    VStack(alignment:.leading,spacing:8) {
                        if !dates.isEmpty { Small(text:"Also mentions "+dates.joined(separator:", ")) }
                        if !row.preview.isEmpty { Text(clean(row.preview,700)).font(.system(size:12.5)).foregroundColor(.primary.opacity(0.8)).lineSpacing(2).fixedSize(horizontal:false,vertical:true).textSelection(.enabled) }
                        Wrap(spacing:8) {
                            Button("Open in Mail") { if !board.demo { openInMail(row.link) } }.buttonStyle(PillStyle(colour:Look.blue)).disabled(row.link.isEmpty).help("Opening an email normally marks it as read")
                            Button("＋ Task") { board.newFromEmail(row,true) }.buttonStyle(PillStyle(colour:Look.blue)).help("Make a task with a link to this email. You check it before it is added.")
                            if board.prefs.replies, board.suggestion(row).map({$0.hidden}) ?? true { Button("Draft reply") { board.draftAnyway(row) }.buttonStyle(PillStyle(colour:Look.lavender)).help("Say what to reply and get a draft. Nothing is sent.") }
                            Button("＋ Event") { board.newFromEmail(row,false) }.buttonStyle(PillStyle(colour:Look.blue)).help("Make an event with a link to this email. You check it before it is added.")
                        }
                    }.padding(.top,6).transition(.opacity)
                }
            }
            VStack(alignment:.trailing,spacing:8) {
                Text(shortStamp(row.received,board.clock)).font(.system(size:12).monospacedDigit()).foregroundColor(.secondary).fixedSize()
                Button { if let t=added { if !board.demo, let u=reminderURL(t) { NSWorkspace.shared.open(u) } } else { board.addReminder(row) } } label: {
                    Image(systemName:added == nil ? "plus.circle" : "checkmark.circle.fill").font(.system(size:16)).foregroundColor(added == nil ? .secondary : Look.mint).contentShape(Rectangle())
                }.buttonStyle(.plain).help(added == nil ? "Add to Reminders" : "In Reminders. Click to open it.").accessibilityLabel(added == nil ? "Add to Reminders" : "Open in Reminders")
            }
        }.padding(.vertical,11)
    }
}
func shortStamp(_ s:String,_ now:Date) -> String {
    guard let d=stampDate(s) else { return s }
    let days=cal.dateComponents([.day],from:cal.startOfDay(for:d),to:cal.startOfDay(for:now)).day ?? 0
    return days == 0 ? fmt(d,"HH:mm") : (days == 1 ? "Yesterday" : fmt(d,"d MMM"))
}
struct FilterPills:View {
    @ObservedObject var board:Board
    @Namespace var mark
    var body:some View {
        HStack(spacing:8) {
            ForEach(Array(MailFilter.allCases.enumerated()),id:\.element) { k,f in
                let on=board.filter == f, n=f == .all ? board.mail.count : (f == .reply ? board.replies.count : board.fresh.count)
                Button { board.setFilter(f) } label: {
                    HStack(spacing:6) { Text(f.rawValue).font(.system(size:12,weight:.medium)); Text("\(n)").font(.system(size:11,weight:.semibold).monospacedDigit()).opacity(0.65) }
                        .foregroundColor(on ? Look.blue : .secondary).padding(.horizontal,11).padding(.vertical,5)
                        .background { Capsule().fill(Look.elevated); if on { Capsule().fill(Look.blue.opacity(0.14)).matchedGeometryEffect(id:"filter",in:mark) } }
                        .overlay(Capsule().strokeBorder(on ? Look.blue.opacity(0.4) : Look.line)).contentShape(Capsule()).fixedSize()
                }.buttonStyle(.plain).help("\(f.rawValue) (⌘\(k+1))").accessibilityLabel("\(f.rawValue), \(n)").accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}
struct MailArea:View {
    @ObservedObject var board:Board
    var body:some View {
        let all=board.filtered, part=board.showAllMail ? all : Array(all.prefix(5))
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:12) {
                Heading(text:"Unread mail")
                Spacer()
                if !board.mail.isEmpty { Text("\(part.count) of \(all.count)").font(.system(size:12).monospacedDigit()).foregroundColor(.secondary) }
            }.padding(.bottom,board.mail.isEmpty ? 4 : 10)
            if !board.mail.isEmpty { FilterPills(board:board).padding(.bottom,6) }
            if let w=board.warning { Small(text:w,colour:Look.late).padding(.vertical,6) }
            if board.mail.isEmpty && board.warning == nil {
                HStack(spacing:12) {
                    Small(text:board.busy ? "Reading Mail…" : "No unread mail.")
                    if board.readingMail { Button("Cancel") { board.stopMail() }.buttonStyle(PillStyle(colour:.secondary)) }
                }.padding(.vertical,8)
            }
            else if all.isEmpty && !board.mail.isEmpty { Small(text:"No emails match this filter.").padding(.vertical,8) }
            ForEach(part,id:\.id) { r in
                if r.id != part.first?.id { Rule() }
                MailLine(board:board,row:r)
            }
            if all.count > 5 {
                Rule()
                Button { withAnimation(.easeInOut(duration:0.2)) { board.showAllMail.toggle() } } label: {
                    HStack(spacing:6) {
                        Text(board.showAllMail ? "Show fewer" : "Show \(all.count-5) more").font(.system(size:13))
                        Image(systemName:board.showAllMail ? "chevron.up" : "chevron.down").font(.system(size:10,weight:.semibold))
                    }.foregroundColor(Look.blue).contentShape(Rectangle())
                }.buttonStyle(.plain).padding(.vertical,12)
            }
            VStack(alignment:.leading,spacing:4) {
                if !board.aiStatus.isEmpty { Small(text:board.aiStatus) }
                if !board.mailNote.isEmpty && !board.mail.isEmpty { Small(text:board.mailNote) }
                if !board.summaries.isEmpty { Small(text:"AI can make mistakes. Check the original email before acting.") }
            }.opacity(0.85).padding(.top,8)
            if board.prefs.provider == .cloud { LocalOnlySwitch(board:board).padding(.top,10) }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}

// MARK: Find time

struct FindArea:View {
    @ObservedObject var board:Board
    var body:some View {
        let found=findTimes(board.wanted,board.clock,board.shown,board.prefs), usual=[30,60,90,120]
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Image(systemName:"leaf").font(.system(size:16)).foregroundColor(Look.mint)
                Heading(text:"Find time")
                Spacer()
                CloseButton { board.open(.mail) }
            }
            HStack(spacing:8) {
                ForEach(usual,id:\.self) { m in Button(lengthText(m)) { board.wanted=m }.buttonStyle(PillStyle(colour:Look.mint,filled:board.wanted == m)) }
            }
            HStack(spacing:10) {
                Small(text:"Custom")
                Button { board.wanted=max(15,board.wanted-15) } label: { Image(systemName:"minus").frame(width:12,height:14) }.buttonStyle(PillStyle()).accessibilityLabel("Shorter")
                Text(lengthText(board.wanted)).font(.system(size:13,weight:.medium).monospacedDigit()).frame(minWidth:66)
                Button { board.wanted=min(480,board.wanted+15) } label: { Image(systemName:"plus").frame(width:12,height:14) }.buttonStyle(PillStyle()).accessibilityLabel("Longer")
            }
            if board.events == nil { Small(text:"Calendar is unavailable, so free time cannot be worked out.",colour:Look.late) }
            else if found.best.isEmpty && found.other.isEmpty { Small(text:"No gap that long in the next seven days. Try a shorter session or change your working hours in Settings.") }
            else {
                if !found.best.isEmpty { group(board.prefs.period == .any ? "Next seven days" : "In the "+board.prefs.period.rawValue,found.best) }
                if !found.other.isEmpty { group("Other times",found.other) }
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    func group(_ title:String,_ slots:[Slot]) -> some View {
        VStack(alignment:.leading,spacing:0) {
            Text(title).font(.system(size:12,weight:.semibold)).foregroundColor(.secondary).padding(.bottom,4)
            ForEach(Array(slots.enumerated()),id:\.offset) { k,s in
                if k > 0 { Rule() }
                HStack {
                    VStack(alignment:.leading,spacing:2) {
                        Text(fmt(s.start,"EEEE d MMMM")).font(.system(size:14,weight:.medium))
                        Small(text:fmt(s.start,"HH:mm")+"–"+fmt(s.end,"HH:mm"))
                    }
                    Spacer()
                    Button("Reserve") { board.book(s) }.buttonStyle(PillStyle(colour:Look.mint)).disabled(board.reserving)
                }.padding(.vertical,9)
            }
        }
    }
}

// MARK: Page

struct BriefingPage:View {
    @ObservedObject var board:Board
    let wide:Bool
    var scrolls=true
    var body:some View {
        VStack(spacing:0) {
            HeaderArea(board:board,wide:wide).padding(.horizontal,28).padding(.top,scrolls ? 6 : 18).padding(.bottom,16)
            DigestBar(board:board)
            Rule()
            if wide {
                HStack(alignment:.top,spacing:0) {
                    column(ScheduleArea(board:board))
                    Rectangle().fill(Look.line).frame(width:1)
                    Group {
                        if board.panel == .prepare { PrepareArea(board:board,scrolls:scrolls).frame(maxWidth:.infinity).transition(.move(edge:.trailing).combined(with:.opacity)) }
                        else if board.panel == .ask { AskArea(board:board,scrolls:scrolls).frame(maxWidth:.infinity).transition(.move(edge:.trailing).combined(with:.opacity)) } else { column(side) }
                    }.frame(maxHeight:.infinity,alignment:.top).background(Look.surface)
                }
            } else if board.panel == .prepare { PrepareArea(board:board,scrolls:scrolls).transition(.opacity) }
            else if board.panel == .ask { AskArea(board:board,scrolls:scrolls).transition(.opacity) }
            else { column(VStack(alignment:.leading,spacing:28) { if board.panel == .find || board.panel == .new { side; ScheduleArea(board:board) } else { ScheduleArea(board:board); Rule(); side.id("mail") } }) }
        }.background(Look.page.ignoresSafeArea())
    }
    @ViewBuilder var side:some View {
        ZStack(alignment:.top) {
            if board.panel == .find { FindArea(board:board).transition(.move(edge:.trailing).combined(with:.opacity)) }
            else if board.panel == .new { NewArea(board:board,scrolls:scrolls).transition(.move(edge:.trailing).combined(with:.opacity)) }
            else { MailArea(board:board).transition(.opacity) }
        }
    }
    @ViewBuilder func column<V:View>(_ v:V) -> some View {
        let inner=v.padding(.horizontal,28).padding(.vertical,20)
        if scrolls {
            ScrollViewReader { r in
                ScrollView { inner }.frame(maxWidth:.infinity,maxHeight:.infinity)
                    .onChange(of:board.jump) { _,to in if let t=to { withAnimation(.easeInOut(duration:0.2)) { r.scrollTo(t,anchor:.top) }; DispatchQueue.main.async { board.jump=nil } } }
            }
        } else { inner.frame(maxWidth:.infinity,alignment:.topLeading) }
    }
}
struct BriefingRoot:View {
    let board:Board
    var body:some View { GeometryReader { g in BriefingPage(board:board,wide:g.size.width >= 860) }.frame(minWidth:520,minHeight:460) }
}
struct TitleButtons:View {
    @ObservedObject var board:Board
    let settings:()->Void
    var body:some View {
        HStack(spacing:4) {
            IconButton(icon:"arrow.clockwise",name:board.busy ? "Updating…" : "Refresh (⌘R)") { board.refresh() }.disabled(board.busy).opacity(board.busy ? 0.35 : 1)
            IconButton(icon:"gearshape",name:"Settings (⌘,)",act:settings)
            Button { board.open(.ask) } label: {
                HStack(spacing:5) { Image(systemName:"sparkle").font(.system(size:12)); Text("Ask").font(.system(size:13,weight:.medium)) }
                    .foregroundColor(Look.lavender).padding(.horizontal,11).padding(.vertical,4)
                    .background(Capsule().fill(Look.lavender.opacity(board.panel == .ask ? 0.24 : 0.12))).overlay(Capsule().strokeBorder(Look.lavender.opacity(0.35))).contentShape(Capsule())
            }.help("Ask about your calendar, tasks and unread mail (⌘K)").padding(.leading,6)
        }.buttonStyle(.plain).padding(.trailing,14).frame(height:28)
    }
}
struct IconButton:View {
    let icon:String, name:String, act:()->Void
    @StateObject var hover=Hover()
    var body:some View {
        Button(action:act) { Image(systemName:icon).font(.system(size:14)).foregroundColor(.secondary).frame(width:28,height:28).background(RoundedRectangle(cornerRadius:7).fill(hover.on ? Look.hover : .clear)).contentShape(Rectangle()) }
            .buttonStyle(.plain).help(name).accessibilityLabel(name).onHover{hover.on=$0}
    }
}

// MARK: What the page works out from what is already loaded, without AI

func eventKey(_ e:Event) -> String { "\(e.id)_\(e.title)_\(Int(e.start.timeIntervalSince1970))" }
func shortLength(_ m:Int) -> String { m < 60 ? "\(m) min" : "\(m/60) h"+(m%60 == 0 ? "" : " \(m%60) min") }
// "in 18 min" for the next event within two hours, or what is left of the one happening now.
func countdown(_ l:DayLine,_ now:Date) -> String? {
    guard let e=l.event, !e.allDay else { return nil }
    if l.current { return shortLength(max(1,Int((e.end.timeIntervalSince(now)/60).rounded(.up))))+" left" }
    let m=Int((e.start.timeIntervalSince(now)/60).rounded(.up))
    return l.next && m <= 120 ? "in "+shortLength(max(1,m)) : nil
}
func hours(_ m:Int) -> String { let h=(Double(m)/30).rounded()/2; return (h == h.rounded() ? "\(Int(h))" : String(format:"%.1f",h))+" h" }
struct DigestItem:Identifiable, Equatable { enum Kind { case clash, late, reply, slot }; let id:Kind, text:String, help:String; var slot:Slot?=nil
    var colour:Color { switch id { case .clash,.late: return Look.late; case .reply: return Look.lavender; case .slot: return Look.mint } } }
func digestItems(_ events:[Event],_ tasks:[TaskRow],_ replies:Int,_ reply:Date?,_ now:Date,_ p:Prefs) -> [DigestItem] {
    let today=cal.startOfDay(for:now)
    var out=[DigestItem]()
    let left=dayLines(today,now,events,p).filter{$0.clash && !$0.past}, late=tasks.filter{isLate($0,now)}.count
    let clashes=left.filter{ a in left.contains{ $0.id != a.id && $0.start < a.end && $0.end > a.start } }.count  // An overlap with something finished no longer matters.
    if clashes > 0 { out.append(DigestItem(id:.clash,text:"\(clashes) events overlap",help:"Show them")) }
    if late > 0 { out.append(DigestItem(id:.late,text:plural(late,"overdue task"),help:"Go to your tasks")) }
    if replies > 0 { out.append(DigestItem(id:.reply,text:"\(plural(replies,"email")) may need a reply"+(reply.map{" (first date mentioned: \(daysBetween(now,$0) == 0 ? "today" : (daysBetween(now,$0) == 1 ? "tomorrow" : fmt($0,"d MMMM"))))"} ?? ""),help:"Show only these")) }
    // The longest gap, in the preferred part of the day if there is one.
    if let noon=time(today,720) {
        let all=openSlots(today,now,events,p,p.session), good=all.filter{ p.period == .any || (p.period == .morning ? $0.start < noon : $0.end > noon) }
        if let s=(good.isEmpty ? all : good).max(by:{$0.minutes < $1.minutes}) { out.append(DigestItem(id:.slot,text:"Best research time: \(fmt(s.start,"HH:mm"))–\(fmt(s.end,"HH:mm"))",help:"Reserve some of it",slot:s)) }
    }
    return out
}
// Open hours over the seven days shown, or progress towards the goal from Monday to Sunday.
func pulseText(_ from:Date,_ now:Date,_ events:[Event],_ p:Prefs) -> String? {
    if p.weeklyResearchGoalMinutes > 0 {
        let a=monday(from), b=addDays(a,7), done=events.filter{$0.title == sessionTitle && !$0.allDay && $0.start >= a && $0.start < b}.reduce(0){$0+Int($1.end.timeIntervalSince($1.start)/60)}
        return "\(hours(done)) of \(hours(p.weeklyResearchGoalMinutes)) reserved"
    }
    let m=(0..<7).reduce(0){$0+openSlots(addDays(from,$1),now,events,p,p.session).reduce(0){$0+$1.minutes}}
    return m == 0 ? nil : "\(hours(m)) open in 7 days"
}
@MainActor extension Board {
    var pulse:String? {
        guard agendaReady, events != nil else { return nil }
        let from=prefs.weeklyResearchGoalMinutes > 0 ? monday(day) : strip
        return (0..<7).allSatisfy{known(addDays(from,$0))} ? pulseText(prefs.weeklyResearchGoalMinutes > 0 ? day : strip,clock,shown,prefs) : nil
    }
    func needGoal() { if prefs.weeklyResearchGoalMinutes > 0 { need(monday(day),addDays(monday(day),7)) } }
    var canDigest:Bool { prefs.showMorningDigest && onToday && agendaReady }
    var digest:[DigestItem] {
        guard canDigest, !digestClosed else { return [] }
        return digestItems(shown,shownTasks.filter{!done.contains($0.id) || $0.id.isEmpty},replies.count,replies.compactMap{firstDates[$0]}.min(),clock,prefs)
    }
    func follow(_ i:DigestItem) {
        switch i.id {
        case .clash: jump="schedule"
        case .late: jump="tasks"
        case .reply: setFilter(.reply); jump="mail"
        case .slot: if let s=i.slot { chooseLength(s) }
        }
    }
    func toggleEvent(_ e:Event) {
        let k=eventKey(e)
        withAnimation(.easeInOut(duration:0.16)) { expandedEvent=expandedEvent == k ? nil : k }
        if expandedEvent == nil || details[k] != nil { return }
        if demo { details[k]=e.title == "Meeting with Mark" ? Detail(people:[Person(name:"Mark Ellis",address:"mark@example.org")],notes:"Agree the launch date, and decide whether to print a leaflet.") : Detail(); return }
        Task { let d=await detail(e); details[k]=d }
    }
    // Closes one thing at a time. False if there was nothing to close.
    func escape() -> Bool {
        if showMonth { showMonth=false; return true }
        if panel == .prepare && prep?.stage == .working { cancelPrepare(); return true }
        if panel == .new { dismissNew(); return true }
        if panel != .mail { stopPrepare(); prep=nil; withAnimation(.easeInOut(duration:0.2)) { panel = .mail }; return true }
        if replyOpen != nil { withAnimation(.easeInOut(duration:0.16)) { replyOpen=nil }; return true }
        if expanded != nil || expandedEvent != nil { withAnimation(.easeInOut(duration:0.16)) { expanded=nil; expandedEvent=nil }; return true }
        return false
    }
    func step(_ n:Int) { go(addDays(day,n)) }
}
