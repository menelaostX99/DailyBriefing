-- Returns {matched, skipTotal, statusChanges, rows}. No flag writes.
-- Run as a program, its arguments are: days back, then 1 or 0 for reading text, for test emails only and for counting attachments, then the seconds to wait for Mail.
-- It prints fields separated by character 31 and emails by character 30. The first record holds the counts.

property waitSeconds : 30
property countFiles : false

on textOrDefault(v, fallbackText)
    if v is missing value then return fallbackText
    return v as text
end textOrDefault

on collectMail(cutoffDate, includeBodies, testsOnly)
    set topRows to {}
    set skipTotal to 0
    set changedTotal to 0
    set rowsOut to {}
    with timeout of waitSeconds seconds
        tell application "/System/Applications/Mail.app"
            if testsOnly then
                set candidates to (get every message of inbox whose read status is false and date received ≥ cutoffDate and subject starts with "DB-TEST-")
            else
                set candidates to (get every message of inbox whose read status is false and date received ≥ cutoffDate)
            end if
            set n to count of candidates
            repeat with msgRef in candidates
                try
                    set msg to contents of msgRef
                    set stamp to date received of msg
                    set pos to 1
                    repeat while pos ≤ (count of topRows)
                        if stamp > (item 1 of item pos of topRows) then exit repeat
                        set pos to pos + 1
                    end repeat
                    if pos ≤ 15 then
                        set end of topRows to {stamp, msg}
                        set j to count of topRows
                        repeat while j > pos
                            set item j of topRows to item (j - 1) of topRows
                            set j to j - 1
                        end repeat
                        set item pos of topRows to {stamp, msg}
                        if (count of topRows) > 15 then set topRows to items 1 thru 15 of topRows
                    end if
                on error
                    set skipTotal to skipTotal + 1
                end try
            end repeat
            repeat with pairRef in topRows
                try
                    set msg to item 2 of pairRef
                    if read status of msg then
                        set changedTotal to changedTotal + 1
                    else
                        set whoText to my textOrDefault(sender of msg, "(unknown sender)")
                        set topicText to my textOrDefault(subject of msg, "(no subject)")
                        set sampleText to ""
                        set wasCut to "0"
                        if includeBodies then
                            try
                                set sampleText to my textOrDefault(content of msg, "")
                                if (count characters of sampleText) > 12000 then
                                    set sampleText to text 1 thru 12000 of sampleText
                                    set wasCut to "1"
                                end if
                            on error
                                set sampleText to ""
                            end try
                        end if
                        -- Only how many there are. The files are not opened or saved.
                        set attachCount to 0
                        if countFiles then
                            try
                                set attachCount to count of mail attachments of msg
                            end try
                        end if
                        set linkText to my textOrDefault(message id of msg, "")
                        -- Which account it is in. Left empty if Mail does not say.
                        set accountText to ""
                        try
                            set accountText to (id of account of mailbox of msg) as text
                        end try
                        if read status of msg then
                            set changedTotal to changedTotal + 1
                        else
                            set end of rowsOut to {(item 1 of pairRef as date), whoText, topicText, sampleText, linkText, attachCount, accountText, wasCut}
                        end if
                    end if
                on error
                    set skipTotal to skipTotal + 1
                end try
            end repeat
        end tell
    end timeout
    return {n, skipTotal, changedTotal, rowsOut}
end collectMail

-- The name and own addresses of every account, so you can choose between them in Settings and work accounts can be recognised.
on accountList()
    set out to {}
    try
        with timeout of waitSeconds seconds
            tell application "/System/Applications/Mail.app"
                repeat with acc in (get every account)
                    try
                        set ownText to ""
                        try
                            repeat with a in (get email addresses of acc)
                                set ownText to ownText & (contents of a) & " "
                            end repeat
                        end try
                        set trio to {(id of acc) as text, (name of acc) as text, ownText}
                        set out to out & trio
                    end try
                end repeat
            end tell
        end timeout
    end try
    return out
end accountList

on plainText(v)
    if v is missing value then return ""
    set t to v as text
    repeat with c in {character id 30, character id 31}
        set AppleScript's text item delimiters to (contents of c)
        set parts to text items of t
        set AppleScript's text item delimiters to " "
        set t to parts as text
    end repeat
    set AppleScript's text item delimiters to ""
    return t
end plainText

on plainList(theItems)
    set out to {}
    repeat with x in theItems
        set end of out to my plainText(contents of x)
    end repeat
    return out
end plainList

on two(n)
    return text -2 thru -1 of ("0" & (n as integer))
end two

on stampText(d)
    return ((year of d) as text) & "-" & two((month of d) as integer) & "-" & two(day of d) & " " & two(hours of d) & ":" & two(minutes of d)
end stampText

on joined(theItems, mark)
    set AppleScript's text item delimiters to mark
    set t to theItems as text
    set AppleScript's text item delimiters to ""
    return t
end joined

on run argv
    set cutoff to (current date) - ((item 1 of argv) as integer) * days
    set countFiles to (item 4 of argv) is "1"
    set waitSeconds to (item 5 of argv) as integer
    set {n, skipTotal, changedTotal, rowsOut} to my collectMail(cutoff, (item 2 of argv) is "1", (item 3 of argv) is "1")
    set found to {my joined({"counts", n as text, skipTotal as text, changedTotal as text} & my plainList(my accountList()), character id 31)}
    repeat with r in rowsOut
        set end of found to my joined({my stampText(item 1 of r), my plainText(item 2 of r), my plainText(item 3 of r), my plainText(item 4 of r), my plainText(item 5 of r), (item 6 of r) as text, my plainText(item 7 of r), (item 8 of r) as text}, character id 31)
    end repeat
    return my joined(found, character id 30)
end run
