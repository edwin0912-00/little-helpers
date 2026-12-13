# minisTV

Bounded JavaScript piece store (`piece-store.js`) that keeps a P2P media stream within a fixed disk and memory storage budget.

![minisTV piece-store test pass and synthetic 8-byte eviction trace](demo/piece-store-output.png)

*Fixture note: Real output from `node minisTV/test-piece-store.js` plus a step-by-step trace of `PieceStore` using a synthetic 4-piece stream (`maxBytes: 8`, `memoryBytes: 4`, `headerPieces: 1`) in a temporary directory.*

## When to use it

- **Fixed-budget streaming cache**: cap on-disk and in-memory piece bytes so long streams never fill a small drive.
- **Pinned container headers**: keep initial header pieces (`headerPieces`) resident while evicting older body pieces in LRU order so seeking and playback headers stay available.
- **Explicit eviction signaling and cleanup**: return `statusCode = 410` when an evicted piece is requested, avoid leftover `.tmp` files on writes, and remove all `.piece` files on `destroy()`.

## Included here

- Included: [`piece-store.js`](piece-store.js) and [`test-piece-store.js`](test-piece-store.js) (Node.js built-ins only, zero npm dependencies).
- Excluded: playback server, media catalog, and remote P2P sources.

## Run tests locally

```sh
node minisTV/test-piece-store.js
node minisTV/demo/trace.js
```
