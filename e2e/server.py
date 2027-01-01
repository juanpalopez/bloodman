"""Answers the sandbox test: plain HTTP on one port, and HTTPS that shows the headers it got on another."""
import http.server, json, ssl, sys, threading, time

class Plain(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): pass
    def do_GET(self):
        body = f"plain {self.path} {self.headers['Host']}".encode()
        self.send_response(200); self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)

class Api(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): pass
    def do_POST(self):
        sent = self.rfile.read(int(self.headers.get("Content-Length", 0))).decode()
        self.send_response(200); self.send_header("Transfer-Encoding", "chunked"); self.end_headers()
        for part in (json.dumps({"path": self.path, "key": self.headers["x-api-key"], "host": self.headers["Host"], "sent": sent}), "\nlast\n"):
            self.wfile.write(b"%x\r\n%s\r\n" % (len(part), part.encode())); self.wfile.flush(); time.sleep(0.2)
        self.wfile.write(b"0\r\n\r\n")

plain, secure, cert, key = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3], sys.argv[4]
api = http.server.ThreadingHTTPServer(("127.0.0.1", secure), Api)
c = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER); c.load_cert_chain(cert, key)
api.socket = c.wrap_socket(api.socket, server_side=True)
threading.Thread(target=api.serve_forever, daemon=True).start()
http.server.ThreadingHTTPServer(("0.0.0.0", plain), Plain).serve_forever()
