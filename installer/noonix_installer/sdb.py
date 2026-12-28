"""samsung's debug bridge, straight to the tv on port 26101"""
import socket, struct, time
from .base import Fail

PORT = 26101
CMD = {c: int.from_bytes(c.encode(), "little") for c in ("CNXN", "OPEN", "OKAY", "WRTE", "CLSE")}
NAME = {v: k for k, v in CMD.items()}


class Sdb:
    def __init__(self, ip, port=PORT, timeout=10):
        self.ip, self.id, self.buf = ip, 0, bytearray()
        try:
            self.s = socket.create_connection((ip, port), timeout)
        except socket.timeout:
            raise Fail("tv_silent", ip=ip)
        except OSError:
            raise Fail("sam_closed", ip=ip)
        self.s.settimeout(timeout)
        self.s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        try:
            self._send("CNXN", 0x01000000, 65536, b"host::\0")
            c, _, size, banner = self._recv()
        except (Fail, OSError):
            self.close()
            raise Fail("sam_busy", ip=ip)
        if c != "CNXN":
            self.close()
            raise Fail("sam_busy", ip=ip)
        self.max, self.banner = max(1024, min(size, 65536)), banner.rstrip(b"\0").decode("utf-8", "replace")

    def close(self):
        try:
            self.s.close()
        except OSError:
            pass

    def __enter__(self): return self
    def __exit__(self, *a): self.close()

    def _send(self, cmd, a, b, data=b""):
        c = CMD[cmd]
        self.s.sendall(struct.pack("<6I", c, a, b, len(data), sum(data) & 0xFFFFFFFF, c ^ 0xFFFFFFFF) + data)

    def _read(self, n):
        while len(self.buf) < n:
            b = self.s.recv(65536)
            if not b:
                raise Fail("tv_dropped")
            self.buf += b
        out = bytes(self.buf[:n])
        del self.buf[:n]
        return out

    def _recv(self):
        c, a, b, n, _, magic = struct.unpack("<6I", self._read(24))
        if c ^ 0xFFFFFFFF != magic or n > 1 << 20:
            raise Fail("tv_dropped")
        return NAME.get(c, "?"), a, b, self._read(n)

    def stream(self, service, timeout=30):
        return Stream(self, service, timeout)

    def run(self, service, timeout=30, line=None):
        """everything the service prints; line(text) gets each line as it comes"""
        out, rest = b"", b""
        with self.stream(service, timeout) as st:
            for b in st:
                out += b
                if line:
                    *full, rest = (rest + b).replace(b"\r", b"\n").split(b"\n")
                    for x in full:
                        line(x.decode("utf-8", "replace"))
        if line and rest:
            line(rest.decode("utf-8", "replace"))
        return out.decode("utf-8", "replace").replace("\r", "\n")

    def capabilities(self):
        raw = self.run("capability:")
        if len(raw) > 2 and "\n" in raw:
            raw = raw[raw.find("secure_protocol") if "secure_protocol" in raw[:20] else 2:]
        return dict(x.split(":", 1) for x in raw.split("\n") if ":" in x)

    def push(self, data, path, progress=None):
        with self.stream("sync:", 60) as st:
            head = ("%s,%d" % (path, 0o100644)).encode()
            st.write(b"SEND" + struct.pack("<I", len(head)) + head)
            step = 65536 - 8 if self.max >= 65536 else self.max - 8
            for i in range(0, len(data), step):
                part = data[i:i + step]
                st.write(b"DATA" + struct.pack("<I", len(part)) + part)
                if progress:
                    progress(min(1, (i + step) / len(data)))
            st.write(b"DONE" + struct.pack("<I", int(time.time())))
            r = st.read(8)
            if r[:4] != b"OKAY":
                n = struct.unpack("<I", r[4:])[0]
                raise Fail("copy_failed", why=st.read(min(n, 500)).decode("utf-8", "replace"))
            st.write(b"QUIT" + bytes(4))


class Stream:
    def __init__(self, sdb, service, timeout):
        self.d, self.old = sdb, sdb.s.gettimeout()
        sdb.s.settimeout(timeout)
        sdb.id += 1
        self.id, self.peer, self.open, self.got, self.rest = sdb.id, 0, False, [], b""
        sdb._send("OPEN", self.id, 0, service.encode() + b"\0")
        while not self.open:
            if not self._pump():
                raise Fail("tv_refused", what=service.split(":")[0])

    def __enter__(self): return self

    def __exit__(self, *a):
        try:
            if self.open:
                self.d._send("CLSE", self.id, self.peer)
            self.d.s.settimeout(self.old)
        except (OSError, Fail):
            pass

    def _pump(self):
        """one packet; false once the tv closed this stream"""
        try:
            c, a, b, data = self.d._recv()
        except socket.timeout:
            raise Fail("tv_slow")
        except OSError:
            raise Fail("tv_dropped")
        if b != self.id:  # late packet of an earlier stream
            return True
        if c == "OKAY":
            self.peer, self.open, self.ready = a, True, True
        elif c == "WRTE":
            self.got.append(data)
            self.d._send("OKAY", self.id, a)
        elif c == "CLSE":
            self.open = False
            return False
        return True

    def write(self, data):
        for i in range(0, len(data), self.d.max):
            self.ready = False
            self.d._send("WRTE", self.id, self.peer, data[i:i + self.d.max])
            while not self.ready:
                if not self._pump():
                    raise Fail("tv_dropped")

    def read(self, n):
        while len(self.rest) < n:
            if self.got:
                self.rest += self.got.pop(0)
            elif not self.open or not self._pump() and not self.got:
                raise Fail("tv_dropped")
        out, self.rest = self.rest[:n], self.rest[n:]
        return out

    def __iter__(self):
        while True:
            while self.got:
                yield self.got.pop(0)
            if not self.open:
                return
            self._pump()
