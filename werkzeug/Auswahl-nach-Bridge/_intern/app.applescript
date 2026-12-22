-- Auswahl nach Bridge (Mac-App)
-- Wird vom Knopf „In Bridge öffnen“ auf der Galerie-Seite gestartet (Link fotogalerie-bridge://open?g=CODE)
-- oder direkt per Doppelklick (fragt dann nach dem Kundenlink).
property bundleID : "at.jakobberger.auswahl-nach-bridge"

on run
	activate
	try
		set theLink to text returned of (display dialog "Kundenlink der Galerie einfügen:" default answer "" with title "Auswahl nach Bridge")
	on error
		return
	end try
	runTool(theLink)
end run

on open location theURL
	runTool(theURL)
end open location

on runTool(theLink)
	activate
	-- zuletzt benutzten Ordner vorschlagen
	set defLoc to missing value
	try
		set lastDir to do shell script "defaults read " & bundleID & " lastDir"
		set defLoc to (POSIX file lastDir) as alias
	end try
	set thePrompt to "Wo liegen die Original-Fotos (RAW oder JPG) zu dieser Galerie?"
	try
		if defLoc is missing value then
			set theFolder to choose folder with prompt thePrompt
		else
			set theFolder to choose folder with prompt thePrompt default location defLoc
		end if
	on error
		return
	end try
	set dirPath to POSIX path of theFolder
	try
		do shell script "defaults write " & bundleID & " lastDir " & quoted form of dirPath
	end try

	set toolDir to (POSIX path of (path to me)) & "Contents/Resources/werkzeug/"
	set pf to do shell script "mktemp -t fotogalerie-bridge"
	set pid to do shell script "cd " & quoted form of toolDir & " && PROGRESS_FILE=" & quoted form of pf & " GALLERY_LINK=" & quoted form of theLink & " PHOTO_DIR=" & quoted form of dirPath & " /usr/bin/perl ./auswahl-nach-bridge.pl > " & quoted form of (pf & ".log") & " 2>&1 & echo $!"

	set progress total steps to -1
	set progress completed steps to 0
	set progress description to "Bewertungen werden in deine Fotos geschrieben …"
	set progress additional description to "Galerie wird geladen …"
	repeat
		delay 0.3
		set st to ""
		try
			set st to do shell script "tail -n 1 " & quoted form of pf
		end try
		if st starts with ("p" & tab) then
			set AppleScript's text item delimiters to tab
			set parts to text items of st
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
	display dialog msg buttons {"OK"} default button 1 with title "Auswahl nach Bridge"
end runTool
