"""finds samsung and lg tvs: first by asking the network, then by trying every address"""
import concurrent.futures as cf, ipaddress, re, socket, time
from . import samsung
from .base import http, is_ios, my_ip, port_open

SEARCH = ("urn:samsung.com:device:RemoteControlReceiver:1", "urn:lge-com:service:webos-second-screen:1", "ssdp:all")


def ssdp(wait=2.5):
    """{ip: description url}. ios gives multicast only to apps apple approved"""
    found = {}
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_TTL, 2)
        s.settimeout(0.3)
        for st in SEARCH:
            s.sendto(("M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: \"ssdp:discover\"\r\nMX: 1\r\nST: %s\r\n\r\n" % st).encode(), ("239.255.255.250", 1900))
    except OSError:
        return found
    end = time.time() + wait
    while time.time() < end:
        try:
            data, (ip, _) = s.recvfrom(4096)
        except socket.timeout:
            continue
        except OSError:
            break
        text = data.decode("utf-8", "replace")
        m = re.search(r"^location:\s*(\S+)", text, re.I | re.M)
        if ip not in found or re.search("webos|lge", text, re.I):
            found[ip] = m.group(1) if m else ""
    s.close()
    return found


def lg_info(ip, where=""):
    """webos answers hello on port 3000, with or without developer mode"""
    hello = False
    try:
        hello = b"Hello world" in http("http://%s:3000/" % ip, timeout=2, local=True, limit=4096)
    except (OSError, ValueError):
        pass
    if not hello and not port_open(ip, 9922, 1):
        return None
    name, model = "", ""
    if where.startswith("http://" + ip):
        try:
            xml = http(where, timeout=3, local=True, limit=1 << 18).decode("utf-8", "replace")
            tag = lambda t: (re.search("<%s>([^<]*)" % t, xml) or ["", ""])[1].strip()
            name, model = tag("friendlyName"), tag("modelNumber") or tag("modelName")
        except (OSError, ValueError):
            pass
    return {"brand": "lg", "ip": ip, "name": name or "LG TV", "model": model, "dev": port_open(ip, 9922, 1), "dev_ip": ""}


def look(ip, where=""):
    return samsung.info(ip) or lg_info(ip, where)


def mine():
    """this device's addresses, the likeliest home network first"""
    out = []
    for probe in ("192.168.1.1", "192.168.0.1", "10.0.0.1", "172.16.0.1", "8.8.8.8"):
        ip = my_ip(probe)
        if ip and ip not in out and ipaddress.ip_address(ip).is_private:
            out.append(ip)
    return sorted(out, key=lambda x: not x.startswith("192.168."))


def scan(found=None):
    """all tvs. found(tv) is called for each as soon as it is known"""
    tvs = {}

    def check(ip, where=""):
        if ip in tvs or not where and not any(port_open(ip, p) for p in (8001, 3000, 9922)):
            return
        tv = look(ip, where)
        if tv and ip not in tvs:
            tvs[ip] = tv
            if found:
                found(tv)
    own = mine()
    with cf.ThreadPoolExecutor(64 if is_ios() else 128) as pool:
        if not is_ios():
            hits = ssdp()
            list(pool.map(lambda x: check(x[0], x[1] or " "), [x for x in hits.items() if x[0] not in own]))
        rest = [str(a) for ip in own[:2] for a in ipaddress.ip_network(ip + "/24", strict=False).hosts() if str(a) not in own and str(a) not in tvs]
        list(pool.map(check, rest))
    return sorted(tvs.values(), key=lambda t: t["name"])
