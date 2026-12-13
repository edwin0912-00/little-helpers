# Little helpers · Маленькі помічники

A phone on the sofa becomes a TV remote. A desk lamp starts to brighten before the alarm. A half-written sentence waits under the cursor until you accept it.

[tinyVoice](tinyVoice) · [tinyBrain](tinyBrain) · [tinyLight](https://github.com/edwin0912-00/tinyLight) · [tinyTV](https://github.com/edwin0912-00/tinyTV) · [tinySearch](tinySearch) · [tinyBell](tinyBell) · [tinyTV Kids](tinyTV-Kids) · [minisTV](minisTV)

## During the day

<a href="tinyVoice"><img src="tinyVoice/demo/overlay-runtime.gif" width="100%" alt="tinyVoice moves from listening to processing a sentence about Tuesday’s meeting"></a>

**[tinyVoice](tinyVoice)** keeps a sentence in view while you dictate. **[tinyBrain](tinyBrain)** helps you find the note again when you need to reply.

<table>
<tr><td width="50%" align="center"><a href="tinyBrain"><img src="tinyBrain/demo/native-panel.png" width="75%" alt="Search recent notes in tinyBrain"></a></td><td width="50%" align="center"><a href="tinySearch"><img src="tinySearch/demo/queue.png" width="94%" alt="Check the home download queue in tinySearch"></a></td></tr>
<tr><td><b>tinyBrain</b> · Open recent notes and search meeting records.</td><td><b>tinySearch</b> · Check a transfer, switch servers or enable quiet mode.</td></tr>
</table>

## Around the house

<table>
<tr><td width="33%" align="center"><a href="https://github.com/edwin0912-00/tinyTV"><img src="https://raw.githubusercontent.com/edwin0912-00/tinyTV/main/docs/screenshots/demo.gif" alt="tinyTV gesture control, browsing and audio selection"></a></td><td width="34%" align="center"><a href="https://github.com/edwin0912-00/tinyLight"><img src="https://raw.githubusercontent.com/edwin0912-00/tinyLight/main/docs/phone.png" alt="Warm room lighting with two alarms"></a></td><td width="33%" align="center"><a href="tinyBell"><img src="tinyBell/demo/phone.png" alt="tinyBell phone controls"></a></td></tr>
<tr><td><b>tinyTV</b> · Resume an episode.</td><td><b>tinyLight</b> · Wake up to a gradual sunrise.</td><td><b>tinyBell</b> · Send a reminder from a phone.</td></tr>
</table>

**[tinyTV Kids](tinyTV-Kids)** checks the time left before bedtime. **[minisTV](minisTV)** keeps playback within a fixed storage budget.

*The interfaces use sample records and device state. The tinyVoice animation uses synthetic levels and example text. No household data is shown.*

## What you can run

| Helper | What it does | Public edition |
| --- | --- | --- |
| [tinyTV](https://github.com/edwin0912-00/tinyTV) | Pick a file on a Mac, watch on the TV and change audio from a phone | Client, server and setup guide |
| [tinyLight](https://github.com/edwin0912-00/tinyLight) | Turn a Bluetooth lamp into a sunrise alarm | Bridge, Nanlite driver and hardware-free tests |
| [tinyBrain](tinyBrain) | Search notes and preview a reply before inserting it | Swift package for macOS 14+, with tests and [component history](tinyBrain/COMPONENTS.md) |
| [tinyVoice](tinyVoice) | Dictate a sentence or keep speaker turns together in meeting notes | Swift source and overlay renderer, without recordings, model weights, sound assets or signed packages |
| [tinyBell](tinyBell) | Decide when a family routine or reminder is due | Swift rules, phone client and tests. Bring your own home service |
| [tinySearch](tinySearch) | Check a home P2P queue from the menu bar | SwiftUI client. Supply your own compatible search service |
| [tinyTV Kids](tinyTV-Kids) | Work out whether a viewing window is open on a school night | Standalone schedule calculation. No catalog or playback providers |
| [minisTV](minisTV) | Keep a stream within a fixed storage budget | JavaScript piece store and eviction test |

## Try a helper

Run these from the repository root. The first example needs Node.js. The others use Swift on macOS.

```sh
node minisTV/test-piece-store.js
swift test --package-path tinyBell
swift build --package-path tinyBrain
swiftc -parse-as-library tinySearch/TinySearch.swift -o /tmp/tiny-search-check
python3 tinySearch/demo/check.py
```

## Home use

The media clients are free for home use only, intended for non-commercial viewing. Use media you may legally play and share. P2P transfers can send data to other peers. Code licenses and provider terms apply separately.

Маленькі помічники працюють окремо. Для перегляду вдома обирайте матеріали, які маєте право відтворювати й поширювати. У цій збірці немає особистих записів, сімейних облікових даних або готових медіакаталогів.

[Component credits and license notices](CREDITS.md)
