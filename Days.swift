import SwiftUI

// Moving between days: the week strip, the month view and Today. Further days are read from Calendar one month at a time, only when shown.

func monthStart(_ d:Date) -> Date { cal.date(from:cal.dateComponents([.year,.month],from:d))! }
func daysBetween(_ a:Date,_ b:Date) -> Int { cal.dateComponents([.day],from:cal.startOfDay(for:a),to:cal.startOfDay(for:b)).day ?? 0 }
// The strip starts today and moves in steps of seven days, so weeks never overlap.
func stripStart(_ day:Date,_ today:Date) -> Date { addDays(cal.startOfDay(for:today),Int((Double(daysBetween(today,day))/7).rounded(.down))*7) }
// Six weeks, from the Monday on or before the 1st.
func monthGrid(_ month:Date) -> [Date] { let first=monday(monthStart(month)); return (0..<42).map{addDays(first,$0)} }
func joinEvents(_ a:[Event],_ b:[Event]) -> [Event] {
    var seen=Set<String>()
    return (a+b).filter{ $0.id.isEmpty || seen.insert($0.id+"\($0.start.timeIntervalSince1970)").inserted }
}
@MainActor extension Board {
    var today:Date { cal.startOfDay(for:clock) }
    var onToday:Bool { cal.isDate(day,inSameDayAs:clock) }
    // False until Calendar has been read for that day, so an unread day never looks free.
    func known(_ d:Date) -> Bool { demo || (d >= cal.startOfDay(for:now) && daysBetween(now,d) < 8) || months.contains(monthStart(d)) }
    func go(_ d:Date) {
        let to=cal.startOfDay(for:d)
        smoothly { day=to; strip=stripStart(to,clock) }
        need(strip,addDays(strip,7)); needGoal()
    }
    func goToday() { showMonth=false; go(clock) }
    func week(_ n:Int) { go(addDays(day,7*n)) }
    func openMonth() { month=monthStart(day); showMonth=true; needMonth() }
    func moveMonth(_ n:Int) { month=cal.date(byAdding:.month,value:n,to:month) ?? month; needMonth() }
    func needMonth() { let g=monthGrid(month); need(g[0],addDays(g[41],1)) }
    func need(_ from:Date,_ to:Date) {
        if demo || events == nil { return }
        var m=monthStart(from)
        while m < to {
            let next=cal.date(byAdding:.month,value:1,to:m)!, all=(0..<daysBetween(m,next)).map{addDays(m,$0)}.filter{$0 >= from && $0 < to}
            if !months.contains(m) && !reading.contains(m) && !all.allSatisfy(known) { read(m,next) }
            m=next
        }
    }
    private func read(_ m:Date,_ next:Date) {
        reading.insert(m)
        let round=loadRound
        Task {
            let found=await readEvents(m,next)
            guard round == loadRound else { return }  // Refreshed meanwhile.
            reading.remove(m)
            if let f=found { events=joinEvents(events ?? [],f); months.insert(m); missed.remove(m) } else { missed.insert(m) }
        }
    }
    func forgetMonths() { loadRound += 1; months=[]; reading=[]; missed=[] }
}

struct StepButton:View {
    let icon:String, name:String, act:()->Void
    var body:some View {
        Button(action:act) { Image(systemName:icon).font(.system(size:13,weight:.semibold)).foregroundColor(.secondary).frame(width:22,height:44).contentShape(Rectangle()) }
            .buttonStyle(.plain).help(name).accessibilityLabel(name)
    }
}
struct MonthView:View {
    @ObservedObject var board:Board
    var body:some View {
        VStack(spacing:10) {
            HStack(spacing:4) {
                Text(fmt(board.month,"MMMM yyyy")).font(.system(size:15,weight:.bold))
                Spacer()
                Button("Today") { board.goToday() }.buttonStyle(PillStyle(colour:Look.blue))
                StepButton(icon:"chevron.left",name:"Previous month") { board.moveMonth(-1) }.frame(height:26)
                StepButton(icon:"chevron.right",name:"Next month") { board.moveMonth(1) }.frame(height:26)
            }
            let days=monthGrid(board.month)
            HStack(spacing:2) { ForEach(0..<7,id:\.self) { Text(fmt(days[$0],"EEE")).font(.system(size:11)).foregroundColor(.secondary).frame(width:38,height:18) } }
            VStack(spacing:2) { ForEach(0..<6,id:\.self) { w in HStack(spacing:2) { ForEach(0..<7,id:\.self) { cell(days[w*7+$0]) } } } }
            HStack(spacing:14) { key(Look.blue,"Events"); key(.secondary,"Tasks due"); Spacer() }
        }.padding(16).frame(width:310)
    }
    func key(_ c:Color,_ s:String) -> some View { HStack(spacing:5) { Circle().fill(c.opacity(0.6)).frame(width:5,height:5); Text(s).font(.system(size:11)).foregroundColor(.secondary) } }
    func cell(_ d:Date) -> some View {
        let on=cal.isDate(d,inSameDayAs:board.day), now=cal.isDate(d,inSameDayAs:board.clock), inside=cal.isDate(d,equalTo:board.month,toGranularity:.month)
        let busy=board.known(d) && board.shown.contains{onDay($0,d)}
        let due=board.shownTasks.contains{ $0.due.map{cal.isDate($0,inSameDayAs:d)} ?? false }
        return Button { board.showMonth=false; board.go(d) } label: {
            VStack(spacing:3) {
                Text(fmt(d,"d")).font(.system(size:13,weight:on || now ? .bold : .regular)).foregroundColor(on || now ? Look.blue : .primary)
                HStack(spacing:3) {
                    if busy { Circle().fill(Look.blue.opacity(0.6)).frame(width:4,height:4) }
                    if due { Circle().fill(Color.secondary.opacity(0.6)).frame(width:4,height:4) }
                }.frame(height:4)
            }
            .frame(width:38,height:36)
            .background(RoundedRectangle(cornerRadius:8).fill(Look.blue.opacity(on ? 0.13 : 0)))
            .overlay(RoundedRectangle(cornerRadius:8).strokeBorder(now ? Look.blue.opacity(0.5) : .clear))
            .opacity(inside ? 1 : 0.35).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(fmt(d,"EEEE d MMMM yyyy")).accessibilityAddTraits(on ? .isSelected : [])
    }
}
func daysTest(_ check:(Bool,String) throws -> Void) throws {
    let now=demoMoment(), d=cal.startOfDay(for:now)
    try check([0,6,7,13,-1,-7,-8].map{daysBetween(d,stripStart(addDays(d,$0),now))} == [0,0,7,7,-7,-7,-14],"week strip")
    let march=monthGrid(cal.date(from:DateComponents(year:2027,month:3,day:31))!), feb=monthGrid(now)
    try check(march.count == 42 && fmt(march[0],"EEE d MMM") == "Mon 1 Mar" && fmt(feb[0],"EEE d MMM") == "Mon 1 Feb" && Set(march).count == 42 && march.contains(addDays(march[0],30)),"month grid")
    let oct=monthGrid(cal.date(from:DateComponents(year:2027,month:10,day:5))!)
    try check(fmt(oct[0],"EEE d MMM") == "Mon 27 Sep" && oct.allSatisfy{$0 == cal.startOfDay(for:$0)},"month grid across the clock change")
    var a=Event(start:now,end:now,allDay:false,title:"A"); a.id="1"
    var b=a; b.id="2"
    let later=Event(start:addDays(now,7),end:addDays(now,7),allDay:false,title:"A",id:"1")
    try check(joinEvents([a,b],[a,later]).count == 3,"months joined without doubles")
}
