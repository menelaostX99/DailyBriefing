import Foundation

// Removes signatures, disclaimers and quoted history from an email before it is shortened and sent to the model.
// It is deliberately cautious. When in doubt the text stays.

private func hit(_ s:String,_ pattern:String) -> Bool { s.range(of:pattern,options:[.regularExpression,.caseInsensitive]) != nil }
private let signOff=#"^(many thanks|thanks|thank you|thanks again|with thanks|thanks and regards|(with )?(kind(est)?|best|warm(est)?) (regards|wishes)|(best|warm|kind) regards|regards|all the best|best|cheers|yours sincerely|yours faithfully|sincerely|bw|kr)( and (regards|best wishes))?\s*[,.!]*$"#
private let legal=#"intended (only |solely )?for the|intended recipient|received this (e-?mail|message) in error|before printing|consider the environment|registered (charity|company) (number|no)"#
private let keepAnyway=#"\?|\b(please|could you|can you|let me know)\b|\b(deadline|due|by|before|until)\b.*(\d|today|tomorrow|monday|tuesday|wednesday|thursday|friday|saturday|sunday)|\b\d{1,2}(st|nd|rd|th)? (jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)"#

func cleanEmail(_ raw:String,subject:String="") -> String {
    let lines=raw.replacingOccurrences(of:"\r\n",with:"\n").components(separatedBy:CharacterSet(charactersIn:"\n\r\u{2028}\u{2029}\u{0B}"))
        .map{$0.replacingOccurrences(of:"\u{A0}",with:" ").trimmingCharacters(in:.whitespaces)}
    let kept=withoutSignature(withoutHistory(withoutBanner(lines),subject))
    let text=kept.joined(separator:"\n").trimmingCharacters(in:.whitespacesAndNewlines)
    return text.isEmpty ? raw : text
}
// "CAUTION: this email came from outside the organisation" and similar, at the very top only.
private func withoutBanner(_ lines:[String]) -> [String] {
    guard let i=lines.firstIndex(where:{!$0.isEmpty}), hit(lines[i],#"^\W*(caution|warning|external( e-?mail)?)\b"#), hit(lines[i],#"outside|external|originated"#) else { return lines }
    // The message can follow on the same line, so only the warning's own sentences go.
    var rest=lines[i]
    while let end=rest.range(of:#"[.!:]+(\s+|$)"#,options:.regularExpression) {
        guard hit(String(rest[..<end.upperBound]),#"^\W*(caution|warning|external( e-?mail)?)\W*$|(originated|sent|came|is) from (outside|an external)|outside (of )?(the|our|your) (organi[sz]ation|university|company)|(click|open|careful|cautious|caution).*(links?|attachments?)"#) else { break }
        rest=String(rest[end.upperBound...])
    }
    return [rest]+lines[(i+1)...]
}
private func withoutHistory(_ lines:[String],_ subject:String) -> [String] {
    // A forwarded message is the point of the email, so it stays.
    if hit(subject,#"^\s*(fw|fwd)\s*:"#) { return lines }
    for i in lines.indices {
        let l=lines[i], two=i+1 < lines.count ? l+" "+lines[i+1] : l
        let wrote=hit(l,#"^on .{6,250} wrote:$"#) || (hit(l,"^on .*[0-9]") && !hit(l,"wrote:") && hit(two,#"^on .{6,300} wrote:$"#))
        let header=hit(l,#"^\*?from:\*? "#) && lines[(i+1)..<min(i+5,lines.count)].contains{hit($0,#"^\*?(sent|date):"#)}
        let original=hit(l,#"^-{2,}\s*original message\s*-{2,}$"#)
        guard wrote || header || original else { continue }
        let above=Array(lines[..<i]), said=above.joined(separator:" ")
        if said.trimmingCharacters(in:CharacterSet(charactersIn:" _-")).count < 3 { return lines }  // Nothing new above it.
        if hit(said,#"\b(comments?|answers?|answered|repl(y|ies|ied)|respon(se|ses|ded)|see)\b.{0,40}\b(in-?line|in (red|blue|green|bold|capitals|caps))\b|\b(comments?|answers?|answered|repl(y|ies|ied)|responses?|responded)\b.{0,40}\bbelow\b|^\W*(hi|hello|dear)?.{0,25}(please )?see below\W*$"#) { return lines }  // Replies inside the history.
        if wrote {
            let below=lines[(i+(hit(l,"wrote:$") ? 1 : 2))...]
            if below.contains(where:{$0.hasPrefix(">")}) && below.contains(where:{!$0.isEmpty && !$0.hasPrefix(">")}) { return lines }
        }
        return above.last(where:{!$0.isEmpty}).map{hit($0,"^_{5,}$")} == true ? Array(above[..<above.lastIndex{!$0.isEmpty}!]) : above
    }
    return lines
}
private func withoutSignature(_ lines:[String]) -> [String] {
    guard let i=lines.indices.first(where:{ k in
        (lines[k] == "--" || hit(lines[k],signOff)) && lines[..<k].contains{!$0.isEmpty}
            // A sign-off is followed by a short name line, or by nothing.
            && (lines[k] == "--" || (lines[(k+1)...].first{!$0.isEmpty}.map{$0.count <= 60} ?? true))
    }) else { return lines.filter{!(($0.count > 60) && hit($0,legal))} }
    var out=Array(lines[..<i]), postscript=false
    for l in lines[(i+1)...] {
        if l.isEmpty { postscript=false; continue }
        if hit(l,#"^(p\.?\s?p?\.?s\.?|n\.?b\.?)(\b|[:. ])"#) { postscript=true }
        if postscript || (hit(l,keepAnyway) && !hit(l,legal)) { out.append(l) }
    }
    return out
}

func cleaningTest(_ check:(Bool,String) throws -> Void) throws {
    let body="Hi Sam,\n\nCould you send me the revised tables by Friday?\n\n"
    let sign="Many thanks,\nAlex\n\nProfessor Alex Example\nProfessor of Finance\nExample Business School\n+44 20 7946 0000\n\nThis email is confidential and intended only for the addressee.\n\n"
    let want="Hi Sam,\n\nCould you send me the revised tables by Friday?"
    try check(cleanEmail(body+sign+"On 21 December 2026, at 10:14, Sam wrote:\n> Old text\n> More") == want,"signature and quoted history removed")
    try check(cleanEmail(body+"________________________________\nFrom: Sam <s@example.org>\nSent: 21 December 2026 10:14\nTo: Alex\nSubject: Tables\n\nOld text") == want
              && cleanEmail(body+"On Monday 21 December 2026 at 10:14, Sam Longname\n<sam@example.org> wrote:\n\n> Old") == want,"Outlook and wrapped history removed")
    try check(cleanEmail(body+"Best wishes\nAlex\n\nPS The room has moved to 2.14.\n\nProfessor of Finance").hasSuffix("PS The room has moved to 2.14."),"postscript kept")
    try check(cleanEmail(body+"Thanks,\nAlex\n\nThe final deadline is 12 January.").contains("12 January"),"deadline after a sign-off kept")
    let inline="Hi,\n\nOn 21 December 2026, Sam wrote:\n> Shall we meet?\nYes, on Tuesday.\n> Where?\nMy office."
    let red="My answers are in red below.\n\nFrom: Sam\nSent: Monday\nTo: Alex\n\nShall we meet? Yes."
    try check(cleanEmail(inline) == inline && cleanEmail(red) == red,"inline replies kept")
    let forward="Please see this.\n\nFrom: Dean\nSent: Monday\nTo: Alex\n\nReply by 5 May."
    try check(cleanEmail(forward,subject:"FW: Dean") == forward && !cleanEmail(forward,subject:"Re: Dean").contains("5 May"),"forwarded message kept")
    let plain="Thanks for this. On Monday I wrote: the best option is B.\nBest\nwishes do not count as a plan, so please send me the full version of the costed proposal."
    try check(cleanEmail(plain) == plain && cleanEmail("Thanks,\nAlex") == "Thanks,\nAlex" && cleanEmail("") == "","ordinary text left alone")
    let secret="Please treat the attached report as confidential and send me your comments when you can.\nThank you\nPlease also copy in Jo."
    try check(cleanEmail(secret).contains("confidential") && cleanEmail(secret).contains("copy in Jo"),"real sentences about confidentiality kept")
    try check(cleanEmail("CAUTION: This email came from outside the organisation.\nPlease send the form.") == "Please send the form.","warning banner removed")
    try check(cleanEmail("[EXTERNAL] This message was sent from outside the university. Be careful with links and attachments. Your talk is at 16:00. Could you open the attachment?") == "Your talk is at 16:00. Could you open the attachment?"
              && cleanEmail("External examiners are needed. Can you help?") == "External examiners are needed. Can you help?","message on the same line as a banner kept")
}
