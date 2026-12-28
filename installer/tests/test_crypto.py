"""checks crypto.py against the openssl command. run: python3 -m unittest discover -s tests"""
import hashlib, os, secrets, subprocess, sys, tempfile, unittest
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from noonix_installer import crypto as c


def ossl(*a, data=None):
    r = subprocess.run(["openssl", *a], input=data, capture_output=True)
    if r.returncode:
        raise AssertionError(r.stderr.decode())
    return r.stdout


class Crypto(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.dir = tempfile.TemporaryDirectory()
        cls.key = c.RSA.generate()
        cls.k = cls.path("k.pem", cls.key.to_pem())

    @classmethod
    def tearDownClass(cls): cls.dir.cleanup()

    @classmethod
    def path(cls, name, data=b""):
        p = os.path.join(cls.dir.name, name)
        with open(p, "wb") as f:
            f.write(data.encode() if isinstance(data, str) else data)
        return p

    def test_ctr(self):
        for size in (16, 24, 32):
            k, iv, d = os.urandom(size), b"\xff" * 15 + b"\xfe", os.urandom(1000)
            s = c.CTR(k, iv)
            mine = s(d[:7]) + s(d[7:16]) + s(d[16:500]) + s(d[500:])
            self.assertEqual(mine, ossl("enc", "-aes-%d-ctr" % (size * 8), "-K", k.hex(), "-iv", iv.hex(), data=d))

    def test_cbc_and_3des(self):
        for n in (1, 16, 333):
            d, k, iv = os.urandom(n), os.urandom(16), os.urandom(16)
            self.assertEqual(d, c.cbc_decrypt(c.AES(k).decrypt_block, 16, iv, ossl("enc", "-aes-128-cbc", "-K", k.hex(), "-iv", iv.hex(), data=d)))
            k, iv = os.urandom(24), os.urandom(8)
            self.assertEqual(d, c.cbc_decrypt(c.des3_block(k), 8, iv, ossl("enc", "-des-ede3-cbc", "-K", k.hex(), "-iv", iv.hex(), data=d)))

    def test_key_and_signatures(self):
        self.assertIn(b"RSA key ok", ossl("rsa", "-in", self.k, "-check", "-noout"))
        pub = self.path("p.pem", ossl("rsa", "-in", self.k, "-pubout"))
        for h in ("sha1", "sha256", "sha512"):
            sig = self.path("s", self.key.sign(b"hello", h))
            ossl("dgst", "-" + h, "-verify", pub, "-signature", sig, self.path("m", b"hello"))

    def test_encrypted_pem(self):
        for algo in ("-aes128", "-aes256", "-des3"):
            t = ossl("rsa", "-in", self.k, algo, "-traditional", "-passout", "pass:A1B2C3").decode()
            self.assertEqual(c.RSA.from_pem(t, "A1B2C3").d, self.key.d)
            for wrong in ("a1b2c3", "", "ZZZZZZ"):
                with self.assertRaises(ValueError):
                    c.RSA.from_pem(t, wrong)

    def test_p12(self):
        cert = self.path("c.pem", ossl("req", "-x509", "-key", self.k, "-subj", "/CN=x", "-days", "2"))
        p = ossl("pkcs12", "-export", "-legacy", "-inkey", self.k, "-in", cert, "-passout", "pass:secret")
        self.assertEqual(c.p12_key(p, "secret").d, self.key.d)
        self.assertEqual(c.cert_parts(c.unpem(open(cert).read())[0][2])[0], c.name(("CN", "x")))

    def test_csr(self):
        t = c.csr(self.key, [("CN", "TizenSDK"), ("E", "a@example.com")], ["URN:tizen:packageid=", "URN:tizen:deviceid=ABC"])
        p = self.path("r.csr", t)
        out = ossl("req", "-in", p, "-verify", "-noout", "-text").decode()
        for s in ("CN=TizenSDK", "a@example.com", "URI:URN:tizen:packageid=, URI:URN:tizen:deviceid=ABC", "sha512WithRSAEncryption"):
            self.assertIn(s, out)

    def test_x25519(self):
        h = bytes.fromhex
        self.assertEqual(c.x25519(h("a546e36bf0527c9d3b16154b82465edd62144c0ac1fc5a18506a2244ba449ac4"), h("e6db6867583030db3594c1a424b15f7c726624ec26b3353b10a903a6d0ab1c4c")),
                         h("c3da55379de9c6908e94ea4df28d084f32eccf03491c71f754b4075577a28552"))


if __name__ == "__main__":
    unittest.main()
