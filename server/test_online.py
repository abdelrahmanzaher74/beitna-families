"""النسخة الأونلاين: صفحة الإدارة، الإشعارات الفورية، وملف الرفع والتركيب."""
import base64
import functools
import hashlib
import http.client
import io
import json
import math
import os
import re
import secrets
import subprocess
import sys
import tempfile
import threading
import time
import unittest
import zipfile
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from unittest import mock
from urllib.parse import parse_qs, urlencode
from wsgiref.util import setup_testing_defaults
from wsgiref.validate import validator

import admin
import common
import online
import push
import server
from test_accounts import PW, Base
from test_bond import BondBase

ADMIN = "a long admin password"


class AdminTest(BondBase):
    def ask(self, form=None, ticket="", ip="1.1.1.1", at=""):
        code, headers, body = server.respond(self.app, None, "GET" if form is None else "POST", "/admin" + at,
                                             {"Cookie": f"x=1; {admin.COOKIE}={ticket}"}, urlencode(form or {}).encode(), ip)
        return code, headers, body.decode()

    def enter(self, pw=ADMIN):
        code, headers, _ = self.ask({"password": pw})
        self.assertEqual(code, 303)
        for part in ("HttpOnly", "Secure", "SameSite=Strict", "Path=/admin"):
            self.assertIn(part, headers["Set-Cookie"])
        return re.match(r"beitna_admin=([^;]+);", headers["Set-Cookie"])[1]

    def test_no_password_no_page(self):
        self.assertEqual(self.ask()[0], 404)
        self.assertEqual(self.ask({"password": ""})[0], 404)
        with self.assertRaises(common.ApiError):
            admin.set_password(self.app, "short")
        self.assertEqual(self.ask()[0], 404)

    def test_who_gets_in(self):
        admin.set_password(self.app, ADMIN)
        self.assertNotIn(ADMIN, "\n".join(self.app.db.iterdump()))
        closed = self.ask()[2]
        self.assertIn('type="password"', closed)
        self.assertNotIn("omar", closed)
        for bad in ({}, {"password": ""}, {"password": PW}, {"password": ADMIN + "x"}):
            code, headers, body = self.ask(bad)
            self.assertEqual((code, "Set-Cookie" in headers, "omar" in body), (403, False, False))
        for ticket in ("", "x", self.a):  # دخول صاحب عيلة مش دخول الإدارة
            self.assertNotIn("omar", self.ask(ticket=ticket)[2])
        t, other = self.enter(), self.enter()
        self.assertIn("omar", self.ask(ticket=t)[2])
        self.ask({"do": "out"}, t)
        self.assertNotIn("omar", self.ask(ticket=t)[2])
        self.assertIn("omar", self.ask(ticket=other)[2])
        real = time.time()
        with mock.patch.object(admin.time, "time", lambda: real + 12 * 3600 + 5):
            self.assertNotIn("omar", self.ask(ticket=other)[2])
        admin.set_password(self.app, ADMIN + "2")
        self.assertNotIn("omar", self.ask(ticket=other)[2])

    def test_guessing_stops(self):
        admin.set_password(self.app, ADMIN)
        self.app.limit.hits.clear()
        self.assertEqual([self.ask({"password": "guess"})[0] for _ in range(9)], [403] * 8 + [429])
        self.assertEqual(self.ask({"password": ADMIN})[0], 429)
        self.assertEqual(self.ask({"password": ADMIN}, ip="2.2.2.2")[0], 303)

    def test_accounts_yes_family_words_no(self):
        admin.set_password(self.app, ADMIN)
        secret = "كلام خاص بالعيلة"
        self.call("post", {"kind": "message", "text": secret}, self.a)
        self.call("thanks_add", {"target": self.ids[1], "text": secret}, self.a)
        self.call("answer", {"text": secret}, self.a)
        self.call("rename_me", {"name": "<b>منى</b>"}, self.b)
        self.signup("samir", "<script>عيلة تانية</script>")
        body = self.ask(ticket=self.enter())[2]
        for here in ("omar", "samir", "&lt;b&gt;منى&lt;/b&gt;", "&lt;script&gt;عيلة تانية", "صاحب العيلة"):
            self.assertIn(here, body)
        for no in (secret, "<script>", "<b>منى"):
            self.assertNotIn(no, body)

    # ---------- التعديل والمسح ----------
    def boss(self):
        admin.set_password(self.app, ADMIN)
        self.t = self.enter()
        self.fid = self.app.q("SELECT id FROM families")[0]["id"]

    def do(self, do, who=None, code=200, **more):
        """زي ما المتصفح بيعمل: يفتح الصفحة، وياخد الفورم اللي فيها، ويبعته"""
        kind, i = ("family", self.fid) if who is None else ("user", who)
        seen = self.ask(ticket=self.t, at=f"?{kind}={i}")[2]
        self.assertIn(f'value="{do}"', seen)
        key = re.search(r'name="key" value="([0-9a-f]+)"', seen)[1]
        got, _, body = self.ask({"key": key, kind: i, "do": do, **more}, self.t, at=f"?{kind}={i}")
        self.assertEqual(got, code, body[-3000:])
        return body

    def row(self, i):
        return (self.app.q("SELECT * FROM users WHERE id=?", self.ids[i]) or [None])[0]

    def told(self, t):
        return [n["body"] for n in self.call("notifications?after=0", None, t)["items"] if n["title"] == "إدارة التطبيق"]

    def test_edit_a_person(self):
        self.boss()
        mona = self.ids[1]
        same = {"name": "mona", "username": "mona", "relation": self.row(1)["relation"] or "", "role": "member"}
        self.assertIn("مفيش حاجة اتغيرت", self.do("save", mona, **same))
        self.assertEqual(self.told(self.a), [])
        body = self.do("save", mona, name="<i>منى</i>", username="Mona.2", relation="mom", role="admin")
        self.assertNotIn("<i>", body)
        r = self.row(1)
        self.assertEqual((r["name"], r["username"], r["relation"], r["role"]), ("<i>منى</i>", "mona.2", "mom", "admin"))
        news = " ".join(self.told(self.a))
        for part in ("<i>منى</i>", "مسؤول", "ماما"):
            self.assertIn(part, news)
        self.assertNotIn("mona.2", news)  # اسم الدخول لصاحبه بس
        self.assertIn("mona.2", " ".join(self.told(self.b)))
        self.call("login", {"username": "mona.2", "password": PW})
        # الغلط مايغيرش حاجة، ولا نصها
        self.assertIn("محجوز", self.do("save", mona, 409, name="تاني", username="omar", relation="mom", role="admin"))
        self.do("save", mona, 400, name="تاني", username="x", relation="mom", role="admin")
        self.do("save", mona, 400, name="تاني", username="mona.2", relation="mom", role="owner")
        self.do("save", mona, 400, name="تاني", username="mona.2", relation="boss", role="admin")
        self.do("save", mona, 400, username="mona.2", relation="mom", role="admin")
        self.assertEqual(self.row(1), r)

    def test_new_parent_is_no_secret(self):
        self.boss()
        self.call("member_relation", {"user": self.ids[2], "relation": "son"}, self.a)
        self.call("member_relation", {"user": self.ids[0], "relation": "dad"}, self.a)
        self.call("share_set", {"on": True}, self.c)
        self.do("save", self.ids[1], name="mona", username="mona", relation="mom", role="member")
        self.assertTrue(any("مكانك" in n for n in self.news(self.c)))

    def test_reset_and_kick(self):
        self.boss()
        for i, t in ((1, self.b), (0, self.a)):  # صاحب العيلة كمان، لأنه ملوش غيرنا لو ضيّع كود الاسترجاع
            name = self.row(i)["username"]
            body = self.do("reset", self.ids[i])
            code = re.search(r"[A-Z2-9]{4}(-[A-Z2-9]{4}){2}", body)[0]
            self.assertNotIn(code, self.ask(ticket=self.t, at=f"?user={self.ids[i]}")[2])
            self.assertNotIn(code, "\n".join(self.app.db.iterdump()))
            self.assertTrue(any("باسورد" in n for n in self.told(t)))
            self.call("reset", {"username": name, "code": code, "password": "a brand new one"})
            self.assertEqual(self.code("reset", {"username": name, "code": code, "password": "a brand new one"}), 401)
        self.do("kick", self.ids[2])
        self.assertEqual(self.code("state", None, self.c), 401)
        self.call("login", {"username": "kid", "password": PW})

    def test_remove_a_person(self):
        self.boss()
        kid = self.ids[2]
        self.do("remove", kid, 400, sure="mona")
        self.do("remove", kid, 400)
        self.assertTrue(self.row(2))
        body = self.do("remove", kid, sure=" KID ")
        self.assertIn("اتمسح", body)
        self.assertIsNone(self.row(2))
        self.assertEqual(self.code("state", None, self.c), 401)
        self.assertTrue(any("اتمسح" in n for n in self.told(self.a)))
        self.assertEqual(self.ask(ticket=self.t, at=f"?user={kid}")[0], 404)
        for bad in ("?user=x", "?user=999", "?user=", "?family=../main", "?family=x", "?x=1", "?user=%00"):
            self.assertIn(self.ask(ticket=self.t, at=bad)[0], (200, 400, 404))

    def test_owner_moves_first(self):
        self.boss()
        page = self.ask(ticket=self.t, at=f"?user={self.ids[0]}")[2]
        self.assertNotIn('value="remove"', page)
        key = re.search(r'name="key" value="([0-9a-f]+)"', page)[1]
        for do in ("remove", "crown"):
            self.assertEqual(self.ask({"key": key, "user": self.ids[0], "do": do, "sure": "omar"}, self.t)[0], 400)
        self.assertEqual(self.ask({"key": key, "user": self.ids[0], "do": "nothing"}, self.t)[0], 404)
        self.do("crown", self.ids[1])
        self.assertEqual([self.row(i)["role"] for i in range(3)], ["admin", "owner", "member"])
        self.do("remove", self.ids[0], sure="omar")
        self.assertEqual([m["name"] for m in self.state(self.b)["people"]], ["mona", "kid"])

    def test_family(self):
        self.boss()
        other = self.signup("samir", "التانية")["token"]
        self.do("family_save", name="بيت <b>عمر</b>")
        self.assertEqual(self.state(self.b)["family"]["name"], "بيت <b>عمر</b>")
        self.assertTrue(self.told(self.b))
        f = self.app.path(self.fid)
        self.do("family_remove", None, 400, sure="بيت")
        self.assertTrue(f.is_file())
        body = self.do("family_remove", sure="بيت  <b>عمر</b> ")
        self.assertIn("samir", body)
        self.assertFalse(f.exists())
        for t in (self.a, self.b, self.c):
            self.assertEqual(self.code("state", None, t), 401)
        self.state(other)
        self.assertEqual(self.ask(ticket=self.t, at=f"?family={self.fid}")[0], 404)

    def test_only_the_admin_edits(self):
        self.boss()
        page = self.ask(ticket=self.t, at=f"?user={self.ids[2]}")[2]
        key = re.search(r'name="key" value="([0-9a-f]+)"', page)[1]
        ask = {"key": key, "user": self.ids[2], "do": "remove", "sure": "kid"}
        for ticket in ("", "x", self.a):
            code, _, body = self.ask(ask, ticket)
            self.assertEqual((code, "omar" in body), (403, False))
        for bad in ("", "x", "ك", admin.stamp("x")):  # صفحة تانية على النت بتبعت الفورم من متصفحي
            self.assertEqual(self.ask({**ask, "key": bad}, self.t)[0], 403)
        self.assertTrue(self.row(2))
        self.assertNotIn(self.t, page)
        self.assertNotIn("omar", self.ask(at=f"?user={self.ids[0]}")[2])
        self.assertEqual(self.ask(ask, self.t)[0], 200)

    def test_last_opened(self):
        def last(name="mona"):
            return self.app.q("SELECT seen FROM users WHERE username=?", name)[0]["seen"]
        self.next_day()
        old = last()
        self.call("notifications", None, self.b)  # شغل الخلفية مش فتح للتطبيق
        self.assertEqual(last(), old)
        self.state(self.b)
        day = self.clock.date().isoformat()
        self.assertEqual(last(), day)
        before = self.app.db.total_changes
        self.state(self.b)
        self.assertEqual(self.app.db.total_changes, before)  # كتابة واحدة في اليوم، مش كل 8 ثواني
        admin.set_password(self.app, ADMIN)
        t = self.enter()
        self.assertIn("النهاردة", self.ask(ticket=t)[2])
        self.next_day(3)
        self.assertIn("من 3 أيام", self.ask(ticket=t)[2])


