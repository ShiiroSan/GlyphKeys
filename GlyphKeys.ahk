#Requires AutoHotkey v2.0
#SingleInstance Force
Persistent

; Shift + Verr. Maj, puis la séquence (mh → ❤️, -> → →).
; ? juste après le déclencheur affiche la liste.
; Verr. Maj seul bascule le verrou. Shift + Verr. Maj ne le bascule pas.
; Séquences : sequences.json, à côté du script ou de l'exe.
; Une fois compilé, le json embarqué est extrait au premier lancement s'il manque.
; Le json est relu automatiquement dès qu'il change (rechargement à chaud).
; Menu tray « Éditer les séquences… » : ajout, modification, suppression.
; L'indicateur affiche les candidats possibles pendant la saisie.
; Compteurs d'usage dans usage.json : le sélecteur trie par fréquence.

global gMap := Map()
global gHint := Map()
global gMaxLen := 1
global gActive := false
global gIH := 0
global gCommit := ""
global gCommitSeq := ""  ; séquence validée en cours (pour les stats d'usage)
global gHelp := false
global gGui := 0
global gPicker := 0
global gEntries := []  ; source de vérité ordonnée : [{seq, out, hint}, ...]
global gLastMod := ""  ; date du json au dernier chargement (rechargement à chaud)
global gEditor := 0
global gUsage := Map()  ; seq -> nombre d'insertions (usage.json)

TIMEOUT_MS := 1500

LoadSequences()
LoadUsage()
BuildIndicator()
; Les entrées standard ne sont pas des ancres valides pour Insert.
; On vide, on pose la nôtre, AddStandard les remet en dessous.
A_TrayMenu.Delete()
A_TrayMenu.Add("Lancer au démarrage", ToggleStartup)
A_TrayMenu.Add("Éditer les séquences…", ShowEditor)
A_TrayMenu.Add()
A_TrayMenu.AddStandard()
EnsureStartup()
; Rechargement à chaud : sequences.json est surveillé chaque seconde.
SetTimer CheckSeqFile, 1000
; Les compteurs sont écrits peu après la dernière insertion, et à la fermeture.
OnExit (*) => SaveUsage()

; $* : le hook avale la touche. Windows ne bascule plus tout seul.
$*CapsLock:: {
    if GetKeyState("Shift", "P") {
        KeyWait "CapsLock"
        StartCompose()
        return
    }
    SetCapsLockState !GetKeyState("CapsLock", "T")
    KeyWait "CapsLock"
}

; Actifs seulement pendant que le sélecteur est au premier plan.
#HotIf PickerActive()
$Up:: MovePicker(-1)
$Down:: MovePicker(1)
$Enter:: ConfirmPicker()
$NumpadEnter:: ConfirmPicker()
#HotIf

StartCompose() {
    global gActive, gIH, gCommit, gHelp
    if gActive
        return
    gActive := true
    gCommit := ""
    gHelp := false
    ShowIndicator("")
    ; I : ignore ce que le script envoie. Rien ne part vers l'application.
    gIH := InputHook("I")
    gIH.OnChar := OnChar
    gIH.OnEnd := OnEnd
    gIH.KeyOpt("{Esc}", "E")
    gIH.Start()
    SetTimer(OnTimeout, -TIMEOUT_MS)
}

OnChar(ih, char) {
    global gMap, gMaxLen, gCommit, gCommitSeq, gHelp
    buf := StrLower(ih.Input)
    SetTimer(OnTimeout, -TIMEOUT_MS)
    ShowIndicator(buf)
    if (buf = "?") {
        gHelp := true
        ih.Stop()
        return
    }
    if gMap.Has(buf) && !HasLonger(buf) {
        gCommit := gMap[buf]
        gCommitSeq := buf
        ih.Stop()
        return
    }
    if !HasPrefix(buf) || StrLen(buf) >= gMaxLen
        ih.Stop()
}

HasPrefix(buf) {
    global gMap
    for seq in gMap
        if SubStr(seq, 1, StrLen(buf)) = buf
            return true
    return false
}

HasLonger(buf) {
    global gMap
    n := StrLen(buf)
    for seq in gMap
        if StrLen(seq) > n && SubStr(seq, 1, n) = buf
            return true
    return false
}

OnTimeout() {
    global gActive, gIH, gMap, gCommit, gCommitSeq
    if !gActive || !gIH
        return
    buf := StrLower(gIH.Input)
    if gMap.Has(buf) {
        gCommit := gMap[buf]
        gCommitSeq := buf
    }
    gIH.Stop()
}

OnEnd(ih) {
    global gActive, gCommit, gCommitSeq, gHelp
    gActive := false
    SetTimer(OnTimeout, 0)
    HideIndicator()
    if gHelp {
        gHelp := false
        gCommit := ""
        gCommitSeq := ""
        ShowHelp()
        return
    }
    if (gCommit != "") {
        text := gCommit
        seq := gCommitSeq
        gCommit := ""
        gCommitSeq := ""
        UsageBump(seq)
        SetTimer(SendLater.Bind(text), -1)
        return
    }
    if (ih.EndReason = "EndKey")
        return
    if (ih.Input != "")
        SetTimer(SendLater.Bind(ih.Input), -1)
}

SendLater(text) {
    SendText text
}

SeqPath() {
    return A_ScriptDir "\sequences.json"
}

LoadSequences() {
    global gLastMod
    path := SeqPath()
    ; Littéral obligatoire : le compilateur n'embarque le fichier que si le nom est écrit en dur.
    if A_IsCompiled && !FileExist(path)
        FileInstall "sequences.json", path, 0
    if !FileExist(path) {
        MsgBox "sequences.json introuvable :`n" path, "GlyphKeys", "Icon!"
        ExitApp
    }
    if !ParseSequences(path) {
        MsgBox "sequences.json illisible :`n" path, "GlyphKeys", "Icon!"
        ExitApp
    }
    try gLastMod := FileGetTime(path, "M")
}

; Relecture du json. Ne touche aux globales que si tout est valide,
; pour ne jamais perdre les séquences en cours à cause d'une écriture partielle.
ParseSequences(path) {
    global gEntries
    text := ""
    try text := FileRead(path, "UTF-8")
    catch
        return false
    if (SubStr(text, 1, 1) = Chr(0xFEFF))
        text := SubStr(text, 2)
    entries := []
    pos := 1
    needle :=
        '"seq"\s*:\s*"((?:\\.|[^"\\])*)"\s*,\s*"out"\s*:\s*"((?:\\.|[^"\\])*)"(?:\s*,\s*"hint"\s*:\s*"((?:\\.|[^"\\])*)")?'
    while pos := RegExMatch(text, needle, &m, pos) {
        seq := StrLower(JsonUnescape(m[1]))
        out := JsonUnescape(m[2])
        hint := (m[3] != "") ? JsonUnescape(m[3]) : ""
        if (seq != "")
            entries.Push({seq: seq, out: out, hint: hint})
        pos += StrLen(m[0])
    }
    if (entries.Length = 0)
        return false
    gEntries := entries
    RebuildMaps()
    return true
}

RebuildMaps() {
    global gEntries, gMap, gHint, gMaxLen
    gMap := Map()
    gHint := Map()
    gMaxLen := 1
    for e in gEntries {
        gMap[e.seq] := e.out
        if (e.hint != "")
            gHint[e.seq] := e.hint
        if (StrLen(e.seq) > gMaxLen)
            gMaxLen := StrLen(e.seq)
    }
}

CheckSeqFile() {
    global gLastMod
    path := SeqPath()
    if !FileExist(path)
        return
    t := ""
    try t := FileGetTime(path, "M")
    if (t = "" || t = gLastMod)
        return
    gLastMod := t
    if ParseSequences(path) {
        RefreshEditorList()
        FlashMsg("séquences rechargées")
    } else
        FlashMsg("sequences.json illisible, version précédente conservée")
}

FlashMsg(msg) {
    ToolTip msg, A_ScreenWidth - 360, A_ScreenHeight - 50
    SetTimer HideTip, -1600
}

HideTip() {
    ToolTip
}

JsonUnescape(s) {
    out := ""
    i := 1
    while i <= StrLen(s) {
        ch := SubStr(s, i, 1)
        if (ch = "\" && i < StrLen(s)) {
            n := SubStr(s, i + 1, 1)
            if (n = "n")
                out .= "`n"
            else if (n = "t")
                out .= "`t"
            else if (n = "r")
                out .= "`r"
            else
                out .= n
            i += 2
        } else {
            out .= ch
            i++
        }
    }
    return out
}

JsonEscape(s) {
    s := StrReplace(s, '\', '\\')
    s := StrReplace(s, '"', '\"')
    s := StrReplace(s, "`r", "\r")
    s := StrReplace(s, "`n", "\n")
    s := StrReplace(s, "`t", "\t")
    return s
}

; Réécrit sequences.json à partir de gEntries. Met les maps à jour même si
; l'écriture échoue, pour que l'éditeur reflète ce qui est en mémoire.
SaveSequences() {
    global gEntries, gLastMod
    RebuildMaps()
    body := ""
    for e in gEntries
        body .= '  { "seq": "' JsonEscape(e.seq) '", "out": "' JsonEscape(e.out)
        . '", "hint": "' JsonEscape(e.hint) '" },' . "`n"
    body := RTrim(body, "`n")
    if (SubStr(body, -1) = ",")
        body := SubStr(body, 1, StrLen(body) - 1)
    text := "[" . "`n" . body . "`n]" . "`n"
    path := SeqPath()
    ; Copie de secours de la version précédente avant réécriture.
    if FileExist(path)
        try FileCopy path, path ".bak", 1
    try {
        f := FileOpen(path, "w", "UTF-8-RAW")
        f.Write(text)
        f.Close()
    } catch as err {
        MsgBox "Écriture de sequences.json impossible :`n" err.Message, "GlyphKeys", "Icon!"
        return false
    }
    try gLastMod := FileGetTime(path, "M")
    return true
}

; --- Statistiques d'utilisation ---------------------------------------------

LoadUsage() {
    global gUsage
    gUsage := Map()
    path := A_ScriptDir "\usage.json"
    if !FileExist(path)
        return
    text := ""
    try text := FileRead(path, "UTF-8")
    catch
        return
    if (SubStr(text, 1, 1) = Chr(0xFEFF))
        text := SubStr(text, 2)
    pos := 1
    needle := '"((?:\\.|[^"\\])*)"\s*:\s*(\d+)'
    while pos := RegExMatch(text, needle, &m, pos) {
        gUsage[StrLower(JsonUnescape(m[1]))] := m[2] + 0
        pos += StrLen(m[0])
    }
}

SaveUsage() {
    global gUsage
    if (gUsage.Count = 0)
        return
    body := ""
    for seq, cnt in gUsage
        body .= '  "' JsonEscape(seq) '": ' cnt ",`n"
    body := RTrim(body, "`n")
    if (SubStr(body, -1) = ",")
        body := SubStr(body, 1, StrLen(body) - 1)
    text := "{" . "`n" . body . "`n}" . "`n"
    try {
        f := FileOpen(A_ScriptDir "\usage.json", "w", "UTF-8-RAW")
        f.Write(text)
        f.Close()
    } catch {
        ; silencieux : les stats ne doivent jamais gêner la saisie
    }
}

UsageGet(seq) {
    global gUsage
    return gUsage.Has(seq) ? gUsage[seq] : 0
}

UsageBump(seq) {
    global gUsage
    if (seq = "")
        return
    gUsage[seq] := UsageGet(seq) + 1
    ; Écriture différée : le timer est réamorcé à chaque insertion.
    SetTimer SaveUsage, -3000
}

; --- Suggestions pendant la saisie -------------------------------------------

; Candidats du préfixe en cours, triés par fréquence puis ordre du fichier.
SuggestionsFor(buf) {
    global gEntries
    n := StrLen(buf)
    if (n = 0)
        return ""
    cands := []
    for e in gEntries
        if (SubStr(e.seq, 1, n) = buf)
            cands.Push({seq: e.seq, out: e.out, cnt: UsageGet(e.seq)})
    SortByCount(cands)
    out := ""
    more := 0
    for i, c in cands {
        if (i > 5) {
            more++
            continue
        }
        out .= (out = "" ? "" : "   ") c.seq " " c.out
    }
    return (more > 0) ? out "   +" more : out
}

; Tri par .cnt décroissant, stable (insertion sort, listes courtes).
SortByCount(items) {
    i := 2
    while i <= items.Length {
        it := items[i]
        j := i - 1
        while (j >= 1 && items[j].cnt < it.cnt) {
            items[j + 1] := items[j]
            j--
        }
        items[j + 1] := it
        i++
    }
}

StartupLink() {
    return A_Startup "\GlyphKeys.lnk"
}

CreateStartupLink() {
    link := StartupLink()
    ; Compilé : le raccourci ouvre l'exe. Sinon il ouvre AutoHotkey sur le .ahk.
    if A_IsCompiled || (A_AhkPath = "")
        FileCreateShortcut A_ScriptFullPath, link, A_ScriptDir, , "GlyphKeys"
    else
        FileCreateShortcut A_AhkPath, link, A_ScriptDir, '"' A_ScriptFullPath '"', "GlyphKeys"
}

EnsureStartup() {
    link := StartupLink()
    if FileExist(link) {
        try CreateStartupLink()
        catch as err
            MsgBox "Raccourci de démarrage impossible :`n" err.Message, "GlyphKeys", "Icon!"
    } else {
        try CreateStartupLink()
        catch as err
            MsgBox "Raccourci de démarrage impossible :`n" err.Message, "GlyphKeys", "Icon!"
    }
    if FileExist(link)
        A_TrayMenu.Check("Lancer au démarrage")
}

ToggleStartup(*) {
    link := StartupLink()
    if FileExist(link) {
        try FileDelete link
        A_TrayMenu.Uncheck("Lancer au démarrage")
        return
    }
    try CreateStartupLink()
    catch as err {
        MsgBox "Raccourci de démarrage impossible :`n" err.Message, "GlyphKeys", "Icon!"
        return
    }
    A_TrayMenu.Check("Lancer au démarrage")
}

BuildIndicator() {
    global gGui
    ; Fond clair : les emojis des suggestions sont dessinés en noir par GDI.
    gGui := Gui("+AlwaysOnTop -Caption +ToolWindow")
    gGui.BackColor := "EFEFEF"
    gGui.SetFont("s11 c1c1c1c", "Segoe UI")
    gGui.Add("Text", "vLabel x12 y8 w616 h22 Left", "")
}

ShowIndicator(buf) {
    global gGui
    shown := (buf = "") ? "…" : buf
    txt := "compose  " shown
    sugg := SuggestionsFor(buf)
    if (sugg != "")
        txt .= "    →    " sugg
    gGui["Label"].Text := txt
    gGui.Show("NoActivate x" (A_ScreenWidth - 660) " y" (A_ScreenHeight - 90) " w640 h38")
}

HideIndicator() {
    global gGui
    try gGui.Hide()
}

ShowHelp() {
    global gMap, gHint, gPicker
    if IsObject(gPicker)
        try gPicker.Destroy()

    gPicker := Gui("+AlwaysOnTop -Caption +Border", "GlyphKeys")
    gPicker.BackColor := "1c1c1c"
    gPicker.MarginX := 16
    gPicker.MarginY := 14
    gPicker.SetFont("s11 cWhite", "Segoe UI")
    gPicker.Add("Text", "w480", "Compose")
    gPicker.SetFont("s9 c888888", "Segoe UI")
    gPicker.Add("Text", "w480 y+2", "Tape pour filtrer. Entrée insère. Échap ferme.")
    ; Le champ garde son fond blanc : texte sombre, sinon invisible.
    gPicker.SetFont("s12 c1c1c1c", "Segoe UI")
    gPicker.Add("Edit", "vQuery w480 h30 y+10 -VScroll")
    gPicker.SetFont("s11 cWhite", "Consolas")
    lv := gPicker.Add("ListView", "vList w480 r14 -Hdr +LV0x10000 BackgroundEFEFEF c1c1c1c y+8", ["item"])
    lv.OnEvent("DoubleClick", PickItem)

    gPicker.OnEvent("Escape", (*) => ClosePicker())
    gPicker.OnEvent("Close", (*) => ClosePicker())
    gPicker["Query"].OnEvent("Change", (*) => FillPicker())

    FillPicker()
    gPicker.Show("AutoSize")
    gPicker["Query"].Focus()
}

FillPicker() {
    global gEntries, gPicker
    q := StrLower(gPicker["Query"].Text)
    rows := []
    for e in gEntries {
        label := (e.seq = "  ") ? "espace espace" : e.seq
        if (q != "" && !InStr(StrLower(label " " e.out " " e.hint), q))
            continue
        rows.Push({label: label, out: e.out, hint: e.hint, cnt: UsageGet(e.seq)})
    }
    SortByCount(rows)
    lv := gPicker["List"]
    lv.Opt("-Redraw")
    lv.Delete()
    for r in rows
        lv.Add(, r.label "    " r.out "    " r.hint)
    lv.ModifyCol(1, "AutoHdr")
    if (lv.GetCount() > 0)
        lv.Modify(1, "Select Focus")
    lv.Opt("+Redraw")
}

PickerActive() {
    global gPicker
    if !IsObject(gPicker)
        return false
    hwnd := 0
    try hwnd := gPicker.Hwnd
    catch
        return false
    return hwnd && WinActive() = hwnd
}

ClosePicker() {
    global gPicker
    if IsObject(gPicker)
        try gPicker.Destroy()
    gPicker := 0
}

MovePicker(delta) {
    global gPicker
    if !IsObject(gPicker)
        return
    lv := gPicker["List"]
    n := lv.GetCount()
    if (n = 0)
        return
    row := lv.GetNext(0, "F")
    if (row < 1)
        row := 1
    next := row + delta
    if (next < 1)
        next := 1
    else if (next > n)
        next := n
    lv.Modify(next, "Select Focus Vis")
}

ConfirmPicker(*) {
    global gPicker
    if !IsObject(gPicker)
        return
    lv := gPicker["List"]
    row := lv.GetNext(0, "F")
    if (row > 0)
        PickItem(lv, row)
}

PickItem(lv, row) {
    global gMap
    if (row < 1)
        return
    text := lv.GetText(row)
    seq := StrLower(Trim(StrSplit(text, "    ")[1]))
    if (seq = "espace espace")
        seq := "  "
    if !gMap.Has(seq)
        return
    out := gMap[seq]
    ClosePicker()
    UsageBump(seq)
    SetTimer(SendLater.Bind(out), -1)
}

; --- Éditeur de séquences ---------------------------------------------------

ShowEditor(*) {
    global gEditor
    if IsObject(gEditor) {
        gEditor.Show()
        return
    }
    gEditor := Gui("Resize", "GlyphKeys — séquences")
    gEditor.BackColor := "1c1c1c"
    gEditor.MarginX := 14
    gEditor.MarginY := 12
    gEditor.SetFont("s10 cWhite", "Segoe UI")
    gEditor.Add("Text", "w560 c888888", "Double-clic pour éditer. Chaque changement est enregistré dans sequences.json.")
    ; Fond clair pour la liste : les emojis GDI sont dessinés en noir, illisibles sur fond sombre.
    gEditor.Add("ListView", "vList w560 r16 BackgroundEFEFEF c1c1c1c y+8", ["seq", "sortie", "hint", "usage"])
    gEditor["List"].OnEvent("DoubleClick", (*) => EditSelected())
    gEditor.Add("Button", "w110 y+10", "Ajouter").OnEvent("Click", (*) => ShowEntryDialog(0))
    gEditor.Add("Button", "x+8 w110", "Modifier").OnEvent("Click", (*) => EditSelected())
    gEditor.Add("Button", "x+8 w110", "Supprimer").OnEvent("Click", (*) => DeleteSelected())
    gEditor.OnEvent("Close", CloseEditor)
    gEditor.OnEvent("Escape", CloseEditor)
    RefreshEditorList()
    gEditor.Show()
}

RefreshEditorList() {
    global gEditor, gEntries
    if !IsObject(gEditor)
        return
    lv := gEditor["List"]
    lv.Opt("-Redraw")
    lv.Delete()
    for e in gEntries
        lv.Add("", e.seq, e.out, e.hint, UsageGet(e.seq))
    lv.ModifyCol(1, 90)
    lv.ModifyCol(2, 250)
    lv.ModifyCol(3, "AutoHdr")
    lv.ModifyCol(4, 60)
    lv.Opt("+Redraw")
}

EditSelected() {
    global gEditor
    if !IsObject(gEditor)
        return
    row := gEditor["List"].GetNext(0, "F")
    if (row > 0)
        ShowEntryDialog(row)
}

DeleteSelected() {
    global gEditor, gEntries
    if !IsObject(gEditor)
        return
    lv := gEditor["List"]
    row := lv.GetNext(0, "F")
    if (row < 1)
        return
    e := gEntries[row]
    if (MsgBox("Supprimer « " e.seq " » ?", "GlyphKeys", "YesNo Icon?") = "No")
        return
    gEntries.RemoveAt(row)
    if SaveSequences()
        RefreshEditorList()
}

ShowEntryDialog(idx) {
    global gEditor, gEntries
    e := (idx > 0) ? gEntries[idx] : {seq: "", out: "", hint: ""}
    dlg := Gui("+Owner" gEditor.Hwnd, (idx > 0) ? "Modifier la séquence" : "Nouvelle séquence")
    dlg.BackColor := "1c1c1c"
    dlg.SetFont("s10 cWhite", "Segoe UI")
    dlg.Add("Text", "x20 y20 w90", "seq")
    dlg.Add("Text", "x20 y50 w90", "sortie")
    dlg.Add("Text", "x20 y80 w90", "hint")
    ; Les Edit gardent leur fond blanc : texte sombre sinon invisible.
    dlg.SetFont("s10 c1c1c1c", "Segoe UI")
    dlg.Add("Edit", "vSeq x110 y17 w240", e.seq)
    dlg.Add("Edit", "vOut x110 y47 w240", e.out)
    dlg.Add("Edit", "vHint x110 y77 w240", e.hint)
    dlg.Add("Button", "Default x110 y112 w110", "OK").OnEvent("Click", (*) => CommitEntry(dlg, idx))
    dlg.Add("Button", "x230 y112 w110", "Annuler").OnEvent("Click", (*) => dlg.Destroy())
    dlg.Show()
}

CommitEntry(dlg, idx) {
    global gEntries
    raw := dlg["Seq"].Text
    ; Ne pas trimmer si la séquence n'est que des espaces : «  » (double espace) est valide.
    seq := (Trim(raw, " `t") = "") ? raw : Trim(raw)
    seq := StrLower(seq)
    out := dlg["Out"].Text
    hint := Trim(dlg["Hint"].Text)
    if (Trim(seq, " `t") = "") {
        MsgBox "La séquence ne peut pas être vide.", "GlyphKeys", "Icon!"
        return
    }
    if (out = "") {
        MsgBox "La sortie ne peut pas être vide.", "GlyphKeys", "Icon!"
        return
    }
    for j, x in gEntries {
        if (j != idx && x.seq = seq) {
            MsgBox "« " seq " » existe déjà.", "GlyphKeys", "Icon!"
            return
        }
    }
    if (idx > 0)
        gEntries[idx] := {seq: seq, out: out, hint: hint}
    else
        gEntries.Push({seq: seq, out: out, hint: hint})
    if SaveSequences() {
        RefreshEditorList()
        dlg.Destroy()
    }
}

CloseEditor(*) {
    global gEditor
    if IsObject(gEditor)
        try gEditor.Destroy()
    gEditor := 0
}
