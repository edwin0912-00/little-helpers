# tinySearch

Check a transfer without leaving the app you’re working in. The menu bar shows what is downloading, what is paused and how much space remains.

<p align="center"><img src="demo/queue.png" width="430" alt="Home queue with an active film, a paused audio transfer and a completed recording"></p>

Native SwiftUI panel with three sample transfers. [Run the isolated API check](demo/check.py) to exercise the client without connecting to a home server.

## When to use it

- **Menu bar P2P queue control**: inspect active P2P transfers, pause/resume items, select individual files inside a multi-file package, or toggle quiet bandwidth mode.
- **Grouped search cards**: group matching P2P results by title, inspect codecs/audio metadata, and hand off playback-ready items to a local player.
- **Peer switching and URL encoding**: switch between local and peer API endpoints via the server menu while safely percent-encoding composite transfer IDs.

## Included here

- Included: [`TinySearch.swift`](TinySearch.swift) (single-file macOS SwiftUI + AppKit client with built-in `--api` and `--selftest` flags).
- Excluded: search backend daemon, P2P engine, indexers, and host configurations. Supply your own compatible local API service.

## Build and verify locally

```sh
swiftc -parse-as-library tinySearch/TinySearch.swift -o /tmp/tiny-search-check
python3 tinySearch/demo/check.py
```

*Note: Only use P2P transfers for media you are legally permitted to download and share. P2P transfers can upload pieces to other peers.*
