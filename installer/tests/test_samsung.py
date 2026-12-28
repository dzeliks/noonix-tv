"""the samsung account path against a stand-in for samsung's certificate server"""
import io, os, subprocess, sys, tempfile, threading, unittest, urllib.request, zipfile
from unittest import mock
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from noonix_installer import base, crypto as c, samsung, signin, wgt

DUID = "ABCDEFGHJKLMN"
TOKEN = {"token": "tok", "user": "u1", "email": "a@example.com"}
CA = c.RSA.generate(1024)


def fake_ca(url, data=None, headers=None, **kw):
    """checks the request with openssl like the real one would, then signs it"""
    fake_ca.calls.append(url.rsplit("/apis/", 1)[1])
    assert b"tok" in data and b"u1" in data and b'name="platform"\r\n\r\nVD' in data
    csr = data[data.index(b"-----BEGIN"):data.index(b"-----END CERTIFICATE REQUEST-----") + 33]
    text = subprocess.run(["openssl", "req", "-verify", "-noout", "-text"], input=csr, capture_output=True, check=True).stdout.decode()
    if "distributors" in url:
        assert "URN:tizen:deviceid=" + DUID in text and b'name="privilege_level"\r\n\r\npublic' in data
        if "/v1/" in url:
            return b"<profile/>"
    info = c.children(c.tlv(c.tlv(c.unpem(csr.decode())[0][2])[1])[1])
    when = c.seq(c.der(0x17, b"250101000000Z"), c.der(0x17, b"350101000000Z"))
    body = c.seq(c.der(0xA0, c.integer(2)), c.integer(7), c.SHA512_RSA, c.name(("CN", "ca")), when, info[1][2], info[2][2])
    return c.pem("CERTIFICATE", c.signed(body, CA)).encode()


class Samsung(unittest.TestCase):
    def setUp(self):
        d = tempfile.TemporaryDirectory()
        self.addCleanup(d.cleanup)
        base._home, fake_ca.calls = d.name, []
        self.addCleanup(setattr, base, "_home", None)
        p = mock.patch.object(samsung, "http", fake_ca)
        p.start()
        self.addCleanup(p.stop)

    def test_certificates_are_made_once(self):
        with self.assertRaises(base.Fail) as e:
            samsung.account_identity(DUID)
        self.assertEqual(e.exception.key, "need_signin")
        a, d = samsung.account_identity(DUID, TOKEN)
        self.assertEqual(fake_ca.calls, ["v3/authors", "v3/distributors"])
        again, _ = samsung.account_identity(DUID)  # no token, no new calls
        self.assertEqual((again[0].n, len(fake_ca.calls)), (a[0].n, 2))
        samsung.account_identity(DUID, TOKEN, old=True)
        self.assertEqual(fake_ca.calls[2:], ["v3/distributors", "v1/distributors"])
        self.assertEqual(samsung.profile(DUID), b"<profile/>")
        for x in os.listdir(os.path.join(base.home(), "samsung")):
            self.assertEqual(os.stat(os.path.join(base.home(), "samsung", x)).st_mode & 0o77, 0)

    def test_signed_package_verifies(self):
        a, d = samsung.account_identity(DUID, TOKEN)
        b = io.BytesIO()
        with zipfile.ZipFile(b, "w") as z:
            z.writestr("config.xml", "<widget/>")
            z.writestr("a b/č.js", "1")
        z = zipfile.ZipFile(io.BytesIO(wgt.sign(b.getvalue(), a, d)))
        for name, (key, _) in (("author-signature.xml", a), ("signature1.xml", d)):
            x = z.read(name).decode()
            self.assertIn('URI="a%20b%2F%C4%8D.js"', x)
            info = x[x.index("<SignedInfo>"):x.index("</SignedInfo>") + 13].replace("<SignedInfo>", '<SignedInfo xmlns="http://www.w3.org/2000/09/xmldsig#">')
            value = "".join(x[x.index("<SignatureValue>") + 16:x.index("</SignatureValue>")].split())
            import base64
            self.assertEqual(base64.b64decode(value), key.sign(info.encode()))
        self.assertIn("author-signature.xml", z.read("signature1.xml").decode())

    def test_tokens(self):
        want = {"token": "T", "user": "U", "email": "e@x"}
        j = '{"access_token":"T","userId":"U","inputEmailID":"e@x"}'
        for t in (j, "text around %s here" % j, "?state=1&code=" + urllib.parse.quote(j), "?access_token=T&userId=U&email=e%40x", j.replace(",", ",\n ")):
            self.assertEqual(samsung.read_token(t), want)
        for t in ("", "{", "hello", '{"access_token":"T"}'):
            with self.assertRaises(base.Fail):
                samsung.read_token(t)

    def test_callback(self):
        cb = signin.Callback()
        self.addCleanup(cb.close)
        at = "http://127.0.0.1:%d/signin/callback" % samsung.CALLBACK
        body = "code=" + urllib.parse.quote('{"access_token":"T","userId":"U"}')
        with self.assertRaises(urllib.error.HTTPError):  # another page's answer
            urllib.request.urlopen(at, (body + "&state=wrong").encode())
        self.assertFalse(cb.got.is_set())
        urllib.request.urlopen(at, (body + "&state=" + cb.state).encode()).read()
        self.assertEqual(cb.token["token"], "T")

    def test_answers_of_the_tv(self):
        samsung.check_result("app_id[x] installing[100]\nspend time for wascmd is [9]ms")
        for text, key in (("install failed[118, -12], reason: Check certificate error", "sam_bad_cert"), ("install failed[118, -22]", "sam_blocked"), ("install failed[118, -4]", "sam_too_old"),
                          ("install failed[116, 2] no space", "no_space"), ("install failed[1]", "tv_install"), ("", "tv_install")):
            with self.assertRaises(base.Fail) as e:
                samsung.check_result(text)
            self.assertEqual(e.exception.key, key, text)
        self.assertEqual([samsung.needs_account(v) for v in ("3.0", "4.0", "5.0", "6.5", "7.0", "10.0", "")], [True, True, False, False, True, True, True])


if __name__ == "__main__":
    unittest.main()
