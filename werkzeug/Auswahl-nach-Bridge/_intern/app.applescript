-- Auswahl nach Bridge (Mac-App)
-- * Knopf „In Bridge öffnen“ auf der Galerie-Seite (Link fotogalerie-bridge://open?g=CODE)
--   oder Doppelklick: holt Sterne, Auswahl und Kommentare des Kunden in deine Original-Fotos.
-- * „Kommentare mitlaufen“: Die Kommentar-Übersicht im Browser zeigt immer das Foto,
--   das gerade in Camera Raw offen ist. Dazu liest die App den Dateinamen oben im
--   Camera-Raw-Fenster per Texterkennung (macOS Vision) – nur diesen schmalen Streifen.
-- Wird als „bleibt offen“-Programm gebaut (osacompile -s).
use AppleScript version "2.4"
use framework "Foundation"
use framework "Vision"
use scripting additions

property bundleID : "at.jakobberger.auswahl-nach-bridge"
property liveDir : ""
property liveFile : ""
property shotFile : ""
property lastText : "-"
property winBounds : ""
property boundsAt : 0

on run
	activate
	set r to display dialog "Was möchtest du machen?" buttons {"Abbrechen", "Nur Kommentare mitlaufen", "Kundenauswahl holen"} default button 3 with title "Auswahl nach Bridge"
	if button returned of r is "Kundenauswahl holen" then
		try
			set theLink to text returned of (display dialog "Kundenlink der Galerie einfügen:" default answer "" with title "Auswahl nach Bridge")
		on error
			quitIfIdle()
			return
		end try
		runTool(theLink)
	else if button returned of r is "Nur Kommentare mitlaufen" then
		set d to chooseDir("In welchem Ordner liegen die Fotos (und die Kundenauswahl-Übersicht)?")
		if d is "" then
			quitIfIdle()
			return
		end if
		startLive(d, true)
	end if
end run

on open location theURL
	runTool(theURL)
end open location

on idle
	if liveDir is "" then return 5
	set t to ""
	try
		set t to readCameraRawTitle()
	end try
	if t is not lastText then
		set lastText to t
	end if
	writeLive(lastText)
	return 1
end idle

on quit
	set liveDir to ""
	set liveFile to ""
	continue quit
end quit

on quitIfIdle()
	if liveDir is "" then tell me to quit
end quitIfIdle

on chooseDir(thePrompt)
	set defLoc to missing value
	try
		set lastDir to do shell script "defaults read " & bundleID & " lastDir"
		set defLoc to (POSIX file lastDir) as alias
	end try
	activate
	try
		if defLoc is missing value then
			set theFolder to choose folder with prompt thePrompt
		else
			set theFolder to choose folder with prompt thePrompt default location defLoc
		end if
	on error
		return ""
	end try
	set dirPath to POSIX path of theFolder
	try
		do shell script "defaults write " & bundleID & " lastDir " & quoted form of dirPath
	end try
	return dirPath
end chooseDir

on runTool(theLink)
	set dirPath to chooseDir("Wo liegen die Original-Fotos (RAW oder JPG) zu dieser Galerie?")
	if dirPath is "" then
		quitIfIdle()
		return
	end if

	set toolDir to (POSIX path of (path to me)) & "Contents/Resources/werkzeug/"
	set pf to do shell script "mktemp -t fotogalerie-bridge"
	set pid to do shell script "cd " & quoted form of toolDir & " && PROGRESS_FILE=" & quoted form of pf & " GALLERY_LINK=" & quoted form of theLink & " PHOTO_DIR=" & quoted form of dirPath & " /usr/bin/perl ./auswahl-nach-bridge.pl > " & quoted form of (pf & ".log") & " 2>&1 & echo $!"

	set progress total steps to -1
	set progress completed steps to 0
	set progress description to "Bewertungen werden in deine Fotos geschrieben …"
	set progress additional description to "Galerie wird geladen …"
	repeat
		delay 0.3
		set stLine to ""
		try
			set stLine to do shell script "tail -n 1 " & quoted form of pf
		end try
		if stLine starts with ("p" & tab) then
			set AppleScript's text item delimiters to tab
			set parts to text items of stLine
			set AppleScript's text item delimiters to ""
			try
				set progress total steps to (item 3 of parts) as integer
				set progress completed steps to ((item 2 of parts) as integer) - 1
				set progress additional description to item 4 of parts
			end try
		end if
		try
			do shell script "kill -0 " & pid
		on error
			exit repeat
		end try
	end repeat
	set progress completed steps to progress total steps

	set msg to ""
	try
		set msg to do shell script "cat " & quoted form of (pf & ".msg")
	end try
	set ok to (msg starts with "Fertig")
	if msg is "" then
		set logText to ""
		try
			set logText to do shell script "tail -n 5 " & quoted form of (pf & ".log")
		end try
		set msg to "Da ist etwas schiefgelaufen." & return & return & logText
	end if
	try
		do shell script "rm -f " & quoted form of pf & " " & quoted form of (pf & ".msg") & " " & quoted form of (pf & ".log")
	end try
	activate
	if ok then
		set r to display dialog msg & return & return & "Tipp: „Kommentare mitlaufen“ – die Übersicht zeigt dann immer das Foto, das gerade in Camera Raw offen ist." buttons {"Schließen", "Kommentare mitlaufen"} default button 2 with title "Auswahl nach Bridge"
		if button returned of r is "Kommentare mitlaufen" then
			startLive(dirPath, false)
			return
		end if
	else
		display dialog msg buttons {"OK"} default button 1 with title "Auswahl nach Bridge"
	end if
	quitIfIdle()
end runTool

on startLive(dirPath, openOverview)
	if dirPath does not end with "/" then set dirPath to dirPath & "/"
	if openOverview then
		set html to ""
		try
			set html to do shell script "cd " & quoted form of dirPath & " && ls -t Kundenauswahl*.html | head -n 1"
		end try
		if html is "" then
			display dialog "In diesem Ordner gibt es noch keine Kundenauswahl-Übersicht. Bitte zuerst „Kundenauswahl holen“ (oder auf der Galerie-Seite „In Bridge öffnen“)." buttons {"OK"} default button 1 with title "Auswahl nach Bridge"
			quitIfIdle()
			return
		end if
		do shell script "open " & quoted form of (dirPath & html)
	end if
	set liveDir to dirPath
	set liveFile to dirPath & ".kundenauswahl-live.js"
	set shotFile to (do shell script "mktemp -t fotogalerie-live") & ".png"
	set lastText to "-"
	set winBounds to ""
	display notification "Die Kommentar-Übersicht folgt jetzt dem Foto in Camera Raw. Beenden: Rechtsklick auf das App-Symbol im Dock → Beenden." with title "Kommentare laufen mit"
end startLive

-- Dateiname des Fotos, das gerade in Camera Raw offen ist ("" wenn keins).
-- Die Fensterposition kommt vom Fenster-Server von macOS (fenster.js), nicht über Bedienungshilfen
-- aus Bridge – so wird Camera Raw beim Bearbeiten nicht ausgebremst. Sie wird nur alle paar
-- Sekunden neu geholt oder wenn kein Dateiname erkannt wurde.
on readCameraRawTitle()
	set nowS to (current application's NSDate's |date|()'s timeIntervalSince1970()) as real
	if winBounds is "" or nowS - boundsAt > 5 then
		set winBounds to do shell script "osascript -l JavaScript " & quoted form of ((POSIX path of (path to me)) & "Contents/Resources/werkzeug/fenster.js")
		set boundsAt to nowS
	end if
	if winBounds is "" then return ""
	if winBounds is "!sr" then
		set winBounds to ""
		return "!sr"
	end if
	set AppleScript's text item delimiters to ","
	set {x, y, ww} to text items 1 thru 3 of winBounds
	set AppleScript's text item delimiters to ""
	-- nur den schmalen Titelstreifen oben im Fenster aufnehmen (dort steht z. B. „_MG_4766.CR3 (1 von 62) - Canon EOS R7“)
	do shell script "screencapture -x -R" & x & "," & y & "," & ww & ",34 " & quoted form of shotFile
	set s to ocrFile(shotFile)
	-- kein Dateiname erkannt: beim nächsten Mal Fensterposition neu holen
	if s does not contain "." then set winBounds to ""
	-- Fenster da, aber gar kein Text: meist fehlt die Erlaubnis für Bildschirmaufnahme
	if s is "" then return "!sr"
	return s
end readCameraRawTitle

on ocrFile(p)
	set u to current application's |NSURL|'s fileURLWithPath:p
	set req to current application's VNRecognizeTextRequest's alloc()'s init()
	req's setRecognitionLevel:0 -- genau
	req's setUsesLanguageCorrection:false
	set h to current application's VNImageRequestHandler's alloc()'s initWithURL:u options:(current application's NSDictionary's dictionary())
	h's performRequests:{req} |error|:(missing value)
	set res to req's results()
	if res is missing value then return ""
	set out to {}
	repeat with r in (res as list)
		set c to (r's topCandidates:1)
		if (c's |count|()) > 0 then set end of out to ((c's firstObject())'s |string|()) as text
	end repeat
	set AppleScript's text item delimiters to " "
	set s to out as text
	set AppleScript's text item delimiters to ""
	return s
end ocrFile

on writeLive(t)
	if liveFile is "" then return
	set ts to ((current application's NSDate's |date|()'s timeIntervalSince1970()) as real) * 1000
	set jd to current application's NSJSONSerialization's dataWithJSONObject:{t:t, ts:ts} options:0 |error|:(missing value)
	if jd is missing value then return
	set js to (current application's NSString's alloc()'s initWithData:jd encoding:4) as text
	set s to current application's NSString's stringWithString:("window.__live&&window.__live(" & js & ");")
	s's writeToFile:liveFile atomically:true encoding:4 |error|:(missing value)
end writeLive
