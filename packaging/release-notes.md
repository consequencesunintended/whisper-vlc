**SubAhead**: live English subtitles in VLC, translated on your own computer with Whisper.

**Which file?**
- Windows PC (64-bit, Intel or AMD): the file ending in `Windows-x64.exe`
- Mac with an M1, M2, M3 or later chip (Apple silicon): the file ending in `macOS-AppleSilicon.pkg` (added when its build finishes)
- Mac with an Intel chip, macOS 12 or later: the file ending in `macOS-Intel.pkg`
- Ubuntu 22.04, Debian 12, Linux Mint 21 or later (64-bit, Intel or AMD): the file ending in `Linux-x64.deb`. It needs the system's own VLC, not the Snap or Flatpak one.

Not sure which Mac you have? Open the Apple menu > **About This Mac**: it says either **Chip: Apple M...** or **Processor: ... Intel**.

Close VLC, open the file, then start VLC and play a video. The installer also downloads the Whisper model. On Mac and Linux that goes on for a few minutes after it has finished.

The Mac installers are signed and checked by Apple. The Windows one is not signed yet, so expect a warning:
- Windows: **More info**, then **Run anyway**.

To turn the subtitles on or off, press **Y** while a video plays. To change settings: **View > SubAhead** on Windows and Linux, **VLC > Extensions > SubAhead** on a Mac.

[Code signing policy](https://github.com/touchthemirror/subahead-vlc#code-signing-policy) · [Third-party licenses and source code](https://github.com/touchthemirror/subahead-vlc/blob/main/THIRD_PARTY_LICENSES.md)

To remove it: **Settings > Apps** on Windows, **Uninstall SubAhead for VLC** in the Applications folder on a Mac, or `sudo apt remove subahead-vlc` on Linux.
