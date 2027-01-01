-- Reads your own sent emails from the accounts you chose, for "Build local profile". It runs only when you press that button, and it only reads: nothing is marked, moved or sent.
-- It goes through Sent in small steps, because asking Mail to search a large mailbox in one go can take minutes.
-- Arguments: the first position, how many positions to look at, how many days back, the seconds to wait for Mail, the seconds this step may take, how many emails to read at most, then one or more account identifiers.
-- Fields are separated by character 31 and emails by character 30. The first record holds: emails that could not be read, the next position (0 at the end), and how many emails Sent holds.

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

on run argv
    set firstPos to (item 1 of argv) as integer
    set span to (item 2 of argv) as integer
    set cutoff to (current date) - ((item 3 of argv) as integer) * days
    set waitSeconds to (item 4 of argv) as integer
    set stopAt to (current date) + ((item 5 of argv) as integer)
    set most to (item 6 of argv) as integer
    set wanted to items 7 thru -1 of argv
    set found to {}
    set skipped to 0
    set total to 0
    set pos to firstPos
    tell application "/System/Applications/Mail.app"
        with timeout of waitSeconds seconds
            set total to count of messages of sent mailbox
        end timeout
        if firstPos ≤ total then
            set lastPos to firstPos + span - 1
            if lastPos > total then set lastPos to total
            -- All dates of this step at once, which is quick.
            with timeout of waitSeconds seconds
                set stamps to (get date sent of (messages firstPos thru lastPos of sent mailbox))
            end timeout
            repeat with d in stamps
                if (current date) ≥ stopAt or (count of found) ≥ most then exit repeat
                try
                    if (contents of d) ≥ cutoff then
                        -- One stuck email is passed over, not waited for.
                        with timeout of 10 seconds
                            set m to message pos of sent mailbox
                            -- The account comes first. Nothing else is read from an account you did not choose.
                            set accountText to my plainText(id of account of mailbox of m)
                            if wanted contains accountText then
                                set people to {}
                                repeat with p in (get recipients of m)
                                    set end of people to my plainText(address of p)
                                end repeat
                                set body to my plainText(content of m)
                                set wasCut to "0"
                                if (count characters of body) > 6000 then
                                    set body to text 1 thru 6000 of body
                                    set wasCut to "1"
                                end if
                                set end of found to my joined({my stampText(contents of d), accountText, my joined(people, ","), my plainText(subject of m), body, wasCut}, character id 31)
                            end if
                        end timeout
                    end if
                on error
                    set skipped to skipped + 1
                end try
                set pos to pos + 1
            end repeat
        end if
    end tell
    if pos > total then set pos to 0
    return my joined({my joined({"counts", skipped as text, pos as text, total as text}, character id 31)} & found, character id 30)
end run
