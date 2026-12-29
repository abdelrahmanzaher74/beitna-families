"""إشعار فوري عن طريق Firebase.

الرسالة مفيهاش ولا كلمة: بتصحّي الموبايل بس، وهو بيجيب الجديد من سيرفرنا ويعرضه. فـ Google بتعرف إن الموبايل ده
جاله حاجة، ومابتعرفش مين بعت ولا فيها إيه.

محتاج ملف مفتاح الخدمة من Firebase (Project settings > Service accounts). الملف ده سر: مكانه فولدر البيانات، مش الريبو.
"""
import base64
import hashlib
import http.client
import json
import time
import urllib.request
from pathlib import Path
from urllib.parse import urlencode, urlsplit

SCOPE = "https://www.googleapis.com/auth/firebase.messaging"
WAIT = 4  # ثواني لكل رد من Google
ALL = 8  # وللموبايلات كلها مع بعض، عشان السيرفر فيه عامل واحد والباقي مستني


# ---------- توقيع RS256. مكتبة Python الأساسية مفيهاش RSA، والمعادلة سطر واحد ----------
def der(raw):
    """محتوى كل عنصر في الملف، بالترتيب"""
    out, i = [], 0
    while i < len(raw):
        n, i = raw[i + 1], i + 2
        if n & 128:
            n, i = int.from_bytes(raw[i:i + (n & 127)], "big"), i + (n & 127)
        out.append(raw[i:i + n])
        i += n
    return out


def rsa_key(pem):
    """(n, d) من مفتاح PKCS#8 زي اللي Google بتديه"""
    raw = base64.b64decode("".join(line for line in pem.splitlines() if "-----" not in line))
    _version, _kind, key = der(der(raw)[0])[:3]
    numbers = der(der(key)[0])
    return int.from_bytes(numbers[1], "big"), int.from_bytes(numbers[3], "big")


def sign(msg, n, d):
    size = (n.bit_length() + 7) // 8
    tail = b"\0" + bytes.fromhex("3031300d060960864801650304020105000420") + hashlib.sha256(msg).digest()
    return pow(int.from_bytes(b"\0\1".ljust(size - len(tail), b"\xff") + tail, "big"), d, n).to_bytes(size, "big")


def b64(raw):
    return base64.urlsafe_b64encode(raw).rstrip(b"=")


# ---------- الكلام مع Google ----------
def connect(host):
    """الاستضافة المجانية بتخرج على النت عن طريق proxy، وhttp.client مابياخدش باله منه لوحده"""
    proxy = urlsplit(urllib.request.getproxies().get("https") or "")
    if not proxy.hostname:
        return http.client.HTTPSConnection(host, timeout=WAIT)
    c = http.client.HTTPSConnection(proxy.hostname, proxy.port or 3128, timeout=WAIT)
    c.set_tunnel(host, 443)
    return c


def post(c, path, body, **headers):
    c.request("POST", path, body, headers)
    r = c.getresponse()
    return r.status, r.read()


class Push:
    def __init__(self, key_file):
        k = json.loads(Path(key_file).read_text("utf-8"))
        self.project, self.email = k["project_id"], k["client_email"]
        self.key = rsa_key(k["private_key"])
        self.access, self.until = "", 0
        self.trouble = ""  # بتظهر في صفحة الإدارة
        self.rest = 0  # لو Google معلّقة، مانوقّفش السيرفر معاها مع كل رسالة

    def login(self):
        """تصريح من Google بيعيش ساعة"""
        if time.time() < self.until:
            return self.access
        now, url = int(time.time()), "https://oauth2.googleapis.com/token"
        claim = {"iss": self.email, "scope": SCOPE, "aud": url, "iat": now, "exp": now + 3600}
        head = b".".join(b64(json.dumps(x).encode()) for x in ({"alg": "RS256", "typ": "JWT"}, claim))
        form = {"grant_type": "urn:ietf:params:oauth:grant-type:jwt-bearer", "assertion": (head + b"." + b64(sign(head, *self.key))).decode()}
        code, body = post(connect("oauth2.googleapis.com"), "/token", urlencode(form), **{"Content-Type": "application/x-www-form-urlencoded"})
        if code != 200:
            raise OSError(f"login {code}")
        got = json.loads(body)
        self.access, self.until = got["access_token"], now + got["expires_in"] - 300
        return self.access

    def send(self, phones):
        """بترجع عناوين الموبايلات اللي شالت التطبيق، عشان تتمسح. أي مشكلة تانية مابتوقفش حاجة"""
        if time.monotonic() < self.rest:
            return []
        gone, trouble, end = [], "", time.monotonic() + ALL
        try:
            headers = {"Authorization": "Bearer " + self.login(), "Content-Type": "application/json"}
            c = connect("fcm.googleapis.com")
            for phone in phones:
                if time.monotonic() > end:
                    raise TimeoutError
                message = {"token": phone, "data": {"new": "1"}, "android": {"priority": "HIGH", "ttl": "86400s"}}
                code, _ = post(c, f"/v1/projects/{self.project}/messages:send", json.dumps({"message": message}), **headers)
                if code == 404:
                    gone.append(phone)
                elif code != 200:  # ممكن يكون عنوان موبايل واحد بس اللي بايظ، فنكمل للباقي
                    trouble = f"send {code}"
            if trouble:
                raise OSError(trouble)
            self.trouble = ""
        except (OSError, http.client.HTTPException, ValueError, KeyError) as e:
            self.until = 0  # يمكن التصريح نفسه اتلغى
            if isinstance(e, TimeoutError):
                self.rest = time.monotonic() + 30
            self.trouble = f"فيها مشكلة: {e if type(e) is OSError else type(e).__name__}"
            print("PUSH FAILED", type(e).__name__, e if type(e) is OSError else "", flush=True)
        return gone
