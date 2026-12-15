# Little helpers · Маленькі помічники

A phone on the sofa becomes a TV remote. A desk lamp starts to brighten before the alarm. A half-written sentence waits under the cursor until you accept it.

[tinyVoice](https://github.com/edwin0912-00/tinyVoice-macOS) · [tinyBrain](https://github.com/edwin0912-00/tinyBrain-macOS) · [tinyLight](https://github.com/edwin0912-00/tinyLight) · [tinyTV](https://github.com/edwin0912-00/tinyTV) · [tinySearch](https://github.com/edwin0912-00/tinySearch) · [tinyBell](https://github.com/edwin0912-00/tinyBell) · [tinyTV Kids](https://github.com/edwin0912-00/tinyTV-Kids) · [minisTV](https://github.com/edwin0912-00/minisTV-iPhone)

## During the day

<a href="https://github.com/edwin0912-00/tinyVoice-macOS"><img src="https://raw.githubusercontent.com/edwin0912-00/tinyVoice-macOS/main/demo/dictation.gif" width="100%" alt="English and Ukrainian dictation into a note with one spelling correction"></a>

**[tinyVoice](https://github.com/edwin0912-00/tinyVoice-macOS)** learns how you spell Caravela after one explicit correction. **[tinyBrain](https://github.com/edwin0912-00/tinyBrain-macOS)** finds the meeting where someone promised the build for Friday.

<table>
<tr><td width="50%" align="center"><a href="https://github.com/edwin0912-00/tinyBrain-macOS"><img src="https://raw.githubusercontent.com/edwin0912-00/tinyBrain-macOS/main/demo/native-panel.png" width="75%" alt="Search recent notes in tinyBrain"></a></td><td width="50%" align="center"><a href="https://github.com/edwin0912-00/tinySearch"><img src="https://raw.githubusercontent.com/edwin0912-00/tinySearch/main/demo/queue.png" width="94%" alt="Check the home download queue in tinySearch"></a></td></tr>
<tr><td><b>tinyBrain</b> · Open recent notes and search meeting records.</td><td><b>tinySearch</b> · Check a transfer, switch servers or enable quiet mode.</td></tr>
</table>

## Around the house

<table>
<tr><td width="33%" align="center"><a href="https://github.com/edwin0912-00/tinyTV"><img src="https://raw.githubusercontent.com/edwin0912-00/tinyTV/main/docs/screenshots/demo.gif" alt="tinyTV gesture control, browsing and audio selection"></a></td><td width="34%" align="center"><a href="https://github.com/edwin0912-00/tinyLight"><img src="https://raw.githubusercontent.com/edwin0912-00/tinyLight/main/docs/phone.png" alt="Warm room lighting with two alarms"></a></td><td width="33%" align="center"><a href="https://github.com/edwin0912-00/tinyBell"><img src="https://raw.githubusercontent.com/edwin0912-00/tinyBell/main/demo/phone.png" alt="tinyBell phone controls"></a></td></tr>
<tr><td><b>tinyTV</b> · Resume an episode.</td><td><b>tinyLight</b> · Wake up to a gradual sunrise.</td><td><b>tinyBell</b> · Send a reminder from a phone.</td></tr>
</table>

**[tinyTV Kids](https://github.com/edwin0912-00/tinyTV-Kids)** checks the time left before bedtime. **[minisTV](https://github.com/edwin0912-00/minisTV-iPhone)** keeps playback within a fixed storage budget.

*The interfaces use sample records and device state. The tinyVoice replay uses synthetic English and Ukrainian speech. No household data is shown.*

## Helpers index

| Helper | What it does | Public edition |
| --- | --- | --- |
| [tinyTV](https://github.com/edwin0912-00/tinyTV) | Pick a file on a Mac, watch on the TV and change audio from a phone | Client, server and setup guide |
| [tinyLight](https://github.com/edwin0912-00/tinyLight) | Turn a Bluetooth lamp into a sunrise alarm | Bridge, Nanlite driver and hardware-free tests |
| [tinyBrain](https://github.com/edwin0912-00/tinyBrain-macOS) | Search notes and preview a reply before inserting it | Swift package for macOS 14+, with tests and [component history](https://github.com/edwin0912-00/tinyBrain-macOS/blob/main/COMPONENTS.md) |
| [tinyVoice](https://github.com/edwin0912-00/tinyVoice-macOS) | Dictate a sentence or keep speaker turns together in meeting notes | Swift app, overlay renderer, tests and local build script |
| [tinyBell](https://github.com/edwin0912-00/tinyBell) | Decide when a family routine or reminder is due | Daemon, native screen agent, relay and phone client |
| [tinySearch](https://github.com/edwin0912-00/tinySearch) | Check a home P2P queue from the menu bar | SwiftUI client, web panel and Python service |
| [tinyTV Kids](https://github.com/edwin0912-00/tinyTV-Kids) | Work out whether a viewing window is open on a school night | Mac app and schedule checks for local media |
| [minisTV](https://github.com/edwin0912-00/minisTV-iPhone) | Run a media server on an iPhone and control a TV without a Mac | iPhone panel, session manager, local media server and P2P cache |

Start with the README of the app you want. Each link above opens an independent repository with its own code, examples and checks.

## Not in this repository

This repository is an index only (`README.md` and `CREDITS.md`). It does not contain application source code, binaries, model weights, personal records, or media catalogs; the eight helpers live in their own linked repositories above.

## Home use

The media clients are free for home use only, intended for non-commercial viewing. Use media you may legally play and share. P2P transfers can send data to other peers. Code licenses and provider terms apply separately.

Маленькі помічники працюють окремо. Для перегляду вдома обирайте матеріали, які маєте право відтворювати й поширювати. У цій збірці немає особистих записів, сімейних облікових даних або готових медіакаталогів.

[Component credits and license notices](CREDITS.md)
