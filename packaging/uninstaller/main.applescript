property appTitle : "Uninstall Whisper Subtitles"

on run
	set remover to quoted form of (POSIX path of (path to resource "remove.sh"))
	try
		display dialog "Remove Whisper Subtitles from VLC?" & return & return & "VLC itself and its other settings stay as they are." with title appTitle buttons {"Cancel", "Remove"} default button "Remove" cancel button "Cancel" with icon caution

		repeat while (do shell script "pgrep -x VLC || true") is not ""
			display dialog "Please quit VLC first, then click Continue." with title appTitle buttons {"Cancel", "Continue"} default button "Continue" cancel button "Cancel"
		end repeat

		set models to ""
		if (do shell script "ls -d ~/.cache/huggingface/hub/models--Systran--faster-whisper-* 2>/dev/null || true") is not "" then
			set answer to button returned of (display dialog "Also delete the downloaded Whisper models?" & return & return & "They take up space, but another app on this Mac could be using them too." with title appTitle buttons {"Cancel", "Keep Models", "Delete Models"} default button "Delete Models" cancel button "Cancel")
			if answer is "Delete Models" then set models to " models"
		end if

		-- Ask for the password before changing anything, so that cancelling
		-- there leaves everything as it was.
		do shell script "true" with prompt "Whisper Subtitles needs your password to delete its files." with administrator privileges
		do shell script "/bin/bash " & remover & " user" & models
		set myself to do shell script "echo $PPID"
		do shell script "/bin/bash " & remover & " system " & myself with prompt "Whisper Subtitles needs your password to delete its files." with administrator privileges

		display dialog "Whisper Subtitles has been removed." with title appTitle buttons {"OK"} default button "OK"
	on error message number code
		if code is not -128 then display dialog "Something went wrong: " & message with title appTitle buttons {"OK"} default button "OK" with icon stop
	end try
end run
