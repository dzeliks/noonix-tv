"""the few primitives the tvs need. pure python because a-shell and termux ship no crypto module."""
import base64, hashlib, re, secrets

# ---- der ----

def der(tag, *parts):
    body = b"".join(parts)
    n = len(body)
    if n < 128:
        return bytes([tag, n]) + body
    ln = n.to_bytes((n.bit_length() + 7) // 8, "big")
    return bytes([tag, 0x80 | len(ln)]) + ln + body


def seq(*p): return der(0x30, *p)
def octets(b): return der(4, b)
def bits(b): return der(3, b"\0" + b)
NULL = b"\x05\0"


def integer(n):
    return der(2, n.to_bytes(n.bit_length() // 8 + 1, "big"))


def oid(s):
    a = [int(x) for x in s.split(".")]
    out = bytearray([a[0] * 40 + a[1]])
    for v in a[2:]:
        chunk = [v & 127]
        while v > 127:
            v >>= 7
            chunk.append(v & 127 | 128)
        out += bytes(reversed(chunk))
    return der(6, bytes(out))


def tlv(b, i=0):
    """(tag, body, next offset)"""
    tag, n, j = b[i], b[i + 1], i + 2
    if n & 128:
        k = n & 127
        n = int.from_bytes(b[j:j + k], "big")
        j += k
    if j + n > len(b):
        raise ValueError("cut der")
    return tag, b[j:j + n], j + n


def children(b):
    out, i = [], 0
    while i < len(b):
        t, v, j = tlv(b, i)
        out.append((t, v, b[i:j]))
        i = j
    return out


def pem(name, data):
    s = base64.b64encode(data).decode()
    return "-----BEGIN %s-----\n%s\n-----END %s-----\n" % (name, "\n".join(s[i:i + 64] for i in range(0, len(s), 64)), name)


def unpem(text, name=None):
    """[(name, headers, der)]"""
    out = []
    for m in re.finditer(r"-----BEGIN ([A-Z0-9 ]+)-----\s*(.*?)-----END \1-----", text, re.S):
        head, body = {}, m.group(2)
        if ":" in body:
            h, _, body = body.replace("\r", "").partition("\n\n")
            head = dict(x.split(": ", 1) for x in h.split("\n") if ": " in x)
        if name is None or m.group(1) == name:
            out.append((m.group(1), head, base64.b64decode("".join(body.split()))))
    return out


# ---- aes ----

def _tables():
    exp, log, x = [0] * 512, [0] * 256, 1
    for i in range(255):
        exp[i] = exp[i + 255] = x
        log[x] = i
        x ^= (x << 1) ^ (0x11B if x & 128 else 0)
        x &= 255
    sbox = [0x63] * 256
    for i in range(1, 256):
        q = exp[255 - log[i]]
        sbox[i] = (q ^ (q << 1 | q >> 7) ^ (q << 2 | q >> 6) ^ (q << 3 | q >> 5) ^ (q << 4 | q >> 4)) & 255 ^ 0x63
    mul = lambda a, b: exp[log[a] + log[b]] if a and b else 0
    inv = [0] * 256
    for i, s in enumerate(sbox):
        inv[s] = i
    te = [mul(s, 2) << 24 | s << 16 | s << 8 | mul(s, 3) for s in sbox]
    td = [mul(s, 14) << 24 | mul(s, 9) << 16 | mul(s, 13) << 8 | mul(s, 11) for s in inv]
    rot = lambda t, n: [(v >> n | v << (32 - n)) & 0xFFFFFFFF for v in t]
    return sbox, inv, [te, rot(te, 8), rot(te, 16), rot(te, 24)], [td, rot(td, 8), rot(td, 16), rot(td, 24)]


SBOX, INV, TE, TD = _tables()


class AES:
    def __init__(self, key):
        nk, w = len(key) // 4, []
        for i in range(nk):
            w.append(int.from_bytes(key[4 * i:4 * i + 4], "big"))
        self.rounds, rcon = nk + 6, 1
        sub = lambda v: SBOX[v >> 24] << 24 | SBOX[v >> 16 & 255] << 16 | SBOX[v >> 8 & 255] << 8 | SBOX[v & 255]
        for i in range(nk, 4 * (self.rounds + 1)):
            t = w[-1]
            if i % nk == 0:
                t = sub((t << 8 | t >> 24) & 0xFFFFFFFF) ^ rcon << 24
                rcon = rcon << 1 ^ (0x11B if rcon & 128 else 0)
            elif nk > 6 and i % nk == 4:
                t = sub(t)
            w.append(w[i - nk] ^ t)
        self.ek = w
        self.dk = None

    def encrypt_words(self, a, b, c, d):
        w, i = self.ek, 4
        t0, t1, t2, t3 = TE
        a ^= w[0]; b ^= w[1]; c ^= w[2]; d ^= w[3]
        for _ in range(self.rounds - 1):
            a, b, c, d = (
                t0[a >> 24] ^ t1[b >> 16 & 255] ^ t2[c >> 8 & 255] ^ t3[d & 255] ^ w[i],
                t0[b >> 24] ^ t1[c >> 16 & 255] ^ t2[d >> 8 & 255] ^ t3[a & 255] ^ w[i + 1],
                t0[c >> 24] ^ t1[d >> 16 & 255] ^ t2[a >> 8 & 255] ^ t3[b & 255] ^ w[i + 2],
                t0[d >> 24] ^ t1[a >> 16 & 255] ^ t2[b >> 8 & 255] ^ t3[c & 255] ^ w[i + 3])
            i += 4
        s = SBOX
        return (s[a >> 24] << 96 + 24 | s[b >> 16 & 255] << 96 + 16 | s[c >> 8 & 255] << 96 + 8 | s[d & 255] << 96
                | s[b >> 24] << 64 + 24 | s[c >> 16 & 255] << 64 + 16 | s[d >> 8 & 255] << 64 + 8 | s[a & 255] << 64
                | s[c >> 24] << 32 + 24 | s[d >> 16 & 255] << 32 + 16 | s[a >> 8 & 255] << 32 + 8 | s[b & 255] << 32
                | s[d >> 24] << 24 | s[a >> 16 & 255] << 16 | s[b >> 8 & 255] << 8 | s[c & 255]
                ) ^ (w[i] << 96 | w[i + 1] << 64 | w[i + 2] << 32 | w[i + 3])

    def decrypt_block(self, block):
        if self.dk is None:
            w, n = self.ek, self.rounds
            self.dk = []
            for r in range(n, -1, -1):
                for v in w[4 * r:4 * r + 4]:
                    if 0 < r < n:
                        v = TD[0][SBOX[v >> 24]] ^ TD[1][SBOX[v >> 16 & 255]] ^ TD[2][SBOX[v >> 8 & 255]] ^ TD[3][SBOX[v & 255]]
                    self.dk.append(v)
        w, i = self.dk, 4
        s = [int.from_bytes(block[4 * k:4 * k + 4], "big") ^ w[k] for k in range(4)]
        for _ in range(self.rounds - 1):
            s = [TD[0][s[k] >> 24] ^ TD[1][s[k - 1] >> 16 & 255] ^ TD[2][s[k - 2] >> 8 & 255] ^ TD[3][s[k - 3] & 255] ^ w[i + k] for k in range(4)]
            i += 4
        return b"".join(((INV[s[k] >> 24] << 24 | INV[s[k - 1] >> 16 & 255] << 16 | INV[s[k - 2] >> 8 & 255] << 8 | INV[s[k - 3] & 255]) ^ w[i + k]).to_bytes(4, "big") for k in range(4))


class CTR:
    """aes-ctr stream, keeps its place between calls"""
    def __init__(self, key, iv):
        self.aes, self.n, self.left = AES(key), int.from_bytes(iv, "big"), b""

    def __call__(self, data):
        need = len(data) - len(self.left)
        if need > 0:
            out, n, enc = [self.left], self.n, self.aes.encrypt_words
            for _ in range((need + 15) // 16):
                out.append(enc(n >> 96, n >> 64 & 0xFFFFFFFF, n >> 32 & 0xFFFFFFFF, n & 0xFFFFFFFF).to_bytes(16, "big"))
                n = (n + 1) & ((1 << 128) - 1)
            self.n, self.left = n, b"".join(out)
        k, self.left = self.left[:len(data)], self.left[len(data):]
        return (int.from_bytes(data, "big") ^ int.from_bytes(k, "big")).to_bytes(len(data), "big")


def unpad(data, size):
    n = data[-1] if data else 0
    if not 0 < n <= size or data[-n:] != bytes([n]) * n:
        raise ValueError("wrong password")
    return data[:-n]


def cbc_decrypt(block, size, iv, data):
    if len(data) % size or not data:
        raise ValueError("bad length")
    out = []
    for i in range(0, len(data), size):
        c = data[i:i + size]
        out.append(bytes(x ^ y for x, y in zip(block(c), iv)))
        iv = c
    return unpad(b"".join(out), size)


# ---- 3des, only to open samsung's own sdk key file and old lg keys ----

def _t(s): return [int(x) for x in s.split()]
IP = _t("58 50 42 34 26 18 10 2 60 52 44 36 28 20 12 4 62 54 46 38 30 22 14 6 64 56 48 40 32 24 16 8 57 49 41 33 25 17 9 1 59 51 43 35 27 19 11 3 61 53 45 37 29 21 13 5 63 55 47 39 31 23 15 7")
FP = [IP.index(i) + 1 for i in range(1, 65)]
EX = _t("32 1 2 3 4 5 4 5 6 7 8 9 8 9 10 11 12 13 12 13 14 15 16 17 16 17 18 19 20 21 20 21 22 23 24 25 24 25 26 27 28 29 28 29 30 31 32 1")
PB = _t("16 7 20 21 29 12 28 17 1 15 23 26 5 18 31 10 2 8 24 14 32 27 3 9 19 13 30 6 22 11 4 25")
PC1 = _t("57 49 41 33 25 17 9 1 58 50 42 34 26 18 10 2 59 51 43 35 27 19 11 3 60 52 44 36 63 55 47 39 31 23 15 7 62 54 46 38 30 22 14 6 61 53 45 37 29 21 13 5 28 20 12 4")
PC2 = _t("14 17 11 24 1 5 3 28 15 6 21 10 23 19 12 4 26 8 16 7 27 20 13 2 41 52 31 37 47 55 30 40 51 45 33 48 44 49 39 56 34 53 46 42 50 36 29 32")
SB = [bytes.fromhex(x) for x in (
    "0e040d01020f0b08030a060c05090007000f07040e020d010a060c0b0905030804010e080d06020b0f0c0907030a05000f0c080204090107050b030e0a00060d",
    "0f01080e060b03040907020d0c00050a030d04070f02080e0c00010a06090b05000e070b0a040d0105080c060903020f0d080a01030f04020b06070c00050e09",
    "0a00090e06030f05010d0c070b0402080d0700090304060a0208050e0c0b0f010d060409080f03000b01020c050a0e07010a0d0006090807040f0e030b05020c",
    "070d0e030006090a010208050b0c040f0d080b05060f00030407020c010a0e090a0609000c0b070d0f01030e05020804030f00060a010d080904050b0c07020e",
    "020c0401070a0b060805030f0d000e090e0b020c04070d0105000f0a030908060402010b0a0d07080f090c050603000e0b080c07010e020d060f00090a040503",
    "0c010a0f09020608000d03040e07050b0a0f0402070c090506010d0e000b0308090e0f0502080c030700040a010d0b060403020c09050f0a0b0e01070600080d",
    "040b020e0f00080d030c0907050a06010d000b070409010a0e03050c020f080601040b0d0c03070e0a0f060800050902060b0d0801040a070905000f0e02030c",
    "0d020804060f0b010a09030e05000c07010f0d080a0307040c05060b000e0902070b0401090c0e0200060a0d0f03050802010e07040a080d0f0c09000305060b")]


def _perm(v, n, table):
    r = 0
    for p in table:
        r = r << 1 | v >> (n - p) & 1
    return r


def _des_keys(key):
    k, out = _perm(int.from_bytes(key, "big"), 64, PC1), []
    c, d = k >> 28, k & 0xFFFFFFF
    for s in (1, 1, 2, 2, 2, 2, 2, 2, 1, 2, 2, 2, 2, 2, 2, 1):
        c, d = [(x << s | x >> (28 - s)) & 0xFFFFFFF for x in (c, d)]
        out.append(_perm(c << 28 | d, 56, PC2))
    return out


def _des(v, keys):
    v = _perm(v, 64, IP)
    l, r = v >> 32, v & 0xFFFFFFFF
    for k in keys:
        x, f = _perm(r, 32, EX) ^ k, 0
        for i in range(8):
            b = x >> (42 - 6 * i) & 63
            f = f << 4 | SB[i][(b & 32 | (b & 1) << 4) | b >> 1 & 15]
        l, r = r, l ^ _perm(f, 32, PB)
    return _perm(r << 32 | l, 64, FP)


def des3_block(key):
    a, b, c = (_des_keys(key[i:i + 8]) for i in (0, 8, 16))
    return lambda block: _des(_des(_des(int.from_bytes(block, "big"), c[::-1]), b), a[::-1]).to_bytes(8, "big")


def p12_kdf(password, salt, rounds, kind, size):
    pw = (password + "\0").encode("utf-16-be")
    fill = lambda s: (s * (64 // len(s) + 1 + len(s) // 64))[:64 * ((len(s) + 63) // 64)]
    i_, out = bytearray(fill(salt) + fill(pw)), b""
    while len(out) < size:
        a = bytes([kind]) * 64 + bytes(i_)
        for _ in range(rounds):
            a = hashlib.sha1(a).digest()
        out += a
        b = int.from_bytes((a * 4)[:64], "big") + 1
        for j in range(0, len(i_), 64):
            i_[j:j + 64] = ((int.from_bytes(i_[j:j + 64], "big") + b) % (1 << 512)).to_bytes(64, "big")
    return out[:size]


def p12_key(data, password):
    """the rsa key of a pkcs12 file (3des shrouded bag); its certs come as plain files next to it"""
    pbe = oid("1.2.840.113549.1.12.1.3")
    def walk(b):
        try:
            items = children(b)
        except (ValueError, IndexError):
            return None
        if len(items) == 2 and items[0][1].startswith(pbe) and items[1][0] == 4:
            salt, rounds = [x[1] for x in children(children(items[0][1])[1][1])]
            rounds = int.from_bytes(rounds, "big")
            key, iv = p12_kdf(password, salt, rounds, 1, 24), p12_kdf(password, salt, rounds, 2, 8)
            return cbc_decrypt(des3_block(key), 8, iv, items[1][1])
        for t, v, _ in items:
            if t & 0x20 or t == 4:
                r = walk(v)
                if r:
                    return r
    found = walk(data)
    if not found:
        raise ValueError("no key in p12")
    return RSA.from_der(found)


# ---- rsa ----

HASHES = {"sha1": "1.3.14.3.2.26", "sha256": "2.16.840.1.101.3.4.2.1", "sha512": "2.16.840.1.101.3.4.2.3"}
RSA_OID = seq(oid("1.2.840.113549.1.1.1"), NULL)
SHA512_RSA = seq(oid("1.2.840.113549.1.1.13"), NULL)
_small = [p for p in range(3, 2000, 2) if all(p % q for q in range(3, int(p ** .5) + 1, 2))]


def _prime(size):
    while True:
        n = secrets.randbits(size) | 3 << (size - 2) | 1
        if n % 65537 == 1 or not all(n % p for p in _small):
            continue
        d, s = n - 1, 0
        while not d & 1:
            d, s = d >> 1, s + 1
        for _ in range(12):
            x = pow(secrets.randbelow(n - 3) + 2, d, n)
            if x in (1, n - 1):
                continue
            for _ in range(s - 1):
                x = x * x % n
                if x == n - 1:
                    break
            else:
                break
        else:
            return n


class RSA:
    def __init__(self, n, e, d, p, q):
        self.n, self.e, self.d, self.p, self.q = n, e, d, p, q

    @classmethod
    def generate(cls, size=2048):
        while True:
            p, q = _prime(size // 2), _prime(size // 2)
            if p != q and (p * q).bit_length() == size:
                return cls(p * q, 65537, pow(65537, -1, (p - 1) * (q - 1)), p, q)

    @classmethod
    def from_der(cls, data):
        items = children(tlv(data)[1])
        if len(items) > 1 and items[1][0] == 0x30:  # pkcs8
            items = children(tlv(items[2][1])[1])
        v = [int.from_bytes(x[1], "big") for x in items[1:6]]
        return cls(*v)

    @classmethod
    def from_pem(cls, text, password=""):
        found = [x for x in unpem(text) if x[0] in ("RSA PRIVATE KEY", "PRIVATE KEY")]
        if not found:
            raise ValueError("not a key")
        _, head, data = found[0]
        if "DEK-Info" in head:
            algo, iv = head["DEK-Info"].split(",")
            iv, key, d = bytes.fromhex(iv.strip()), b"", b""
            size = {"AES-128-CBC": 16, "AES-192-CBC": 24, "AES-256-CBC": 32, "DES-EDE3-CBC": 24}[algo.strip()]
            while len(key) < size:
                d = hashlib.md5(d + password.encode() + iv[:8]).digest()
                key += d
            key = key[:size]
            data = cbc_decrypt(des3_block(key), 8, iv, data) if algo.startswith("DES") else cbc_decrypt(AES(key).decrypt_block, 16, iv, data)
        try:
            k = cls.from_der(data)
        except (ValueError, IndexError):
            raise ValueError("wrong password")
        if k.p * k.q != k.n:
            raise ValueError("wrong password")
        return k

    def to_pem(self):
        inv = pow(self.q, -1, self.p)
        return pem("RSA PRIVATE KEY", seq(*map(integer, (0, self.n, self.e, self.d, self.p, self.q, self.d % (self.p - 1), self.d % (self.q - 1), inv))))

    def spki(self):
        return seq(RSA_OID, bits(seq(integer(self.n), integer(self.e))))

    def sign(self, data, name="sha512"):
        size = (self.n.bit_length() + 7) // 8
        t = seq(seq(oid(HASHES[name]), NULL), octets(hashlib.new(name, data).digest()))
        m = int.from_bytes(b"\0\1" + b"\xff" * (size - len(t) - 3) + b"\0" + t, "big")
        a, b = pow(m, self.d % (self.p - 1), self.p), pow(m, self.d % (self.q - 1), self.q)
        s = b + self.q * ((a - b) * pow(self.q, -1, self.p) % self.p)
        return s.to_bytes(size, "big")


# ---- certificates ----

NAMES = {"C": "2.5.4.6", "O": "2.5.4.10", "OU": "2.5.4.11", "CN": "2.5.4.3", "E": "1.2.840.113549.1.9.1"}


def name(*pairs):
    kind = lambda k: 0x13 if k == "C" else 0x16 if k == "E" else 0x0C
    return seq(*(der(0x31, seq(oid(NAMES[k]), der(kind(k), v.encode()))) for k, v in pairs))


def signed(body, key):
    return seq(body, SHA512_RSA, bits(key.sign(body)))


def csr(key, subject, uris=()):
    attrs = b""
    if uris:
        san = seq(oid("2.5.29.17"), octets(seq(*(der(0x86, u.encode()) for u in uris))))
        attrs = seq(oid("1.2.840.113549.1.9.14"), der(0x31, seq(san)))
    return pem("CERTIFICATE REQUEST", signed(seq(integer(0), name(*subject), key.spki(), der(0xA0, attrs)), key))


def cert_parts(cert):
    """subject, not before, not after"""
    items = children(tlv(tlv(cert)[1])[1])
    if items[0][0] == 0xA0:
        items = items[1:]
    when = [(b"" if t == 0x18 else b"20" if v[:2] < b"50" else b"19") + v for t, v, _ in children(items[3][1])]
    return items[4][2], when[0].decode(), when[1].decode()


# ---- key agreement ----

def x25519(k, u):
    p = 2 ** 255 - 19
    k = int.from_bytes(k, "little") & ~7 & ~(128 << 248) | 64 << 248
    x1 = int.from_bytes(u, "little") & (1 << 255) - 1
    x2, z2, x3, z3, swap = 1, 0, x1, 1, 0
    for t in range(254, -1, -1):
        b = k >> t & 1
        if swap ^ b:
            x2, x3, z2, z3 = x3, x2, z3, z2
        swap = b
        a, b_ = x2 + z2, x2 - z2
        aa, bb = a * a % p, b_ * b_ % p
        e, da, cb = aa - bb, (x3 - z3) * a % p, (x3 + z3) * b_ % p
        x3, z3 = (da + cb) ** 2 % p, x1 * (da - cb) ** 2 % p
        x2, z2 = aa * bb % p, e * (aa + 121665 * e) % p
    if swap:
        x2, z2 = x3, z3
    return (x2 * pow(z2, p - 2, p) % p).to_bytes(32, "little")
