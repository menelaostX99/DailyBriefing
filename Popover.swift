import AppKit
import SwiftUI

// The menu bar panel, and the next meeting beside its icon. Opening it reads Calendar and Reminders again, but not Mail.

// What is on now or next today. A meeting about to start takes over from the one before it.
func upNext(_ events:[Event],_ now:Date) -> Event? {
    let list=events.filter{!$0.allDay && $0.title != sessionTitle && $0.end > now && $0.start < addDays(cal.startOfDay(for:now),1)}.sorted{$0.start < $1.start}
    let on=list.last{$0.start <= now}, next=list.first{$0.start > now}
    if let n=next, n.start.timeIntervalSince(now) <= 600 { return n }
    return on ?? next
}
// Such as "12:00 Mark · 18m". Nil unless a meeting is on or starts within the hour.
func tickerText(_ events:[Event],_ now:Date) -> String? {
    guard let e=upNext(events,now), e.start.timeIntervalSince(now) <= 3600 else { return nil }
    let m=max(1,Int(((e.start > now ? e.start : e.end).timeIntervalSince(now)/60).rounded(.up)))
    return (e.start > now ? fmt(e.start,"HH:mm")+" " : "")+clean(e.title,18)+" · "+(m < 100 ? "\(m)m" : "\(m/60)h")+(e.start > now ? "" : " left")
}
struct PopoverActions { var open:()->Void={}, ask:()->Void={}, new:()->Void={}, settings:()->Void={}, tasks:()->Void={}, mail:()->Void={}, prepare:(Event)->Void={ _ in }, reserve:(Slot)->Void={ _ in } }
struct MenuPanel:View {
    @ObservedObject var board:Board
    let act:PopoverActions
    var body:some View {
        let now=board.clock, today=cal.startOfDay(for:now), next=upNext(board.shown,now), gap=openSlots(today,now,board.shown,board.prefs,board.prefs.session).first
        let due=dueTasks(today,now,board.shownTasks).filter{!board.done.contains($0.id) || $0.id.isEmpty}, late=due.filter{isLate($0,now)}.count
        VStack(alignment:.leading,spacing:12) {
            HStack(alignment:.firstTextBaseline,spacing:8) {
                Text("Daily Briefing").font(.system(size:15,weight:.bold))
                Text(fmt(now,"EEE d MMM")).font(.system(size:12.5)).foregroundColor(.secondary)
                Spacer()
                HStack(spacing:2) {
                    IconButton(icon:"arrow.clockwise",name:board.busy ? "Updating…" : "Refresh, including Mail") { board.refresh() }.disabled(board.busy).opacity(board.busy ? 0.35 : 1)
                    IconButton(icon:"gearshape",name:"Settings",act:act.settings)
                }
            }
            if !board.agendaReady { Small(text:"Reading Calendar and Reminders…") }
            else if board.events == nil { Small(text:"Calendar is unavailable. Check its access in System Settings, Privacy & Security.",colour:Look.late) }
            else if let e=next {
                let live=e.start <= now, m=Int(((live ? e.end : e.start).timeIntervalSince(now)/60).rounded(.up))
                VStack(alignment:.leading,spacing:6) {
                    Text(live ? "NOW · \(shortLength(max(1,m)).uppercased()) LEFT" : "UP NEXT · IN \(shortLength(max(1,m)).uppercased())").font(.system(size:11,weight:.bold).monospacedDigit()).foregroundColor(live ? Look.late : Look.blue)
                    Text(e.title).font(.system(size:15,weight:.semibold)).lineLimit(2).fixedSize(horizontal:false,vertical:true)
                    HStack(spacing:5) {
                        Image(systemName:e.join != nil ? "video" : "clock").font(.system(size:11))
                        Text(fmt(e.start,"HH:mm")+"–"+fmt(e.end,"HH:mm")+(e.place.isEmpty ? "" : "  ·  "+e.place)).font(.system(size:12.5).monospacedDigit()).lineLimit(1)
                    }.foregroundColor(.secondary)
                    HStack(spacing:8) {
                        if let u=e.join { Button("Join") { if !board.demo { NSWorkspace.shared.open(u) } }.buttonStyle(PillStyle(colour:Look.blue,filled:true)) }
                        PrepareButton { act.prepare(e) }
                    }.padding(.top,3)
                }.frame(maxWidth:.infinity,alignment:.leading).modifier(Card(colour:Look.blue))
            } else { Text("No more meetings today.").font(.system(size:13)).foregroundColor(.secondary).frame(maxWidth:.infinity,alignment:.leading).modifier(Card(colour:.secondary)) }
            if let s=gap {
                HStack {
                    VStack(alignment:.leading,spacing:3) {
                        HStack(spacing:6) { Image(systemName:"leaf.fill").font(.system(size:11)).foregroundColor(Look.mint); Text(fmt(s.start,"HH:mm")+"–"+fmt(s.end,"HH:mm")).font(.system(size:14,weight:.semibold).monospacedDigit()) }
                        Small(text:lengthText(s.minutes)+" open for research")
                    }
                    Spacer()
                    Button("Reserve") { act.reserve(s) }.buttonStyle(PillStyle(colour:Look.mint)).disabled(board.reserving)
                }.modifier(Card(colour:Look.mint))
            }
            HStack(spacing:10) {
                tile(board.tasks == nil ? "No access to tasks" : plural(due.count,"task")+" due",late > 0 ? "\(late) overdue" : "None overdue",late > 0 ? Look.late : .secondary,.primary,act.tasks)
                tile("\(board.replies.count) may need a reply",board.mailRead == nil && !board.demo ? "Mail not read yet" : plural(board.fresh.count,"new email"),board.fresh.isEmpty ? .secondary : Look.blue,board.replies.isEmpty ? .primary : Look.lavender,act.mail)
            }
            if let r=board.mailRead, now.timeIntervalSince(r) > 900 { Small(text:"Mail was last read "+(cal.isDate(r,inSameDayAs:now) ? "at " : "on "+fmt(r,"d MMM")+" at ")+fmt(r,"HH:mm")+". Refresh for the latest.").opacity(0.85) }
            if board.prefs.provider == .cloud { LocalOnlySwitch(board:board) }
            Rule()
            HStack(spacing:8) {
                Button(action:act.ask) { HStack(spacing:4) { Image(systemName:"sparkle").font(.system(size:10)); Text("Ask") } }.buttonStyle(PillStyle(colour:Look.lavender))
                Button("＋ New",action:act.new).buttonStyle(PillStyle(colour:.secondary))
                Spacer()
                Button(action:act.open) { Text("Open window  ⌘O").font(.system(size:12.5,weight:.medium)).foregroundColor(Look.blue).contentShape(Rectangle()) }.buttonStyle(.plain).keyboardShortcut("o",modifiers:.command)
            }
        }.padding(16).frame(width:348).background(Look.page)
    }
    func tile(_ a:String,_ b:String,_ dot:Color,_ colour:Color,_ go:@escaping ()->Void) -> some View {
        Button(action:go) {
            VStack(alignment:.leading,spacing:4) {
                Text(a).font(.system(size:13,weight:.semibold)).foregroundColor(colour).lineLimit(1).minimumScaleFactor(0.85)
                HStack(spacing:5) { Circle().fill(dot).frame(width:6,height:6); Text(b).font(.system(size:12)).foregroundColor(dot).lineLimit(1) }
            }.frame(maxWidth:.infinity,alignment:.leading).padding(10).background(RoundedRectangle(cornerRadius:10).fill(Look.surface)).overlay(RoundedRectangle(cornerRadius:10).strokeBorder(Look.line)).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
struct Card:ViewModifier {
    let colour:Color
    func body(content:Content) -> some View { content.padding(12).background(RoundedRectangle(cornerRadius:10).fill(colour.opacity(0.09))).overlay(RoundedRectangle(cornerRadius:10).strokeBorder(colour.opacity(0.24))) }
}
