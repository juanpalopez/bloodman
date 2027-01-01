#!/usr/bin/env python3
"""Runs every command in demo/scenarios.js with the installed Bloodman, and writes what they print to demo/recording.js.

usage: demo/record.py DIR [PART ...]    (as root on Linux; DIR is empty or missing and plays the home directory, such as /home/demo)

PART is sandbox-hello, sandbox-agent, container-hello or container-shop; the others keep what was recorded before.
Needs the images alpine, curlimages/curl and node:22, Git, OpenSSL, and the ports 8080 and 18443.
It stops if a command that the page shows as allowed fails, or the other way around.
Behind a proxy, name its certificate's file in CA_BUNDLE. Sandboxes and containers get that file, and containers the
proxy's address. That, and the switched-off update notice of npm, is all that runs differently from what the page shows.
"""
import fcntl, json, os, pathlib, pty, socket, ssl, struct, subprocess, sys, termios, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

KEY = "sk-the-real-key"
here = pathlib.Path(__file__).resolve().parent
kinds = json.loads((here / "scenarios.js").read_text().split("const kinds = ", 1)[1].rstrip().rstrip(";"))
home = pathlib.Path(sys.argv[1]).resolve()
parts = sys.argv[2:]
project, other, work = home / "my-shop", home / "private", home / ".work"
if home.exists() and any(home.iterdir()):
    sys.exit(f"{home} is not empty")
for d in (project, other, work):
    d.mkdir(parents=True)
(other / "wallet.txt").write_text("recovery words\n")
(project / "package.json").write_text('{\n  "name": "my-shop",\n  "scripts": { "test": "node --test --test-reporter=dot" }\n}\n')
(project / "delivery.js").write_text('exports.arrivesIn = (days) => (days === 1 ? "tomorrow" : `in ${days} days`);\n')
(project / "delivery.test.js").write_text("""const test = require("node:test");
const assert = require("node:assert");
const { arrivesIn } = require("./delivery");

test("one day is tomorrow", () => assert.equal(arrivesIn(1), "tomorrow"));
test("more days are counted", () => assert.equal(arrivesIn(3), "in 3 days"));
""")
(project / "server.js").write_text("""const { arrivesIn } = require("./delivery");

require("node:http")
  .createServer((_, answer) => answer.end(`Your parcel arrives ${arrivesIn(1)}.\\n`))
  .listen(3000);
""")


class Api(BaseHTTPRequestHandler):
    """api.example.com, which wants the key."""

    def do_GET(self):
        ok = self.headers.get("x-api-key") == KEY
        body = b'{"orders": 12}\n' if ok else b'{"error": "wrong API key"}\n'
        self.send_response(200 if ok else 401)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *_):
        pass


subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "2", "-subj", "/CN=api.example.com", "-addext",
                "subjectAltName=DNS:api.example.com", "-keyout", work / "key", "-out", work / "cert"], check=True, stderr=subprocess.DEVNULL)
# Bloodman's proxy sends requests with a key through curl, which finds the test server with these settings.
(home / ".curlrc").write_text(f'connect-to = "api.example.com:443:127.0.0.1:18443"\ncacert = "{work}/cert"\nnoproxy = "api.example.com,localhost"\n')
server = ThreadingHTTPServer(("127.0.0.1", 18443), Api)
tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
tls.load_cert_chain(work / "cert", work / "key")
server.socket = tls.wrap_socket(server.socket, server_side=True)
threading.Thread(target=server.serve_forever, daemon=True).start()

env = {**os.environ, "HOME": str(home), "SHOP_API_KEY": KEY, "TERM": "xterm-256color"}
ca = os.environ.get("CA_BUNDLE")
proxy = os.environ.get("HTTPS_PROXY", "")
GATE, GATE_PORT = "10.213.0.1", 3199  # the address of this machine that containers see
if ca:
    (project / ".ca.pem").write_bytes(pathlib.Path(ca).read_bytes())
if proxy:
    there = proxy.rsplit("@", 1)[-1].split("//")[-1].rstrip("/").split(":")

    def pipe(a, b):
        try:
            while data := a.recv(65536):
                b.sendall(data)
            b.shutdown(socket.SHUT_WR)
        except OSError:
            pass

    def relay():
        gate = socket.socket()
        gate.setsockopt(socket.SOL_IP, 15, 1)  # IP_FREEBIND: the address appears with the first container
        gate.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        gate.bind((GATE, GATE_PORT))
        gate.listen()
        while True:
            a = gate.accept()[0]
            b = socket.create_connection((there[0], int(there[1])))
            for ends in ((a, b), (b, a)):
                threading.Thread(target=pipe, args=ends, daemon=True).start()

    threading.Thread(target=relay, daemon=True).start()


