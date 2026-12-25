-- Auswahl nach Bridge (Mac-App)
-- * Knopf „In Bridge öffnen“ auf der Galerie-Seite (Link fotogalerie-bridge://open?g=CODE)
--   oder Doppelklick: holt Sterne, Auswahl und Kommentare des Kunden in deine Original-Fotos.
-- * „Kommentare mitlaufen“: Die Kommentar-Übersicht im Browser zeigt immer das Foto,
--   das gerade in Camera Raw offen ist (mitlaufen.js).
-- Die eigentliche Arbeit machen die Dateien in ~/Library/Application Support/Auswahl nach Bridge/werkzeug.
-- So bleibt die App bei Updates unverändert und macOS behält die Erlaubnis „Bildschirmaufnahme“.
-- Bewusst ohne „property“: die App soll sich nie selbst verändern (sonst verliert sie ihre Erlaubnisse).
-- Wird als „bleibt offen“-Programm gebaut (osacompile -s).
use AppleScript version "2.4"
use scripting additions

global livePid

on toolDir()
	return (POSIX path of (path to application support folder from user domain)) & "Auswahl nach Bridge/werkzeug/"
end toolDir

on currentPid()
	try
		return livePid
	on error
		return ""
	end try
end currentPid

on run
	activate
	try
		set r to display dialog "Was möchtest du machen?" buttons {"Beenden", "Nur Kommentare mitlaufen", "Kundenauswahl holen"} default button 3 with title "Auswahl nach Bridge"
	on error
		quitIfIdle()
		return
	end try
	set b to button returned of r
	if b is "Kundenauswahl holen" then
		try
			set theLink to text returned of (display dialog "Kundenlink der Galerie einfügen:" default answer "" with title "Auswahl nach Bridge")
		on error
			quitIfIdle()
			return
		end try
		runTool(theLink)
	else if b is "Nur Kommentare mitlaufen" then
		set d to chooseDir("In welchem Ordner liegen die Fotos (und die Kundenauswahl-Übersicht)?")
		if d is "" then
			quitIfIdle()
			return
		end if
		startLive(d, true)
	else
		quitIfIdle()
	end if
end run

on open location theURL
	runTool(theURL)
end open location

on idle
	-- endet das Mitlaufen von selbst (z. B. Fehler), App ebenfalls beenden
	set p to currentPid()
	if p is not "" then
		try
			do shell script "kill -0 " & p
		on error
			set livePid to ""
			tell me to quit
		end try
	end if
	return 10
end idle

on quit
	stopLive()
	continue quit
end quit

on stopLive()
	set p to currentPid()
	if p is not "" then
		try
			do shell script "kill " & p
		end try
	end if
	set livePid to ""
end stopLive

on quitIfIdle()
	if currentPid() is "" then tell me to quit
end quitIfIdle

on chooseDir(thePrompt)
	set defLoc to missing value
	try
		set lastDir to do shell script "defaults read at.jakobberger.auswahl-nach-bridge.einstellungen lastDir"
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
		do shell script "defaults write at.jakobberger.auswahl-nach-bridge.einstellungen lastDir " & quoted form of dirPath
	end try
	return dirPath
end chooseDir

on runTool(theLink)
	set dirPath to chooseDir("Wo liegen die Original-Fotos (RAW oder JPG) zu dieser Galerie?")
	if dirPath is "" then
		quitIfIdle()
		return
	end if

	set pf to do shell script "mktemp -t fotogalerie-bridge"
	set pid to do shell script "cd " & quoted form of toolDir() & " && PROGRESS_FILE=" & quoted form of pf & " GALLERY_LINK=" & quoted form of theLink & " PHOTO_DIR=" & quoted form of dirPath & " /usr/bin/perl ./auswahl-nach-bridge.pl > " & quoted form of (pf & ".log") & " 2>&1 & echo $!"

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

on startLive(dirPath, askOpen)
	if dirPath does not end with "/" then set dirPath to dirPath & "/"
	set html to ""
	try
		set html to do shell script "cd " & quoted form of dirPath & " && ls -t Kundenauswahl*.html | head -n 1"
	end try
	if html is "" then
		display dialog "In diesem Ordner gibt es noch keine Kundenauswahl-Übersicht. Bitte zuerst „Kundenauswahl holen“ (oder auf der Galerie-Seite „In Bridge öffnen“)." buttons {"OK"} default button 1 with title "Auswahl nach Bridge"
		quitIfIdle()
		return
	end if
	if askOpen then
		set r to display dialog "Ist die Kommentar-Übersicht schon im Browser offen?" buttons {"Ist schon offen", "Übersicht öffnen"} default button 1 with title "Auswahl nach Bridge"
		-- -g: Browser öffnet die Seite im Hintergrund, Camera Raw bleibt vorne
		if button returned of r is "Übersicht öffnen" then do shell script "open -g " & quoted form of (dirPath & html)
	end if
	stopLive()
	set livePid to do shell script "osascript -l JavaScript " & quoted form of (toolDir() & "mitlaufen.js") & " " & quoted form of dirPath & " $PPID > /dev/null 2>&1 & echo $!"
	display notification "Die Kommentar-Übersicht folgt jetzt dem Foto in Camera Raw. Beenden: Rechtsklick auf das App-Symbol im Dock → Beenden." with title "Kommentare laufen mit"
end startLive
