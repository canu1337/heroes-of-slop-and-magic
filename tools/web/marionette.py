"""Tiny Marionette client (Firefox's built-in remote protocol): no third-party code."""
import base64, json, socket, sys, time

class M:
    def __init__(self, port=2829):
        for _ in range(100):
            try:
                self.s = socket.create_connection(("127.0.0.1", port)); break
            except OSError:
                time.sleep(0.3)
        self.s.settimeout(45)  # a hung or closed browser fails the test instead of blocking it
        self.id = 0
        self._read()  # handshake
        self.cmd("WebDriver:NewSession", {"capabilities": {}})

    def _read(self):
        n = b""
        while not n.endswith(b":"):
            c = self.s.recv(1)
            if not c:
                raise ConnectionError("Firefox closed the connection")
            n += c
        n = int(n[:-1]); data = b""
        while len(data) < n:
            c = self.s.recv(n - len(data))
            if not c:
                raise ConnectionError("Firefox closed the connection")
            data += c
        return json.loads(data)

    def cmd(self, name, params=None):
        self.id += 1
        msg = json.dumps([0, self.id, name, params or {}]).encode()
        self.s.sendall(str(len(msg)).encode() + b":" + msg)
        while True:
            r = self._read()
            if r[0] == 1 and r[1] == self.id:
                if r[2]:
                    raise RuntimeError(r[2])
                return r[3]

    def shot(self, path):
        v = self.cmd("WebDriver:TakeScreenshot", {"full": False})["value"]
        open(path, "wb").write(base64.b64decode(v))

    def js(self, script):
        return self.cmd("WebDriver:ExecuteScript", {"script": script, "args": []}).get("value")

    def click(self, x, y):
        self.cmd("WebDriver:PerformActions", {"actions": [{"type": "pointer", "id": "mouse", "parameters": {"pointerType": "mouse"},
            "actions": [{"type": "pointerMove", "x": int(x), "y": int(y), "origin": "viewport", "duration": 50},
                        {"type": "pointerDown", "button": 0}, {"type": "pause", "duration": 80}, {"type": "pointerUp", "button": 0}]}]})
        self.cmd("WebDriver:ReleaseActions")

    def key(self, k):
        self.cmd("WebDriver:PerformActions", {"actions": [{"type": "key", "id": "kb", "actions": [
            {"type": "keyDown", "value": k}, {"type": "pause", "duration": 60}, {"type": "keyUp", "value": k}]}]})
        self.cmd("WebDriver:ReleaseActions")
