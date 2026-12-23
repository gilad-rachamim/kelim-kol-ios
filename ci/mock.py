import json
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

class H(BaseHTTPRequestHandler):
    def reply(self, code, body):
        data = json.dumps(body).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_POST(self):
        self.rfile.read(int(self.headers["Content-Length"]))
        if self.path.startswith("/limit"):
            return self.reply(429, {"error": "limit"})
        self.reply(200, {"token": "t"})

    def do_GET(self):
        self.reply(200, {"status": "COMPLETED", "segments": [{"start": 0, "end": 1, "text": "בדיקת תמלול"}]})

ThreadingHTTPServer(("127.0.0.1", 8765), H).serve_forever()