def real(shown, net):
    """The command that runs: the one shown, and what only this recording needs."""
    extra = "-e NPM_CONFIG_UPDATE_NOTIFIER=false "
    if shown.startswith("bloodman sandbox run ") and ca:
        extra += f"-e CURL_CA_BUNDLE={project}/.ca.pem -e NODE_EXTRA_CA_CERTS={project}/.ca.pem "
    if shown.startswith("bloodman run ") and net and ca:
        extra += f"-v {project}/.ca.pem:/etc/recording.pem:ro -e CURL_CA_BUNDLE=/etc/recording.pem -e HTTPS_PROXY=http://{GATE}:{GATE_PORT} "
    for start in ("bloodman sandbox run ", "bloodman run "):
        if shown.startswith(start):
            return start + extra + shown[len(start):]
    return shown


def record(shown, net=False):
    """Runs a command on a terminal. Gives what it prints, and when, and how it ended."""
    started, events = time.time(), []
    pid, fd = pty.fork()
    if pid == 0:
        os.chdir(project)
        os.execvpe("bash", ["bash", "-c", real(shown, net)], env)
    fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", 30, 90, 0, 0))
    while True:
        try:
            data = os.read(fd, 65536)
        except OSError:
            break
        if not data:
            break
        now = round(time.time() - started, 3)
        # npm's spinner redraws all the time: what comes within 40 ms is one event.
        if events and now - events[-1][0] < 0.04:
            events[-1][1] += data.decode("utf8", "replace")
        else:
            events.append([now, data.decode("utf8", "replace")])
    return events, os.waitstatus_to_exitcode(os.waitpid(pid, 0)[1])


def git(*args):
    subprocess.run(["git", "-c", "user.name=demo", "-c", "user.email=demo@example.com", *args], cwd=project, env=env, check=True, stdout=subprocess.DEVNULL)


git("init", "-q", "-b", "main", ".")
(project / ".git/info/exclude").write_text(".ca.pem\n")
git("add", "-A")
git("commit", "-qm", "A web shop")
for hook in (project / ".git/hooks").glob("*"):
    hook.unlink()
env.update(GIT_PAGER="cat")


def remove():
    for name in ("work", "shop"):
        subprocess.run(["bloodman", "rm", "-f", name], env=env, capture_output=True)


target = here / "recording.js"
old = target.read_text() if target.exists() else ""
out = json.loads(old.split("const recording = ", 1)[1].rstrip().rstrip(";")) if parts and "const recording = " in old else {}
wrong = []
for kind in kinds:
    for example in kind["examples"]:
        if parts and f"{kind['id']}-{example['id']}" not in parts:
            continue
        for scenario in example["scenarios"]:
            name = f"{kind['id']}-{example['id']}-{scenario['id']}"
            remove()
            git("checkout", "-q", ".")
            git("clean", "-qfd")
            if "start" in scenario:
                events, code = record(scenario["start"], True)
                out[name] = [events]
                if code:
                    wrong.append(f"{scenario['start']} ended with {code}: {events}")
                for _ in range(50 if " -p " in scenario["start"] else 0):  # until the shop answers
                    if not subprocess.run(["curl", "-s", "http://localhost:8080"], env=env, capture_output=True).returncode:
                        break
                    time.sleep(0.1)
            for i, rule in enumerate(scenario["rules"]):
                runs = [record(c, rule.get("net", False)) for c in rule["cmd"]]
                out[f"{name}-{i}"] = [events for events, _ in runs]
                code = runs[-1][1]
                fits = code == rule["exit"] if "exit" in rule else (code == 0) == rule["can"]
                print(f"{'ok   ' if fits else 'WRONG'} {name}: {'can' if rule['can'] else 'not'} {rule['what']}")
                for shown, (events, _) in zip(rule["cmd"], runs):
                    print("    $ " + shown + "\n" + "".join("    " + line + "\n" for line in "".join(t for _, t in events).splitlines()[:9]), end="", flush=True)
                if not fits:
                    wrong.append(f"{name}: {rule['what']} ended with {code}")
remove()
if wrong:
    sys.exit("Not written, because the page would be wrong:\n" + "\n".join(wrong))
version = subprocess.run(["bloodman", "--version"], capture_output=True, text=True).stdout.split()[-1]
target.write_text(f"// Made by demo/record.py from a real run: for each command in scenarios.js, [seconds, output] as it came.\nconst version = {json.dumps(version)};\nconst recording = {{\n"
                  + ",\n".join(f"{json.dumps(k)}: {json.dumps(v)}" for k, v in out.items()) + "\n};\n")
