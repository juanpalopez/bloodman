"""A registry that wants a login as Docker Hub does, in front of one that wants none.
usage: token.py PORT REAL-REGISTRY   (the user is "user", the password "pass word")
Anybody may pull. Each push needs a token for that repository, which is good for a few requests only."""
import base64, http.client, http.server, secrets, sys, urllib.parse

port, real = int(sys.argv[1]), sys.argv[2]
GOOD = "Basic " + base64.b64encode(b"user:pass word").decode()
tokens = {}


class Door(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass

    def answer(self, code, body=b"", headers={}):
        self.send_response(code)
        for k, v in headers.items():
            self.send_header(k, v)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    def handle_any(self):
        size = self.headers.get("Content-Length")
        body = self.rfile.read(int(size)) if size else b""
        url = urllib.parse.urlsplit(self.path)
        login = self.headers.get("Authorization", "")
        if url.path == "/token":
            if login and login != GOOD:
                return self.answer(401)
            scopes = urllib.parse.parse_qs(url.query).get("scope", [])
            token = secrets.token_hex(8)
            tokens[token] = [6, {s.split(":")[1] for s in scopes if login == GOOD and "push" in s.split(":")[2]}]
            return self.answer(200, b'{"token": "%s"}' % token.encode())
        pushes = self.command not in ("GET", "HEAD")
        repo = url.path.removeprefix("/v2/").rsplit("/manifests/")[0].split("/blobs/")[0]
        left, allowed = tokens.get(login.removeprefix("Bearer "), [0, set()])
        if left < 1 or (pushes and repo not in allowed):
            realm = f'Bearer realm="http://127.0.0.1:{port}/token",service="door",scope="repository:{repo}:pull"'
            return self.answer(401, b"no", {"WWW-Authenticate": realm})
        tokens[login.removeprefix("Bearer ")][0] -= 1
        c = http.client.HTTPConnection(real)
        c.request(self.command, self.path, body, {k: v for k, v in self.headers.items() if k not in ("Authorization", "Content-Length", "Transfer-Encoding", "Expect")})
        a = c.getresponse()
        keep = {k: v.replace(f"http://{real}", "") for k, v in a.getheaders() if k not in ("Content-Length", "Connection", "Date")}
        data = a.read()
        if self.command == "HEAD":
            self.send_response(a.status)
            for k, v in a.getheaders():
                self.send_header(k, v)
            return self.end_headers()
        self.answer(a.status, data, keep)

    do_GET = do_HEAD = do_PUT = do_POST = do_PATCH = handle_any


http.server.ThreadingHTTPServer(("127.0.0.1", port), Door).serve_forever()
