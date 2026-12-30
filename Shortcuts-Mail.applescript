-- Returns {matched, skipTotal, statusChanges, rows}. No flag writes.

on textOrDefault(v, fallbackText)
    if v is missing value then return fallbackText
    return v as text
end textOrDefault

on collectMail(cutoffDate, includeBodies, testsOnly)
    set topRows to {}
    set skipTotal to 0
    set changedTotal to 0
    set rowsOut to {}
    with timeout of 30 seconds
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
                        if includeBodies then
                            try
                                set sampleText to my textOrDefault(content of msg, "")
                                if (count characters of sampleText) > 400 then set sampleText to text 1 thru 400 of sampleText
                            on error
                                set sampleText to ""
                            end try
                        end if
                        if read status of msg then
                            set changedTotal to changedTotal + 1
                        else
                            set end of rowsOut to {(item 1 of pairRef as date), whoText, topicText, sampleText}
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

on run {input, parameters}
    if input is {} then return "Mail unavailable. Pass the cut-off date into this action."
    if application "/System/Applications/Mail.app" is not running then return "Mail is closed."
    set allowPreviews to false
    set testsOnly to true
    try
        set cutoffDate to (item 1 of input) as date
        set {matchedCount, errorCount, changedCount, mailRows} to my collectMail(cutoffDate, allowPreviews, testsOnly)
        if changedCount > 0 then return "Read status changed. Stop previews and check Mail."
        set reportText to ((count mailRows) as text) & " shown of " & matchedCount & " recent unread. Retrieval errors = " & errorCount
        set reportText to reportText as text
        set k to 0
        repeat with r in mailRows
            set k to k + 1
            set reportText to reportText & linefeed & "M" & k & " | " & (item 1 of r as text) & " | " & item 2 of r & " | " & item 3 of r
            if allowPreviews then set reportText to reportText & " | " & item 4 of r
        end repeat
        return reportText
    on error number errNo
        return "Mail unavailable. Error " & errNo
    end try
end run
