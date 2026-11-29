; Renderr v2 - ChatGPT desktop auto-send feasibility test (AutoHotkey v2)
; Usage: AutoHotkey64.exe renderr-send.ahk [folder] [mode]
;   folder: holds renderr-1-*.png, renderr-2-*.png, ... and renderr-prompt.txt
;   mode:   attach = attach + paste prompt, do not send
;           full   = attach, prompt, send, wait for the image, save it (default)
; Log: <folder>\renderr-ahk.log   Result: <folder>\renderr-sonuc-<time>.png
#Requires AutoHotkey v2.0
#SingleInstance Force
SetTitleMatchMode 2

folder := A_Args.Length >= 1 ? A_Args[1] : A_ScriptDir "\test-run"
mode   := A_Args.Length >= 2 ? A_Args[2] : "full"
WIN    := "ahk_exe ChatGPT Classic.exe"
UIAPS  := A_ScriptDir "\uia.ps1"
LOGFILE := folder "\renderr-ahk.log"
t0     := A_TickCount

Log(msg) {
    global LOGFILE, t0
    FileAppend(FormatTime(, "HH:mm:ss") " +" Round((A_TickCount - t0) / 1000, 1) "s  " msg "`n", LOGFILE, "UTF-8")
}
Fail(msg) {
    Log("FAIL " msg)
    ExitApp 1
}
Uia(cmd) {
    ; run the PowerShell UIA helper hidden, return its stdout line
    global UIAPS
    tmp := A_Temp "\renderr-uia.txt"
    RunWait(A_ComSpec ' /c ""powershell" -NoProfile -ExecutionPolicy Bypass -File "' UIAPS '" ' cmd ' > "' tmp '""', , "Hide")
    out := Trim(FileRead(tmp), " `r`n")
    return out
}
StateNum(state, key) {
    return RegExMatch(state, key "=(\d+)", &m) ? Integer(m[1]) : -1
}
SetClipboardFiles(files) {
    ; CF_HDROP: DROPFILES header (20 bytes) + double-null-terminated UTF-16 path list
    size := 20 + 2
    for f in files
        size += (StrLen(f) + 1) * 2
    hMem := DllCall("GlobalAlloc", "UInt", 0x42, "UPtr", size, "Ptr")
    p := DllCall("GlobalLock", "Ptr", hMem, "Ptr")
    NumPut("UInt", 20, p, 0)        ; pFiles offset
    NumPut("Int", 1, p, 16)         ; fWide
    off := 20
    for f in files {
        StrPut(f, p + off, "UTF-16")
        off += (StrLen(f) + 1) * 2
    }
    DllCall("GlobalUnlock", "Ptr", hMem)
    loop 10 {
        if DllCall("OpenClipboard", "Ptr", A_ScriptHwnd)
            break
        Sleep 100
    }
    DllCall("EmptyClipboard")
    DllCall("SetClipboardData", "UInt", 15, "Ptr", hMem)
    DllCall("CloseClipboard")
}
Activate() {
    global WIN
    if !WinExist(WIN) {
        Run "shell:AppsFolder\OpenAI.ChatGPT-Desktop_2p2nqsd0c76g0!ChatGPT"
        if !WinWait(WIN, , 20)
            Fail("ChatGPT window did not open")
        Sleep 3000
    }
    if WinGetMinMax(WIN) = -1
        WinRestore WIN
    WinActivate WIN
    if !WinWaitActive(WIN, , 5)
        Fail("could not activate ChatGPT")
}

; ---------------------------------------------------------------- run
files := []
loop files folder "\renderr-?-*.png"
    files.Push(A_LoopFileFullPath)
if !files.Length
    Fail("no renderr-N-*.png files in " folder)
; Loop Files order is not guaranteed: sort by name so 1-model, 2-kolaj, 3-moodboard stay in order
list := ""
for f in files
    list .= f "`n"
list := Sort(RTrim(list, "`n"))
files := StrSplit(list, "`n")
promptFile := folder "\renderr-prompt.txt"
prompt := FileExist(promptFile) ? FileRead(promptFile, "UTF-8") : "Photorealistic interior render of the attached model view."

Log("=== start mode=" mode " files=" files.Length)
saved := ClipboardAll()

Activate()
Log("activated")
if Uia("newchat") != "OK"
    Fail("New chat button not found")
Sleep 1500
Uia("clearattach")   ; a draft from an earlier run may still hold images
WinActivate WIN
if Uia("focus") != "OK"
    Fail("composer not found")
Send "^a{Delete}"    ; the composer keeps unsent draft text across "New chat"
Log("new chat + composer focused")

; 1) attach all images with one paste of a file list
SetClipboardFiles(files)
Send "^v"
attached := -1
loop 20 {   ; up to ~20 s for uploads
    Sleep 1000
    st := Uia("state")
    attached := StateNum(st, "attach")
    if attached >= files.Length
        break
}
Log("attach: " attached "/" files.Length "  (" st ")")
if attached < files.Length
    Fail("attach incomplete")

; 2) prompt via clipboard text
A_Clipboard := prompt
ClipWait 2
WinActivate WIN
Uia("focus")
Send "^v"
Sleep 500
Log("prompt pasted (" StrLen(prompt) " chars)")

if mode = "attach" {
    A_Clipboard := saved
    Log("=== done (attach only, not sent)")
    ExitApp 0
}

; 3) send
before := StateNum(Uia("state"), "images")
WinActivate WIN
Send "{Enter}"
started := false
loop 15 {
    Sleep 1000
    st := Uia("state")
    if StateNum(st, "stop") = 1 {
        started := true
        break
    }
}
Log("send: " (started ? "generating" : "NO stop button seen") "  (" st ")")
if !started
    Fail("send not confirmed")

; 4) wait until the stop button is gone and a new big image exists
tSend := A_TickCount
done := false
idle := 0
loop 120 {  ; up to 10 min
    Sleep 5000
    st := Uia("state")
    if StateNum(st, "stop") = 0 && StateNum(st, "images") > before {
        done := true
        break
    }
    ; reply finished without an image (text answer, refusal, usage limit): stop early
    idle := StateNum(st, "stop") = 0 ? idle + 1 : 0
    if idle >= 3
        break
}
Log("generate: " (done ? "finished" : "TIMEOUT") " after " Round((A_TickCount - tSend) / 1000) "s  (" st ")")
if !done
    Fail("image not detected")

; 5) save: right-click the last image -> "Copy image", then write clipboard bitmap to PNG
RegExMatch(st, "lastimg=(\d+),(\d+),(\d+),(\d+)", &r)
WinActivate WIN
A_Clipboard := ""
cx := r[1] + r[3] // 2, cy := r[2] + r[4] // 2
CoordMode "Mouse", "Screen"
MouseMove cx, cy
Sleep 400
Click "Right"
Sleep 800
copied := Uia("copyimage")
Log("context menu: " copied)
out := folder "\renderr-sonuc-" FormatTime(, "HHmmss") ".png"
RunWait('powershell -NoProfile -Command "Add-Type -AssemblyName System.Windows.Forms; Start-Sleep -Milliseconds 1500; $i=[Windows.Forms.Clipboard]::GetImage(); if($i){$i.Save(\"' out '\")}"', , "Hide")
A_Clipboard := saved
if FileExist(out)
    Log("saved " out " (" FileGetSize(out) " bytes)  total " Round((A_TickCount - t0) / 1000) "s")
else
    Fail("save failed")
Log("=== done")
ExitApp 0
