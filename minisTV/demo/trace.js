'use strict';
const fs = require('fs');
const os = require('os');
const path = require('path');
const Store = require('../piece-store');

const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'ministv-demo-'));
const s = new Store(4, { dir, maxBytes: 8, memoryBytes: 4, headerPieces: 1 });
const put = (i, b) => new Promise((r, j) => s.put(i, Buffer.from(b), e => e ? j(e) : r()));
const get = i => new Promise((r, j) => s.get(i, (e, b) => e ? j(e) : r(b)));

(async () => {
  console.log('minisTV PieceStore synthetic trace (4 pieces, maxBytes=8, memoryBytes=4, headerPieces=1)');
  console.log('-'.repeat(88));
  await put(0, 'HEAD');
  console.log(`put(0, "HEAD")  -> cacheBytes=${s.cacheBytes}B  evicted=${s.evicted}  diskPieces=${fs.readdirSync(dir).filter(x=>x.endsWith('.piece')).length}`);
  await put(1, '1111');
  console.log(`put(1, "1111")  -> cacheBytes=${s.cacheBytes}B  evicted=${s.evicted}  diskPieces=${fs.readdirSync(dir).filter(x=>x.endsWith('.piece')).length}`);
  await get(0);
  console.log(`get(0)          -> "${(await get(0)).toString()}" (pinned header stays warm)`);
  await put(2, '2222');
  console.log(`put(2, "2222")  -> cacheBytes=${s.cacheBytes}B  evicted=${s.evicted}  (cap held at 8B, piece 1 evicted)`);
  await put(3, '3333');
  console.log(`put(3, "3333")  -> cacheBytes=${s.cacheBytes}B  evicted=${s.evicted}  (cap held at 8B, piece 2 evicted)`);
  console.log(`get(0)          -> "${(await get(0)).toString()}" (header piece still retained)`);
  try {
    await get(1);
  } catch (e) {
    console.log(`get(1)          -> Error statusCode=${e.statusCode} (${e.message || 'Gone'})`);
  }
  await new Promise(r => s.destroy(r));
  console.log(`destroy()       -> remaining files=${fs.readdirSync(dir).length}`);
  fs.rmSync(dir, { recursive: true, force: true });
})();
