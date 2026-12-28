"""a small ssh client for lg's developer mode: key login, run a command, feed its stdin"""
import hashlib, hmac, os, secrets, socket, struct
from . import crypto as c
from .base import Fail

_g14 = int("FFFFFFFFFFFFFFFFC90FDAA22168C234C4C6628B80DC1CD129024E088A67CC74020BBEA63B139B22514A08798E3404DDEF9519B3CD3A431B302B0A6DF25F14374FE1356D6D51C245E485B576625E7EC6F44C42E9A637ED6B0BFF5CB6F406B7EDEE386BFB5A899FA5AE9F24117C4B1FE649286651ECE45B3DC2007CB8A163BF0598DA48361C55D39A69163FA8FD24CF5F83655D23DCA3AD961C62F356208552BB9ED529077096966D670C354E4ABC9804F1746C08CA18217C32905E462E36CE3BE39E772C180E86039B2783A2EC07A28FB5C55DF06F4C52C9DE2BCBF6955817183995497CEA956AE515D2261898FA051015728E5A8AACAA68FFFFFFFFFFFFFFFF", 16)
_g1 = int("FFFFFFFFFFFFFFFFC90FDAA22168C234C4C6628B80DC1CD129024E088A67CC74020BBEA63B139B22514A08798E3404DDEF9519B3CD3A431B302B0A6DF25F14374FE1356D6D51C245E485B576625E7EC6F44C42E9A637ED6B0BFF5CB6F406B7EDEE386BFB5A899FA5AE9F24117C4B1FE649286651ECE65381FFFFFFFFFFFFFFFF", 16)
KEX = {"curve25519-sha256": ("sha256", None), "curve25519-sha256@libssh.org": ("sha256", None), "diffie-hellman-group14-sha256": ("sha256", _g14),
       "diffie-hellman-group-exchange-sha256": ("sha256", 0), "diffie-hellman-group14-sha1": ("sha1", _g14), "diffie-hellman-group-exchange-sha1": ("sha1", 0), "diffie-hellman-group1-sha1": ("sha1", _g1)}
CIPHERS = {"aes128-ctr": 16, "aes256-ctr": 32, "aes192-ctr": 24}
MACS = {"hmac-sha2-256": "sha256", "hmac-sha1": "sha1", "hmac-sha2-512": "sha512"}
HOSTKEYS = ["rsa-sha2-256", "rsa-sha2-512", "ssh-rsa", "ssh-ed25519", "ecdsa-sha2-nistp256", "ecdsa-sha2-nistp384", "ecdsa-sha2-nistp521", "ssh-dss"]


def s(b):
    b = b.encode() if isinstance(b, str) else b
    return struct.pack(">I", len(b)) + b