# ---------- Google وهمية ----------
def prime(bits):
    while True:
        p = secrets.randbits(bits) | 3 << bits - 2 | 1
        if all(p % k for k in range(3, 200, 2)) and all(pow(a, p - 1, p) == 1 for a in (2, 3, 5, 7, 11)) and math.gcd(p - 1, 65537) == 1:
            return p


def item(tag, raw):
    n = len(raw)
    size = bytes([n]) if n < 128 else bytes([128 | (n.bit_length() + 7) // 8]) + n.to_bytes((n.bit_length() + 7) // 8, "big")
    return bytes([tag]) + size + raw


@functools.cache
def new_key():
    """مفتاح جديد مع كل تشغيل، عشان مايبقاش فيه مفتاح مكتوب في الريبو حتى لو للتجربة"""
    p, q = prime(512), prime(512)
    n, d = p * q, pow(65537, -1, (p - 1) * (q - 1))
    num = lambda v: item(2, v.to_bytes(v.bit_length() // 8 + 1, "big"))
    inner = item(48, b"".join(map(num, (0, n, 65537, d, p, q, d % (p - 1), d % (q - 1), pow(q, -1, p)))))
    raw = item(48, num(0) + item(48, bytes.fromhex("06092a864886f70d0101010500")) + item(4, inner))
    return "-----BEGIN PRIVATE KEY-----\n" + base64.encodebytes(raw).decode() + "-----END PRIVATE KEY-----\n", n


class Google:
    def __init__(self, test):
        pem, self.n = new_key()
        self.logins, self.sent, self.reply = [], [], {}
        google = self

        class H(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def log_message(self, *a):
                pass

            def do_POST(self):
                body = self.rfile.read(int(self.headers["Content-Length"]))
                code, out = google.token(body) if self.path == "/token" else google.message(self.path, self.headers, json.loads(body))
                raw = json.dumps(out).encode()
                self.send_response(code)
                self.send_header("Content-Length", str(len(raw)))
                self.end_headers()
                self.wfile.write(raw)

        srv = ThreadingHTTPServer(("127.0.0.1", 0), H)
        threading.Thread(target=srv.serve_forever, daemon=True).start()
        test.addCleanup(srv.server_close)
        test.addCleanup(srv.shutdown)
        p = mock.patch.object(push, "connect", lambda host: http.client.HTTPConnection("127.0.0.1", srv.server_address[1], timeout=4))
        p.start()
        test.addCleanup(p.stop)
        self.file = Path(test.dir.name) / "key.json"
        self.file.write_text(json.dumps({"project_id": "beitna-try", "client_email": "x@y.z", "private_key": pem}))

    def token(self, body):
        head, claim, sig = parse_qs(body.decode())["assertion"][0].split(".")
        raw = lambda s: base64.urlsafe_b64decode(s + "=" * (-len(s) % 4))
        opened = pow(int.from_bytes(raw(sig), "big"), 65537, self.n).to_bytes(128, "big")
        good = opened.startswith(b"\0\1\xff\xff") and opened.endswith(hashlib.sha256(f"{head}.{claim}".encode()).digest())
        self.logins.append(json.loads(raw(claim)))
        return (200, {"access_token": f"pass{len(self.logins)}", "expires_in": 3599}) if good else (400, {})

    def message(self, path, headers, d):
        assert path == "/v1/projects/beitna-try/messages:send", path
        if headers["Authorization"] != f"Bearer pass{len(self.logins)}":
            return 401, {}
        self.sent.append(d["message"])
        return self.reply.get(d["message"]["token"], 200), {}


class PushTest(BondBase):
    def setUp(self):
        super().setUp()
        self.google = Google(self)
        self.app.push = push.Push(self.google.file)
        self.app.wake.clear()
        for t, phone in ((self.a, "phone-a"), (self.b, "phone-b"), (self.c, "phone-c")):
            self.call("push_token", {"token": phone}, t)

    def woken(self):
        self.google.sent.clear()
        server.after(self.app)
        return sorted(m["token"] for m in self.google.sent)

    def say(self, t, text="كلام خاص"):
        self.call("post", {"kind": "message", "text": text}, t)

    def test_wakes_the_others_and_says_nothing(self):
        self.say(self.a)
        self.assertEqual(self.google.sent, [])  # مفيش حاجة بتتبعت قبل ما الرد يوصل
        self.assertEqual(self.woken(), ["phone-b", "phone-c"])
        self.assertEqual({json.dumps(m["data"]) for m in self.google.sent}, {'{"new": "1"}'})
        self.assertNotIn("notification", json.dumps(self.google.sent))
        self.assertEqual(self.google.sent[0]["android"]["priority"], "HIGH")
        self.assertEqual(self.woken(), [])
        self.say(self.b)
        self.assertEqual(self.woken(), ["phone-a", "phone-c"])
        self.assertEqual(len(self.google.logins), 1)  # التصريح بيعيش ساعة
        self.assertEqual(self.google.logins[0]["scope"], push.SCOPE)

    def test_phone_follows_the_sign_in(self):
        self.call("push_token", {"token": "phone-b"}, self.c)  # نفس الموبايل دخل عليه حد تاني
        self.say(self.a)
        self.assertEqual(self.woken(), ["phone-b"])
        self.call("logout", {}, self.c)
        self.say(self.a)
        self.assertEqual(self.woken(), [])
        t = self.call("password_change", {"confirm": PW, "password": "another password"}, self.a)["token"]
        self.say(self.b)
        self.assertEqual(self.woken(), [])
        self.call("push_token", {"token": "phone-a"}, t)
        self.say(self.b)
        self.assertEqual(self.woken(), ["phone-a"])

    def test_google_problems_stay_quiet(self):
        self.google.reply = {"phone-b": 404, "phone-c": 500}
        self.say(self.a)
        self.assertEqual(self.woken(), ["phone-b", "phone-c"])
        self.assertIn("500", self.app.push.trouble)
        self.google.reply = {}
        self.say(self.a)
        self.assertEqual(self.woken(), ["phone-c"])  # اللي شال التطبيق اتشال، واللي وقع مرة لسه موجود
        self.assertEqual(self.app.push.trouble, "")
        with mock.patch.object(push, "connect", side_effect=TimeoutError):
            self.app.push.until = 0
            self.say(self.a)
            self.assertEqual(self.woken(), [])
        self.assertIn("TimeoutError", self.app.push.trouble)
        self.say(self.a)
        self.assertEqual(self.woken(), [])  # معلّقة: نص دقيقة راحة بدل ما كل رسالة توقّف السيرفر
        self.app.push.rest = 0
        self.say(self.a)
        self.assertEqual(self.woken(), ["phone-c"])

    def test_quiet_time_is_quiet(self):
        q = self.call("quiet_start", {"minutes": 60}, self.b)["state"]["quiet"]["id"]
        self.woken()
        self.say(self.a)
        self.assertEqual(self.woken(), ["phone-c"])
        self.call("help_call", {}, self.a)
        self.assertEqual(self.woken(), ["phone-b", "phone-c"])
        self.call("quiet_stop", {"id": q}, self.b)
        self.woken()
        self.say(self.a)
        self.assertEqual(self.woken(), ["phone-b", "phone-c"])

    def test_off_is_fine(self):
        self.app.push = None
        self.say(self.a)
        self.assertEqual(self.woken(), [])
        self.assertEqual(self.app.wake, set())

    def test_hosting_sends_after_the_reply(self):
        self.app.close = lambda: None  # نفس التطبيق هيتقفل في آخر الاختبار
        site, got = validator(server.wsgi(lambda: self.app)), []
        body = json.dumps({"kind": "message", "text": "أهلا"}).encode()
        env = {"REQUEST_METHOD": "POST", "PATH_INFO": "/api/post", "CONTENT_LENGTH": str(len(body)), "CONTENT_TYPE": "application/json",
               "HTTP_AUTHORIZATION": f"Bearer {self.a}", "wsgi.input": io.BytesIO(body), "QUERY_STRING": "", "SCRIPT_NAME": ""}
        setup_testing_defaults(env)
        out = site(env, lambda status, headers, exc=None: got.append(status) or (lambda data: None))
        text = b"".join(out)
        self.assertEqual((got[0], json.loads(text)["state"]["posts"][0]["text"]), ("200 OK", "أهلا"))
        self.assertEqual(self.google.sent, [])
        out.close()
        self.assertEqual(sorted(m["token"] for m in self.google.sent), ["phone-b", "phone-c"])

    def test_proxy(self):
        real = push.http.client.HTTPSConnection
        mock.patch.stopall()
        with mock.patch.dict(os.environ, {"https_proxy": "http://proxy.server:3128"}):
            c = self.real_connect("fcm.googleapis.com")
        self.assertEqual((type(c), c.host, c.port, c._tunnel_host), (real, "proxy.server", 3128, "fcm.googleapis.com"))

    real_connect = staticmethod(push.connect)


class OnlineTest(unittest.TestCase):
    def test_pack_set_up_and_serve(self):
        """من ملف الرفع لحد أول طلب، في برنامج Python جديد مايعرفش غير اللي في الملف"""
        with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as tmp:
            home, www = Path(tmp) / "home", Path(tmp) / "www"
            home.mkdir(), www.mkdir()
            site = www / "someone_pythonanywhere_com_wsgi.py"
            with mock.patch("builtins.print"):
                online.pack(home / "up.zip")
            with zipfile.ZipFile(home / "up.zip") as z:
                names = z.namelist()
                z.extractall(home)
            self.assertIn("families/privacy.html", names)
            for n in names:
                self.assertRegex(n, r"^families/(?!test_|demo|run_tests)\w+\.(py|html)$")
            (home / "x-firebase-adminsdk-1.json").write_text("{}")

            def run(code):
                p = subprocess.run([sys.executable, "-X", "utf8", "-I", "-c", code], cwd=tmp, capture_output=True, text=True, encoding="utf-8", timeout=60)
                self.assertEqual(p.returncode, 0, p.stderr)
                return p.stdout

            install = (f"import sys; sys.path.insert(0, {str(home / 'families')!r}); import online, pathlib\n"
                       f"words = iter(['short', 'short', {ADMIN!r}, 'different', {ADMIN!r}, {ADMIN!r}])\n"
                       f"online.setup(pathlib.Path({str(www)!r}), lambda q: next(words))")
            p = subprocess.run([sys.executable, "-I", "-c", install], cwd=tmp, capture_output=True, text=True, timeout=60)
            self.assertNotEqual(p.returncode, 0)  # لسه مفيش موقع
            self.assertFalse((home / "families-data").exists())
            site.write_text("# example")
            said = run(install)
            code = (home / "families-data/beta-code.txt").read_text()
            self.assertIn(code, said)
            self.assertIn("NOT working", said)  # مفتاح Firebase فاضي
            self.assertNotIn(ADMIN, said)
            self.assertFalse(list(home.glob("*adminsdk*")))
            self.assertIn(code, run(install))  # مرة تانية: نفس الكود، ومن غير سؤال عن الباسورد

            again = install.replace("online.setup(pathlib.Path(" + repr(str(www)) + "), lambda q: next(words))", "words = iter(['a new admin password'] * 2); online.password(lambda q: next(words))")
            self.assertIn("Done", run(again))

            out = run(f"exec(open({str(site)!r}).read())\n" + """
import io, json
def ask(method, path, body=b"", **more):
    got = []
    env = {"REQUEST_METHOD": method, "PATH_INFO": path, "QUERY_STRING": "", "CONTENT_LENGTH": str(len(body)), "wsgi.input": io.BytesIO(body), **more}
    out = application(env, lambda status, headers: got.append((status, dict(headers))))
    text = b"".join(out); out.close()
    return got[0][0], got[0][1], text.decode()
print(ask("GET", "/api/info")[2])
who = {"family": "x", "name": "x", "username": "nour", "password": "correct horse"}
print(ask("POST", "/api/signup", json.dumps(who).encode())[0])
print(ask("POST", "/api/signup", json.dumps({**who, "beta": BETA}).encode())[0])
status, head, _ = ask("POST", "/admin", b"password=" + ADMIN)
print(status)
page = ask("GET", "/admin", HTTP_COOKIE=head["Set-Cookie"].split(";")[0])[2]
print("nour" in page, BETA in page, [ask("GET", p)[0] for p in ("/privacy", "/delete", "/")])
""".replace("BETA", repr(code)).replace("ADMIN", repr(b"a+new+admin+password")))
            info, *rest = [line for line in out.splitlines() if not line.startswith("PUSH OFF")]
            self.assertEqual(json.loads(info), {"app": "beitna-families", "api": common.API, "beta": True})
            self.assertEqual(rest, ["403 Forbidden", "200 OK", "303 See Other", "True True ['200 OK', '200 OK', '404 Not Found']"])
            self.assertEqual(len(list((home / "families-backups").glob("*.zip"))), 1)


if __name__ == "__main__":
    unittest.main()
