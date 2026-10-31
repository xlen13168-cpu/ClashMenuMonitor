"""Local Unix-socket fixtures only: no TCP listener or real Clash access."""
import http.server
import json
import os
from pathlib import Path
import socketserver
import subprocess
import tempfile
import threading
import uuid

root = Path(__file__).resolve().parents[1]
fixture = Path(tempfile.mkdtemp(prefix="cmm-socket-", dir="/tmp"))
token = "fixture-" + uuid.uuid4().hex
yaml = fixture / "runtime.yaml"
yaml.write_text("secret: " + token + "\n")
yaml.chmod(0o600)
socket_path = fixture / "control.sock"
replacement_socket = fixture / "replacement.sock"
yaml.write_text("secret: " + token + "\nexternal-controller-unix: " + str(socket_path) + "\n")
graph = {"Manual": {"type": "Selector", "now": "Sample-A", "all": ["Sample-A", "Sample-B"]},
         "Dedicated": {"type": "Selector", "now": "Auto", "all": ["Auto"]},
         "Auto": {"type": "URLTest", "now": "Sample-A", "all": ["Sample-A"]},
         "Sample-A": {"type": "Shadowsocks"}, "Sample-B": {"type": "Shadowsocks"}}
writes = []
request_sockets = []


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def reply(self, status, payload=None):
        body = b"" if payload is None else json.dumps(payload).encode()
        self.send_response(status)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def authenticated(self):
        if self.headers.get("Authorization") == "Bearer " + token:
            return True
        self.reply(401)
        return False

    def do_GET(self):
        request_sockets.append(self.server.server_address)
        if not self.authenticated():
            return
        if self.path == "/traffic":
            self.reply(200, {"up": 2048, "down": 8192})
        elif self.path == "/proxies":
            self.reply(200, {"proxies": graph})
        elif "/delay?" in self.path:
            self.reply(200, {"delay": 140})
        elif self.path == "/proxies/Manual":
            self.reply(200, graph["Manual"])
        else:
            self.reply(404)

    def do_PUT(self):
        if not self.authenticated():
            return
        payload = json.loads(self.rfile.read(int(self.headers.get("Content-Length", "0"))))
        if self.path != "/proxies/Manual" or payload.get("name") not in graph["Manual"]["all"]:
            self.reply(403)
            return
        graph["Manual"]["now"] = payload["name"]
        writes.append(self.path)
        self.reply(204)


class Server(socketserver.UnixStreamServer):
    allow_reuse_address = False


def run(args):
    result = subprocess.run(args, cwd=root, capture_output=True, text=True, timeout=30)
    assert token not in result.stdout + result.stderr, "Credential leak"
    assert result.returncode == 0, "Synthetic integration failed (output withheld)"
    return result.stdout


with Server(str(socket_path), Handler) as server, Server(str(replacement_socket), Handler) as replacement:
    os.chmod(socket_path, 0o600)
    worker = threading.Thread(target=server.serve_forever, daemon=True)
    worker.start()
    replacement_worker = threading.Thread(target=replacement.serve_forever, daemon=True)
    replacement_worker.start()
    config = {"schemaVersion": 1, "socketPath": "/tmp/verge/verge-mihomo.sock", "credentialYAMLPath": str(yaml),
              "ordinaryGroup": "Manual", "codexGroup": "", "codexRestoreTarget": "", "googleGroup": "",
              "probeGroup": "", "probeListenerName": "", "excludeHongKong": True,
              "excludeHighMultiplier": True, "excludeResidential": True}
    settings = fixture / "settings.json"
    settings.write_text(json.dumps(config))
    settings.chmod(0o600)
    executable = root / "dist/ClashMenuMonitorCommunity.app/Contents/MacOS/ClashMenuMonitor"
    for _ in range(2):
        text = run([str(executable), "--configuration", str(settings), "--diagnose"])
        assert "health=green" in text and "ordinary=Sample-A" in text and "download=8 KB/s" in text
    assert not writes
    run([str(root / "build/SocketSwitchTest"), str(settings), str(replacement_socket)])
    assert str(replacement_socket) in request_sockets, "Same client did not reload runtime endpoint"
    assert writes == ["/proxies/Manual", "/proxies/Manual"]
    assert graph["Manual"]["now"] == "Sample-A" and graph["Dedicated"]["now"] == "Auto"
    offline = run([str(executable), "--configuration", str(settings), "--diagnose-offline"])
    assert "health=red" in offline and "control=unavailable" in offline
    server.shutdown()
    replacement.shutdown()
    worker.join(timeout=2)
    replacement_worker.join(timeout=2)
print("PASS socket integration: runtime discovery, same-client endpoint reload, Bearer, green monitoring, restart, ordinary-only ACK/restore, missing socket red; no real routes accessed")
