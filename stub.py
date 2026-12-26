# OpenAI-compatible stub: the reply names the model asked for, so it shows which agent answered.
import json, time, uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_POST(self):
        req = json.loads(self.rfile.read(int(self.headers["content-length"])))
        text = "answered by agent " + req["model"].removesuffix("-model")
        base = {"id": "c-" + uuid.uuid4().hex, "created": int(time.time()), "model": req["model"]}
        usage = {"prompt_tokens": 10, "completion_tokens": 5, "total_tokens": 15}
        if req.get("stream"):
            self.send_response(200); self.send_header("content-type", "text/event-stream"); self.end_headers()
            for ch in ({"index": 0, "delta": {"role": "assistant", "content": text}, "finish_reason": None}, {"index": 0, "delta": {}, "finish_reason": "stop"}):
                self.wfile.write(b"data: " + json.dumps({**base, "object": "chat.completion.chunk", "choices": [ch], "usage": usage}).encode() + b"\n\n")
            self.wfile.write(b"data: [DONE]\n\n")
        else:
            body = json.dumps({**base, "object": "chat.completion", "choices": [{"index": 0, "message": {"role": "assistant", "content": text}, "finish_reason": "stop"}], "usage": usage}).encode()
            self.send_response(200); self.send_header("content-type", "application/json"); self.send_header("content-length", str(len(body))); self.end_headers(); self.wfile.write(body)
ThreadingHTTPServer(("127.0.0.1", 19802), H).serve_forever()
