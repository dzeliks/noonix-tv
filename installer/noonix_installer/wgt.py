"""signs a .wgt the way tizen wants it: author-signature.xml, then signature1.xml over everything"""
import base64, hashlib, io, urllib.parse, zipfile

# digests of the two fixed <Object Id="prop"> blocks below
PROP = {"author": "aXbSAVgmAz0GsBUeZ1UmNDRrxkWhDUVGb45dZcNRq429wX3X+x6kaXT3NdNDTSNVTU+ypkysPMGvQY10fG1EWQ==",
        "distributor": "/r5npk2VVA46QFJnejgONBEh4BWtjrtu9x/IFeLksjWyGmB/cMWKSJWQl7aU3YRQRZ3AesG8gF7qGyvKX9Snig=="}
DSIG = "http://www.w3.org/2000/09/xmldsig#"
SIGS = ("author-signature.xml", "signature1.xml")


def b64(data):
    s = base64.b64encode(data).decode() if isinstance(data, bytes) else data
    return "".join(s[i:i + 76] + ("\n" if len(s) >= i + 76 else "") for i in range(0, len(s), 76))


def reference(uri, digest, extra=""):
    return ('<Reference URI="%s">\n%s<DigestMethod Algorithm="http://www.w3.org/2001/04/xmlenc#sha512"></DigestMethod>\n'
            '<DigestValue>%s</DigestValue>\n</Reference>\n' % (uri, extra, b64(digest)))


def signature(role, files, key, certs):
    ident = "AuthorSignature" if role == "author" else "DistributorSignature"
    refs = "".join(reference(urllib.parse.quote(n, safe="!'()*"), hashlib.sha512(d).digest()) for n, d in files)
    refs += reference("#prop", PROP[role], '<Transforms>\n<Transform Algorithm="http://www.w3.org/2006/12/xml-c14n11"></Transform>\n</Transforms>\n')
    info = ('>\n<CanonicalizationMethod Algorithm="http://www.w3.org/2001/10/xml-exc-c14n#"></CanonicalizationMethod>\n'
            '<SignatureMethod Algorithm="http://www.w3.org/2001/04/xmldsig-more#rsa-sha512"></SignatureMethod>\n' + refs + "</SignedInfo>")
    # already canonical, only the namespace has to be spelled out
    value = key.sign(('<SignedInfo xmlns="%s"' % DSIG + info).encode())
    prop = "".join('<SignatureProperty Id="%s" Target="#%s">%s</SignatureProperty>' % (i, ident, x) for i, x in (
        ("profile", '<dsp:Profile URI="http://www.w3.org/ns/widgets-digsig#profile"></dsp:Profile>'),
        ("role", '<dsp:Role URI="http://www.w3.org/ns/widgets-digsig#role-%s"></dsp:Role>' % role),
        ("identifier", "<dsp:Identifier></dsp:Identifier>")))
    return ('<Signature xmlns="%s" Id="%s">\n<SignedInfo%s\n<SignatureValue>\n%s\n</SignatureValue>\n<KeyInfo>\n<X509Data>%s\n</X509Data>\n</KeyInfo>\n'
            '<Object Id="prop"><SignatureProperties xmlns:dsp="http://www.w3.org/2009/xmldsig-properties">%s</SignatureProperties></Object>\n</Signature>\n'
            % (DSIG, ident, info, b64(value), "".join("\n<X509Certificate>\n%s\n</X509Certificate>" % b64(c) for c in certs), prop)).encode()


def sign(package, author, distributor):
    """author and distributor are (key, [cert der, issuer der])"""
    with zipfile.ZipFile(io.BytesIO(package)) as z:
        files = [(n, z.read(n)) for n in z.namelist() if not n.endswith("/") and n not in SIGS]
    a = signature("author", files, *author)
    files.insert(0, (SIGS[0], a))
    files.insert(0, (SIGS[1], signature("distributor", files, *distributor)))
    out = io.BytesIO()
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        for n, d in files:
            e = zipfile.ZipInfo(n, (2020, 1, 1, 0, 0, 0))
            e.compress_type, e.external_attr = zipfile.ZIP_DEFLATED, 0o644 << 16
            z.writestr(e, d)
    return out.getvalue()
