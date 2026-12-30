Live English subtitles in VLC, translated on your own computer with Whisper.

**Which file?**
- Windows (64-bit): the file ending in `Windows-x64.exe`
- Mac with an Intel processor, macOS 12 or later: the file ending in `macOS-Intel.pkg`
- Mac with Apple silicon: the file ending in `macOS-AppleSilicon.pkg` (added when its build finishes)

Close VLC, open the file, then start VLC and play a video. The first video downloads the Whisper model.

The installers are not code-signed, so expect a warning:
- Windows: **More info**, then **Run anyway**.
- macOS: close the warning, then **System Settings > Privacy & Security > Open Anyway**.

To change settings or turn the subtitles off: **View > Whisper Subtitles** on Windows, **VLC > Extensions > Whisper Subtitles** on a Mac.

[Code signing policy](https://github.com/touchthemirror/whisper-vlc#code-signing-policy) · [Third-party licenses and source code](https://github.com/touchthemirror/whisper-vlc/blob/main/THIRD_PARTY_LICENSES.md)

To remove it: **Settings > Apps** on Windows, or **Uninstall Whisper Subtitles** in the Applications folder on a Mac.
