# Little helpers · Маленькі помічники

A phone on the sofa becomes a TV remote. A desk lamp starts to brighten before the alarm. A half-written sentence waits under the cursor until you accept it.

These are small tools for everyday jobs around the Mac and the house. Each folder stands on its own. The table tells you what you can actually run.

| Helper | What it does | Public edition |
| --- | --- | --- |
| [tinyTV](https://github.com/edwin0912-00/tinyTV) | Pick a file on a Mac, watch on the TV and change audio from a phone | Client, server and setup guide |
| [tinyLight](https://github.com/edwin0912-00/tinyLight) | Turn a Bluetooth lamp into a sunrise alarm | Bridge, Nanlite driver and hardware-free tests |
| [tinyBrain](tinyBrain) | Search notes and preview a reply before inserting it | Swift package for macOS 14+, with tests and [component history](tinyBrain/COMPONENTS.md) |
| [tinyVoice](tinyVoice) | Dictate a sentence or keep speaker turns together in meeting notes | Swift source and overlay renderer, without recordings, model weights, sound assets or signed packages |
| [tinyBell](tinyBell) | Decide when a family routine or reminder is due | Swift rules library and tests. No family accounts or device management service |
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
/tmp/tiny-search-check --selftest
```

## Home use

The media clients are free for home use only, intended for non-commercial viewing. Use media you may legally play and share. P2P transfers can send data to other peers. Code licenses and provider terms apply separately.

Маленькі помічники працюють окремо. Для перегляду вдома обирайте матеріали, які маєте право відтворювати й поширювати. У цій збірці немає особистих записів, сімейних облікових даних або готових медіакаталогів.

[Component credits and license notices](CREDITS.md)
