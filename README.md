# SubAhead for VLC

Live translated subtitles in VLC, for videos that have none. While a video plays, the next few seconds of
audio are run through Whisper **on your own computer** and shown as English
subtitles, on time with the speech.

Free and offline, for Windows, Mac and Linux. This is not an official VideoLAN project.

![image](https://github.com/user-attachments/assets/6600532c-d65a-480a-ade3-4e43053c10e0)

![image](https://github.com/user-attachments/assets/86d6626c-b824-4f4c-9e3f-b27e65baf02b)

## Install

You need [VLC 3](https://www.videolan.org/vlc/). Close VLC, download the installer for
your computer from the [latest release](https://github.com/touchthemirror/subahead-vlc/releases/latest)
and open it:

| Computer | File |
| --- | --- |
| Windows PC (64-bit, Intel or AMD) | `subahead-vlc-<version>-Windows-x64.exe` |
| Mac with an M1, M2, M3 or later chip (Apple silicon) | `subahead-vlc-<version>-macOS-AppleSilicon.pkg` |
| Mac with an Intel chip (macOS 12 or later) | `subahead-vlc-<version>-macOS-Intel.pkg` |
| Ubuntu 22.04, Debian 12, Linux Mint 21 or later (64-bit, Intel or AMD) | `subahead-vlc-<version>-Linux-x64.deb` |

Not sure which Mac you have? Open the Apple menu > **About This Mac**: it says either
**Chip: Apple M...** or **Processor: ... Intel**.

If the Apple silicon file is missing, its build is still waiting for a machine at GitHub.
It is added to the same release when it is done.

The Mac installers are signed and checked by Apple. The Windows one is not signed yet, so
Windows will warn you: choose **More info**, then **Run anyway**.

On Linux, if opening the file does not offer to install it, run
`sudo apt install ./subahead-vlc-*-Linux-x64.deb` in the folder it is in. It uses the
system's own VLC, which it adds if needed, not the Snap or Flatpak one. Other people on
the same computer can add it to their VLC with the command `subahead-vlc`.

Whisper needs a model (about 260 MB for `small`, 80 MB for `base`). The Windows installer
asks which one you want and downloads it. The Mac and Linux ones start the download as they
finish. Anything still missing when you play a video is
downloaded then, showing its progress on the video. After that it works offline. If you
close VLC meanwhile, the download finishes in the background.

Up to version 1.8.1 this was called Whisper Subtitles. Newer versions install over it, and
keep your settings (except on Linux) and models.

### Uninstall

- **Windows**: Settings > Apps > SubAhead for VLC.
- **macOS**: open **Uninstall SubAhead for VLC** in your Applications folder.
- **Linux**: `sudo apt remove subahead-vlc`. To delete the models too, first run
  `subahead-vlc --delete-models`.

## Settings

**View > SubAhead** (macOS: **VLC > Extensions**):

While a video plays, the **Y** key turns the subtitles on and off.

- **Model**: `tiny`, `base`, `small` (default), `medium`, `large-v3`. Bigger is
  more accurate and slower. It runs on your graphics card if that works well (NVIDIA, AMD
  or Intel on Windows and Linux, Apple silicon on a Mac), and otherwise on the processor.
  Intel Macs start with `base`, a lighter model that is quicker but noticeably rougher.
  If yours keeps up, try `small`. Avoid `tiny` for translation unless nothing else keeps up.
  The Windows installer times how fast the bigger ones would run, without downloading
  them, and recommends one.
  A new choice downloads while the old one goes on, and starts with the next video.
- **Task**: `translate` gives English. `transcribe` keeps the spoken language.
- **Spoken language**: `auto`, or a code such as `ja`, `es`, `fr`. Setting it is
  more reliable than `auto`.
- **Seconds to prepare ahead**: 10 by default. Whisper hears this much at a time.
  With 5 it is a little quicker after you start or seek, but translates worse.
- **Hold the video until its first subtitles are ready**: pauses for a few seconds at the
  start, so that the opening lines are not missed. Press play to skip the wait.
- **Downloaded models**: what is on your disk and its size. Pick one and click **Delete**
  twice to free the space. It is downloaded again if you ever switch back to it. This
  only shows once something has been downloaded. Entries marked **old version** are left
  from version 1.6 and before, which used another engine; you can delete them.

## Limits

- Whisper translates **to English only**.
- After seeking, the first few seconds may have no subtitles.
- It reads the media a second time to look ahead, so live streams, discs and
  capture devices will not work. Local files do.
- Snap and Flatpak versions of VLC are sandboxed and not supported.
- Turn off the video's own subtitles, or the two will overlap.

## If something goes wrong

Errors appear on the video. Details are in `helper.log` and `engine.log`, in the `whisper_subs` folder:

- Windows: `%APPDATA%\vlc\whisper_subs`
- macOS: `~/Library/Application Support/org.videolan.vlc/whisper_subs`
- Linux: `~/.local/share/vlc/whisper_subs`

"Skipping ahead" in that log means the computer is too slow for the chosen model.

## How it works

VLC extensions cannot read audio or run on a timer, so there are three parts:

- `lua/extensions/whisper_subs.lua`: the settings panel.
- `lua/intf/whisper_subs_loop.lua`: runs inside VLC, reports the playback position
  and draws the subtitles. The installer enables it in VLC's settings file.
- `helper.py`: decodes the audio ahead and has it translated. VLC starts it, and it
  exits when VLC closes.
- `engine/`: runs Whisper, with [whisper.cpp](https://github.com/ggml-org/whisper.cpp).
  A separate program, so that the helper can go on with the processor if a graphics
  driver fails.

## Code signing policy

The Mac installers are signed, from version 1.8.0 on. The Windows installer is **not
signed yet**; this is also the policy for when it is.

- **What is signed**: only installers that GitHub Actions builds from this repository, for
  a published release or to try one out before it.
- **Committers and reviewers**: [touchthemirror](https://github.com/touchthemirror)
- **Approvers**: [touchthemirror](https://github.com/touchthemirror), who approves each
  release by hand.
- **Mac certificate**: an Apple Developer ID of the maintainer. Apple also scans each
  installer for malware (notarization).
- **Windows certificate**: we plan to apply to [SignPath Foundation](https://signpath.org/).
  If accepted: free code signing provided by [SignPath.io](https://signpath.io/),
  certificate by [SignPath Foundation](https://signpath.org/).

### Privacy

This program will not transfer any information to other networked systems unless
specifically requested by the user or the person installing or operating it.

- Your videos, their audio and the subtitles stay on your computer.
- The sound is read from the video file itself. The microphone is not used.
- The one thing it goes online for is the Whisper model you choose, downloaded from
  [Hugging Face](https://huggingface.co/privacy) when you install or first need it. Like any
  download, that shows them your IP address.
- How fast your computer is stays on it too.
- Usage reports built into the download library are turned off.

## Building

GitHub Actions builds the installers on every push, installs each one, and plays a
Spanish clip in VLC to check that the English comes out. To publish a release,
create one on GitHub with a new tag such as `v1.0.1`; the installers are numbered after
it and added to it as they pass. Other builds get the number after the newest release. To add them from a build that already ran, use the
**Publish installers** workflow with a build that was started by hand or by a tag: the
Mac installers of other builds are not signed.

The libraries are locked in `packaging/requirements.txt`, so they only get security fixes
when that file is refreshed. Do that before a release, with the command at its top.

## License

[MIT](LICENSE) for the code in this repository. The installers also contain other
people's software under its own terms, some of it GPL: see
[THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md).