def mpint(n): return s(n.to_bytes(n.bit_length() // 8 + 1, "big") if n else b"")


class Reader:
    def __init__(self, b): self.b, self.i = b, 0
    def u32(self):
        self.i += 4
        return struct.unpack(">I", self.b[self.i - 4:self.i])[0]
    def s(self):
        n = self.u32()
        self.i += n
        return self.b[self.i - n:self.i]
    def names(self): return self.s().decode().split(",")


class Ssh:
    def __init__(self, ip, port, user, key, timeout=15):
        self.buf, self.tx, self.rx, self.nout, self.nin, self.chan = bytearray(), None, None, 0, 0, 0
        self.sid, self.algs = None, {}
        try:
            self.k = socket.create_connection((ip, port), timeout)
            self.k.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        except OSError:
            raise Fail("lg_closed", ip=ip)
        try:
            self._hello()
            self._kex(self._expect(20))
            self._login(user, key)
        except (OSError, struct.error, IndexError):
            self.close()
            raise Fail("lg_link")
        except Fail:
            self.close()
            raise

    def close(self):
        try:
            self.k.close()
        except OSError:
            pass

    def __enter__(self): return self
    def __exit__(self, *a): self.close()

    # packets
    def _fill(self, n):
        while len(self.buf) < n:
            b = self.k.recv(65536)
            if not b:
                raise OSError("closed")
            self.buf += b

    def _take(self, n):
        self._fill(n)
        out = bytes(self.buf[:n])
        del self.buf[:n]
        return out

    def _hello(self):
        self.vc = b"SSH-2.0-noonix"
        self.k.sendall(self.vc + b"\r\n")
        for _ in range(30):
            while b"\n" not in self.buf:
                self._fill(len(self.buf) + 1)
            line = self._take(self.buf.index(b"\n") + 1).rstrip(b"\r\n")
            if line.startswith(b"SSH-"):
                self.vs = line
                return
        raise OSError("not ssh")

    def _send(self, data):
        size = 16 if self.tx else 8
        pad = size - (len(data) + 5) % size
        pad += size if pad < 4 else 0
        p = struct.pack(">IB", len(data) + pad + 1, pad) + data + os.urandom(pad)
        if self.tx:
            enc, mkey, h = self.tx
            p = enc(p) + hmac.new(mkey, struct.pack(">I", self.nout) + p, h).digest()
        self.nout = self.nout + 1 & 0xFFFFFFFF
        self.k.sendall(p)

    def _recv(self):
        """next message that means something; key changes are handled on the way"""
        while True:
            if self.rx:
                dec, mkey, h = self.rx
                head = dec(self._take(16))
                n = struct.unpack(">I", head[:4])[0]
                if not 12 <= n <= 1 << 18:
                    raise OSError("bad packet")
                p = head + dec(self._take(n + 4 - 16))
                if not hmac.compare_digest(self._take(hashlib.new(h).digest_size), hmac.new(mkey, struct.pack(">I", self.nin) + p, h).digest()):
                    raise OSError("bad mac")
            else:
                n = struct.unpack(">I", self._take(4))[0]
                if n > 1 << 18:
                    raise OSError("bad packet")
                p = bytes(4) + self._take(n)
            self.nin = self.nin + 1 & 0xFFFFFFFF
            data = p[5:len(p) - p[4]]
            if data[0] == 1:
                raise OSError("disconnected")
            if data[0] == 20 and self.sid:
                self._kex(data)
            elif data[0] not in (2, 3, 4, 7):
                return data

    def _expect(self, *kinds):
        while True:
            d = self._recv()
            if d[0] in kinds:
                return d
            if d[0] == 80:  # keepalive questions
                r = Reader(d[1:])
                r.s()
                if d[1 + r.i]:
                    self._send(b"\x52")

    # keys
    def _kex(self, theirs):
        mine = b"\x14" + os.urandom(16) + b"".join(s(",".join(x)) for x in (KEX, HOSTKEYS, CIPHERS, CIPHERS, MACS, MACS, ["none"], ["none"], [], [])) + bytes(5)
        self._send(mine)
        r = Reader(theirs[17:])
        lists = [r.names() for _ in range(6)]
        pick = []
        for want, have in zip((KEX, HOSTKEYS, CIPHERS, CIPHERS, MACS, MACS), lists):
            hit = [x for x in want if x in have]
            if not hit:
                raise Fail("lg_link")
            pick.append(hit[0])
        self.algs = dict(zip(("kex", "hostkey", "out", "in", "macout", "macin"), pick))
        h, p = KEX[pick[0]]
        H = lambda *x: hashlib.new(h, b"".join(x)).digest()
        start = [s(self.vc), s(self.vs), s(mine), s(theirs)]
        if p is None:
            x = os.urandom(32)
            e = c.x25519(x, b"\x09" + bytes(31))
            self._send(b"\x1e" + s(e))
            r = Reader(self._expect(31)[1:])
            host, f = r.s(), r.s()
            shared = mpint(int.from_bytes(c.x25519(x, f), "big"))
            start += [s(host), s(e), s(f), shared]
        else:
            extra, g, first, second = b"", 2, 30, 31
            if p == 0:
                extra = struct.pack(">III", 1024, 2048, 4096)
                self._send(b"\x22" + extra)
                r = Reader(self._expect(31)[1:])
                p, g = int.from_bytes(r.s(), "big"), int.from_bytes(r.s(), "big")
                if p.bit_length() < 1024:
                    raise Fail("lg_link")
                extra, first, second = extra + mpint(p) + mpint(g), 32, 33
            x = secrets.randbits(512)
            e = pow(g, x, p)
            self._send(bytes([first]) + mpint(e))
            r = Reader(self._expect(second)[1:])
            host, f = r.s(), int.from_bytes(r.s(), "big")
            if not 1 < f < p - 1:
                raise Fail("lg_link")
            shared = mpint(pow(f, x, p))
            start += [s(host), extra, mpint(e), mpint(f), shared]
        # the tv's own key is not checked: it is made on the tv and nobody can know it beforehand
        digest = H(*start)
        self.sid = self.sid or digest

        def derive(letter, size):
            out = H(shared, digest, letter, self.sid)
            while len(out) < size:
                out += H(shared, digest, out)
            return out[:size]
        self._send(b"\x15")
        mo, mi = MACS[pick[4]], MACS[pick[5]]
        self.tx = c.CTR(derive(b"C", CIPHERS[pick[2]]), derive(b"A", 16)), derive(b"E", hashlib.new(mo).digest_size), mo
        self._expect(21)
        self.rx = c.CTR(derive(b"D", CIPHERS[pick[3]]), derive(b"B", 16)), derive(b"F", hashlib.new(mi).digest_size), mi

    def _login(self, user, key):
        self._send(b"\x05" + s("ssh-userauth"))
        self._expect(6)
        blob = s("ssh-rsa") + mpint(key.e) + mpint(key.n)
        modern = self.algs["hostkey"].startswith("rsa-sha2")
        for alg, h in (("rsa-sha2-256", "sha256"), ("ssh-rsa", "sha1")) if modern else (("ssh-rsa", "sha1"), ("rsa-sha2-256", "sha256")):
            body = b"\x32" + s(user) + s("ssh-connection") + s("publickey") + b"\1" + s(alg) + s(blob)
            self._send(body + s(s(alg) + s(key.sign(s(self.sid) + body, h))))
            if self._expect(51, 52)[0] == 52:
                return
        raise Fail("lg_login")

    # commands
    def run(self, command, stdin=None, timeout=60, progress=None, line=None):
        """(exit code, output). line(text) sees output as it comes and may return true to stop"""
        self.chan += 1
        me = self.chan
        old = self.k.gettimeout()
        self.k.settimeout(timeout)
        try:
            self._send(b"\x5a" + s("session") + struct.pack(">III", me, 1 << 21, 32768))
            d = self._expect(91, 92)
            if d[0] == 92:
                raise Fail("tv_refused", what="ssh")
            r = Reader(d[1:])
            r.u32()
            peer, window, most = r.u32(), r.u32(), r.u32()
            self._send(b"\x62" + struct.pack(">I", peer) + s("exec") + b"\1" + s(command))
            todo, sent, out, rest, code, used = memoryview(stdin or b""), 0, bytearray(), b"", None, 0
            ok, eof = False, stdin is None
            while True:
                while ok and sent < len(todo) and window > 0:
                    n = min(most, window, len(todo) - sent, 32000)
                    self._send(b"\x5e" + struct.pack(">I", peer) + s(bytes(todo[sent:sent + n])))
                    sent, window = sent + n, window - n
                    if progress:
                        progress(sent / len(todo))
                if ok and not eof and sent == len(todo):
                    self._send(b"\x60" + struct.pack(">I", peer))
                    eof = True
                d = self._expect(93, 94, 95, 96, 97, 98, 99, 100)
                r = Reader(d[1:])
                if r.u32() != me:  # tail of a command that was stopped early
                    continue
                if d[0] == 93:
                    window += r.u32()
                elif d[0] == 99:
                    ok = True
                elif d[0] == 100:
                    raise Fail("tv_refused", what="ssh")
                elif d[0] in (94, 95):
                    if d[0] == 95:
                        r.u32()
                    b = r.s()
                    out += b
                    used += len(b)
                    if used > 1 << 20:
                        self._send(b"\x5d" + struct.pack(">II", peer, used))
                        used = 0
                    if line:
                        *full, rest = (rest + b).split(b"\n")
                        if any([line(x.decode("utf-8", "replace")) for x in full]):
                            self._send(b"\x61" + struct.pack(">I", peer))
                            return 0, out.decode("utf-8", "replace")
                elif d[0] == 98:
                    if r.s() == b"exit-status":
                        r.i += 1
                        code = r.u32()
                elif d[0] == 97:
                    self._send(b"\x61" + struct.pack(">I", peer))
                    return code, out.decode("utf-8", "replace")
        except socket.timeout:
            raise Fail("tv_slow")
        except (OSError, struct.error, IndexError):
            raise Fail("tv_dropped")
        finally:
            try:
                self.k.settimeout(old)
            except OSError:
                pass
