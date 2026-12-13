import json
import threading
import subprocess
from http.server import HTTPServer, BaseHTTPRequestHandler

class FixtureHandler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        pass

    def _send(self, code, payload):
        body = json.dumps(payload).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path == "/api/server":
            self._send(200, {
                "name": "fixture-node",
                "public_url": "http://127.0.0.1:8896",
                "tv": True,
                "peers": [{"name": "peer-lab", "url": "http://127.0.0.1:8897"}]
            })
        elif self.path == "/api/torrents":
            self._send(200, [
                {
                    "id": "tr:12",
                    "engine": "transmission",
                    "hash": "a" * 40,
                    "name": "Big Buck Bunny (2008) 1080p [synthetic fixture]",
                    "state": "downloading",
                    "error": "",
                    "size": 742000000,
                    "progress": 0.64,
                    "down": 4200000,
                    "up": 310000,
                    "eta": 82,
                    "ratio": 0.4
                },
                {
                    "id": "tv:" + "b" * 40,
                    "engine": "tv",
                    "hash": "b" * 40,
                    "name": "Sintel (2010) 4K [synthetic fixture]",
                    "state": "seeding",
                    "error": "",
                    "size": 1480000000,
                    "progress": 1.0,
                    "down": 0,
                    "up": 850000,
                    "eta": -1,
                    "ratio": 1.2
                }
            ])
        elif self.path == "/api/client":
            self._send(200, {"alt_speed": False, "free_gb": 128.4})
        elif self.path == "/api/sources":
            self._send(200, [{"id": "fixture", "label": "Fixture P2P", "ok": True, "ms": 14, "n": 2, "cooldown": 0}])
        elif self.path == "/api/jobs":
            self._send(200, [])
        elif self.path == "/api/torrents/tr%3A12/files":
            self._send(200, [
                {"index": 0, "name": "big_buck_bunny_1080p.mkv", "size": 740000000, "done": 473600000, "wanted": True},
                {"index": 1, "name": "subtitles_en.srt", "size": 2000000, "done": 2000000, "wanted": True}
            ])
        elif self.path == "/api/torrents/tr%3A999999/files":
            self._send(404, {"error": "Немає такого торента"})
        else:
            self._send(404, {"error": "not found"})

    def do_POST(self):
        length = int(self.headers.get("Content-Length", "0"))
        raw = self.rfile.read(length) if length else b"{}"
        data = json.loads(raw.decode("utf-8"))
        if self.path == "/api/torrents/tr%3A999999":
            self._send(200, {"ok": True})
        elif self.path.startswith("/api/torrents/tv%3A"):
            action = data.get("action")
            if action == "keep":
                self._send(404, {"error": "Немає такого торента на рушії ТВ"})
            elif action == "pause":
                self._send(400, {"error": "Рушій ТВ цього не вміє"})
            else:
                self._send(200, {"ok": True})
        elif self.path == "/api/client":
            self._send(200, {"alt_speed": bool(data.get("alt_speed", False)), "free_gb": 128.4})
        else:
            self._send(404, {"error": "not found"})

srv = HTTPServer(("127.0.0.1", 0), FixtureHandler)
port = srv.server_address[1]
t = threading.Thread(target=srv.serve_forever, daemon=True)
t.start()
try:
    res = subprocess.run(
        ["/tmp/tiny-search-check", "--api", f"http://127.0.0.1:{port}/api/", "--selftest"],
        capture_output=True, text=True, timeout=15
    )
    print(res.stdout, end="")
    if res.stderr:
        print(res.stderr, end="")
    raise SystemExit(res.returncode)
finally:
    srv.shutdown()
