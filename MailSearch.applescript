-- Finds emails to and from chosen people in the Inbox and Sent mailboxes, and in Archive if asked. It only reads: nothing is marked, moved or sent.
-- Arguments: days back, "both", "inbox" or "sent", then "archive", "files", both or "none", then the seconds to wait for each answer from Mail, then one or more email addresses or names.
-- Fields are separated by character 31 and emails by character 30. The first record holds the counts.

property maxFound : 60 -- Emails read in full, per mailbox.
property maxSent : 1500 -- Sent emails whose recipients are checked.
property found : {}
property skipped : 0
property changed : 0
property capped : 0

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

-- The number of attachments. The files are not opened or saved.
on fileCount(m, wantFiles)
    if not wantFiles then return "0"
    try
        tell application "/System/Applications/Mail.app" to return (count of mail attachments of m) as text
    end try
    return "0"
end fileCount

-- The account an email is in. Empty if Mail does not say.
on accountOf(m)
    try
        tell application "/System/Applications/Mail.app" to return (id of account of mailbox of m) as text
    end try
    return ""
end accountOf

-- The positions of the dates, newest first. Mail does not promise any order.
on newestFirst(stamps)
    script k
        property s : stamps
        property a : {}
        property b : {}
    end script
    set n to count of stamps
    repeat with i from 1 to n
        set end of k's a to i
        set end of k's b to i
    end repeat
    set w to 1
    repeat while w < n
        set lo to 1
        repeat while lo ≤ n
            set midEnd to lo + w - 1
            if midEnd > n then set midEnd to n
            set hi to lo + 2 * w - 1
            if hi > n then set hi to n
            set i to lo
            set j to midEnd + 1
            repeat with x from lo to hi
                if j > hi then
                    set takeLeft to true
                else if i > midEnd then
                    set takeLeft to false
                else
                    set takeLeft to (item (item i of k's a) of k's s) ≥ (item (item j of k's a) of k's s)
                end if
                if takeLeft then
                    set item x of k's b to item i of k's a
                    set i to i + 1
                else
                    set item x of k's b to item j of k's a
                    set j to j + 1
                end if
            end repeat
            set lo to lo + 2 * w
        end repeat
        set t to k's a
        set k's a to k's b
        set k's b to t
        set w to 2 * w
    end repeat
    return k's a
end newestFirst

-- Reads the newest emails received from anyone chosen, so one busy person cannot hide a newer email from another.
on readReceived(hits, wantFiles)
    set stamps to {}
    set known to {}
    tell application "/System/Applications/Mail.app"
        repeat with m in hits
            try
                set d to date received of m
                set end of stamps to d
                set end of known to contents of m
            on error
                set my skipped to (my skipped) + 1
            end try
        end repeat
        set kept to 0
        repeat with k in my newestFirst(stamps)
            if kept ≥ maxFound then
                set my capped to 1
                exit repeat
            end if
            try
                set m to item (contents of k) of known
                set wasRead to read status of m
                set r to {"in", my stampText(date received of m), my plainText(sender of m), my plainText(subject of m), my plainText(message id of m)}
                set body to my plainText(content of m)
                if (count characters of body) > 6000 then set body to text 1 thru 6000 of body
                set fileTotal to my fileCount(m, wantFiles)
                if (read status of m) is not wasRead then set my changed to (my changed) + 1
                set end of my found to my joined(r & {body, fileTotal, my plainText(my accountOf(m))}, character id 31)
                set kept to kept + 1
            on error
                set my skipped to (my skipped) + 1
            end try
        end repeat
    end tell
end readReceived

on run argv
    set cutoff to (current date) - ((item 1 of argv) as integer) * days
    set box to item 2 of argv
    set wantArchive to (item 3 of argv) contains "archive"
    set wantFiles to (item 3 of argv) contains "files"
    set waitSeconds to (item 4 of argv) as integer
    set wanted to items 5 thru -1 of argv
    set archives to 0
    set archiveErrors to 0
    set my found to {}
    set my skipped to 0
    set my changed to 0
    set my capped to 0
    with timeout of waitSeconds seconds
        tell application "/System/Applications/Mail.app"
            if box is not "sent" then
                set hits to {}
                repeat with w in wanted
                    set who to contents of w
                    set hits to hits & (get every message of inbox whose date received ≥ cutoff and sender contains who)
                end repeat
                my readReceived(hits, wantFiles)
            end if
            if wantArchive and box is not "sent" then
                repeat with acc in (get every account)
                    set boxes to {}
                    try
                        set boxes to (get every mailbox of (contents of acc))
                    on error
                        set archiveErrors to archiveErrors + 1
                    end try
                    repeat with boxRef in boxes
                        set b to contents of boxRef
                        set boxName to ""
                        try
                            set boxName to name of b
                        end try
                        if boxName is "Archive" or boxName is "Archives" or boxName ends with "All Mail" then
                            try
                                set hits to {}
                                repeat with w in wanted
                                    set who to contents of w
                                    set hits to hits & (get every message of b whose date received ≥ cutoff and sender contains who)
                                end repeat
                                my readReceived(hits, wantFiles)
                                set archives to archives + 1
                            on error
                                set archiveErrors to archiveErrors + 1
                            end try
                        end if
                    end repeat
                end repeat
            end if
            if box is not "inbox" then
                set kept to 0
                set checked to 0
                set hits to (get every message of sent mailbox whose date sent ≥ cutoff)
                -- All dates at once, because asking for each is slow. If a new email arrived in between, they are read one by one.
                set stamps to {}
                try
                    set stamps to (get date sent of (every message of sent mailbox whose date sent ≥ cutoff))
                end try
                if (count of stamps) is not (count of hits) then
                    set stamps to {}
                    repeat with m in hits
                        set d to cutoff
                        try
                            set d to date sent of m
                        end try
                        set end of stamps to d
                    end repeat
                end if
                repeat with k in my newestFirst(stamps)
                    if kept ≥ maxFound or checked ≥ maxSent then
                        set my capped to 1
                        exit repeat
                    end if
                    set checked to checked + 1
                    try
                        set m to item (contents of k) of hits
                        set people to {}
                        repeat with p in (get recipients of m)
                            set personName to ""
                            try
                                set personName to my plainText(name of p)
                            end try
                            set end of people to personName & " <" & my plainText(address of p) & ">"
                        end repeat
                        set everyone to my joined(people, ", ")
                        set match to false
                        repeat with w in wanted
                            if everyone contains (contents of w) then set match to true
                        end repeat
                        if match then
                            set body to my plainText(content of m)
                            if (count characters of body) > 6000 then set body to text 1 thru 6000 of body
                            set end of my found to my joined({"out", my stampText(date sent of m), everyone, my plainText(subject of m), my plainText(message id of m), body, my fileCount(m, wantFiles), my plainText(my accountOf(m))}, character id 31)
                            set kept to kept + 1
                        end if
                    on error
                        set my skipped to (my skipped) + 1
                    end try
                end repeat
            end if
        end tell
    end timeout
    return my joined({my joined({"counts", (my skipped) as text, (my changed) as text, (my capped) as text, archives as text, archiveErrors as text}, character id 31)} & my found, character id 30)
end run
