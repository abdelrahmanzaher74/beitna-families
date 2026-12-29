"""التسجيل والدعوات والصلاحيات، وأهم حاجة: عيلة ماتشوفش عيلة."""
import http.client
import io
import json
import os
import sqlite3
import tempfile
import threading
import time
import unittest
from http.server import ThreadingHTTPServer
from pathlib import Path
from unittest import mock
from wsgiref.util import setup_testing_defaults
from wsgiref.validate import validator

import accounts
import backup
import common
import family
import server
from custom import BUILTIN

PW = "correct horse"


class Base(unittest.TestCase):
    beta = None
    real_disk = False  # True: يستنى الهارد بعد كل حفظ زي السيرفر الحقيقي

    def setUp(self):
        if not self.real_disk:
            connect = sqlite3.connect

            def fast(*a, **k):
                db = connect(*a, **k)
                db.execute("PRAGMA synchronous=OFF")
                return db

            p = mock.patch.object(sqlite3, "connect", fast)
            p.start()
            self.addCleanup(p.stop)
        # تشفير أخف في الاختبار بس، عشان السرعة
        p = mock.patch.dict(accounts.SCRYPT, {"n": 16, "p": 1})
        p.start()
        self.addCleanup(p.stop)
        self.dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.dir.cleanup)
        self.app = accounts.App(self.dir.name, self.beta)
        self.addCleanup(self.app.close)

    def raw(self, path, body=None, token=None, ip="1.1.1.1"):
        code, _, out = server.respond(self.app, None, "GET" if body is None else "POST", "/api/" + path,
                                      {"Authorization": "Bearer " + (token or "")},
                                      b"" if body is None else json.dumps(body).encode(), ip)
        return code, json.loads(out)

    def call(self, *a, **k):
        code, out = self.raw(*a, **k)
        self.assertEqual(code, 200, out)
        return out

    def code(self, *a, **k):
        return self.raw(*a, **k)[0]

    def signup(self, username, family_name="عيلة", **k):
        self.app.limit.hits.clear()
        return self.call("signup", {"family": family_name, "name": username, "username": username, "password": PW, **k})

    def invite(self, by, username, **k):
        self.app.limit.hits.clear()
        code = self.call("invite_create", {"label": username, **k}, by)["code"]
        return self.call("join", {"code": code, "name": username, "username": username, "password": PW})["token"]

    def state(self, t):
        return self.call("state", None, t)

    def uid(self, t):
        return self.state(t)["me"]["id"]

    def levels(self, t):
        return {**dict.fromkeys(BUILTIN, 0), **{s["id"]: s["level"] for s in self.state(t)["sections"]}}


class AccountsTest(Base):
    def test_signup_login_logout(self):
        r = self.signup("omar")
        self.assertRegex(r["recovery"], r"^([A-Z2-9]{4}-){3}[A-Z2-9]{4}$")
        s = self.state(r["token"])
        self.assertEqual((s["me"]["role"], s["family"]["name"], s["me"]["has_recovery"]), ("owner", "عيلة", True))
        t = self.call("login", {"username": " OMAR ", "password": PW})["token"]
        self.call("logout", {}, t)
        self.assertEqual(self.code("state", None, t), 401)
        self.state(r["token"])  # الخروج من جهاز ماخرجش التاني
        dump = "\n".join(self.app.db.iterdump())
        for secret in (PW, t, r["token"], r["recovery"], r["recovery"].replace("-", "")):
            self.assertNotIn(secret, dump)

    def test_bad_signup(self):
        self.signup("omar")
        before = len(list((Path(self.dir.name) / "families").iterdir()))
        good = {"family": "x", "name": "x", "username": "sara", "password": PW}
        for bad, want in (({"username": "OMAR"}, 409), ({"username": "ab"}, 400), ({"username": "عمر"}, 400), ({"username": "a b c"}, 400),
                          ({"password": "short"}, 400), ({"username": "sarahsarah", "password": "sarahsarah"}, 400), ({"family": " "}, 400)):
            self.assertEqual(self.code("signup", {**good, **bad}), want, bad)
        self.assertEqual(len(list((Path(self.dir.name) / "families").iterdir())), before)
        self.assertEqual(len(self.app.q("SELECT * FROM families")), 1)

    def test_login_limits(self):
        self.signup("omar")
        for _ in range(8):
            self.assertEqual(self.code("login", {"username": "omar", "password": "x"}), 401)
        self.assertEqual(self.code("login", {"username": "omar", "password": PW}, ip="2.2.2.2"), 429)
        self.assertEqual(self.raw("login", {"username": "nobody", "password": "x"}), (401, {"error": "اسم المستخدم أو الباسورد غلط"}))

    def test_guess_codes_limited(self):
        got = [self.code("invite_info", {"code": "AAAA-AAAA-AAAA"}) for _ in range(22)]
        self.assertEqual((got[0], got[-1]), (404, 429))

    def test_invite_once_and_expires(self):
        o = self.signup("omar", "عيلة عمر")["token"]
        code = self.call("invite_create", {"label": "ماما"}, o)["code"]
        self.assertEqual(self.call("invite_info", {"code": code.lower().replace("-", " ")}), {"family": "عيلة عمر", "label": "ماما", "role": "member", "relation": None})
        me = {"code": code, "name": "منى", "username": "mona", "password": PW}
        self.call("join", me)
        self.assertEqual(self.code("join", {**me, "username": "other"}), 404)
        self.assertEqual([p["name"] for p in self.state(o)["people"]], ["omar", "منى"])
        self.assertEqual(self.state(o)["invites"], [])
        code = self.call("invite_create", {"label": "x"}, o)["code"]
        with mock.patch.object(accounts.time, "time", return_value=time.time() + 8 * 86400):
            self.assertEqual(self.code("invite_info", {"code": code}), 404)
        code = self.call("invite_create", {"label": "x"}, o)["code"]
        for i in self.state(o)["invites"]:
            self.call("invite_cancel", {"id": i["id"]}, o)
        self.assertEqual(self.code("invite_info", {"code": code}), 404)

    def test_reset_codes(self):
        r = self.signup("omar")
        kid = self.invite(r["token"], "kid")
        code = self.call("member_reset", {"user": self.uid(kid)}, r["token"])["code"]
        self.assertEqual(self.code("reset", {"username": "omar", "code": code, "password": "new password"}), 401)
        new = self.call("reset", {"username": "kid", "code": code, "password": "new password"})["token"]
        self.assertEqual(self.code("state", None, kid), 401)
        self.state(new)
        self.assertEqual(self.code("reset", {"username": "kid", "code": code, "password": "new password"}), 401)
        got = self.call("reset", {"username": "omar", "code": r["recovery"], "password": "new password"})
        self.assertNotEqual(got["recovery"], r["recovery"])
        self.assertEqual(self.code("reset", {"username": "omar", "code": r["recovery"], "password": "new password"}), 401)

    def test_password_change(self):
        t = self.signup("omar")["token"]
        self.assertEqual(self.code("password_change", {"confirm": "wrong", "password": "new password"}, t), 403)
        new = self.call("password_change", {"confirm": PW, "password": "new password"}, t)["token"]
        self.assertEqual((self.code("state", None, t), self.code("state", None, new)), (401, 200))
        self.assertEqual(self.code("login", {"username": "omar", "password": PW}), 401)


class PermissionsTest(Base):
    def setUp(self):
        super().setUp()
        self.owner = self.signup("omar")["token"]
        self.admin = self.invite(self.owner, "admin", role="admin")
        self.kid = self.invite(self.owner, "kid")

    def test_every_action_is_guarded(self):
        """عضو مقفول عليه كل السيكشنز مايقدرش يعمل أي فعل محتاج صلاحية"""
        self.call("member_levels", {"user": self.uid(self.kid), "levels": dict.fromkeys(BUILTIN, 0)}, self.owner)
        s = self.state(self.kid)
        for k in ("cash", "expenses", "month", "items", "shopping", "recipes", "students"):
            self.assertNotIn(k, s)
        for a, need in family.ACTIONS.items():
            self.assertTrue(hasattr(family.FamilyData, "do_" + a), a)
            if need:
                self.assertEqual(self.code(a, {}, self.kid), 403, a)
        self.call("member_levels", {"user": self.uid(self.kid), "levels": dict.fromkeys(BUILTIN, 1)}, self.owner)
        self.assertIn("cash", self.state(self.kid))
        for a, need in family.ACTIONS.items():
            if need:
                self.assertEqual(self.code(a, {}, self.kid), 403, a)

    def test_member_cannot_manage(self):
        me = self.uid(self.kid)
        for a, d in (("invite_create", {"label": "x"}), ("member_levels", {"user": me, "levels": {"money": 2}}), ("member_role", {"user": me, "role": "admin"}),
                     ("member_remove", {"user": me}), ("member_reset", {"user": me}), ("transfer", {"user": me}), ("family_rename", {"name": "x"}),
                     ("family_delete", {"confirm": PW}), ("recovery_new", {"confirm": PW}), ("invite_cancel", {"id": 1})):
            self.assertEqual(self.code(a, d, self.kid), 403, a)
        s = self.state(self.kid)
        self.assertNotIn("invites", s)
        self.assertTrue(all("username" not in p and "levels" not in p for p in s["people"]))

    def test_admin_limits(self):
        """المسؤول مايديش حد أكتر من اللي معاه، ومايلمسش صاحب العيلة"""
        kid, owner, me = self.uid(self.kid), self.uid(self.owner), self.uid(self.admin)
        self.assertEqual(self.levels(self.admin)["lessons"], 0)
        self.assertEqual(self.code("member_levels", {"user": kid, "levels": {"lessons": 1}}, self.admin), 403)
        self.assertEqual(self.code("invite_create", {"label": "x", "levels": {"lessons": 1}}, self.admin), 403)
        self.assertEqual(self.code("invite_create", {"label": "x", "role": "admin"}, self.admin), 403)
        for t in (owner, me):
            self.assertEqual(self.code("member_levels", {"user": t, "levels": {"lessons": 2}}, self.admin), 403)
            self.assertEqual(self.code("member_remove", {"user": t}, self.admin), 403)
            self.assertEqual(self.code("member_reset", {"user": t}, self.admin), 403)
        self.call("member_levels", {"user": kid, "levels": {"money": 1}}, self.admin)
        self.assertEqual(self.levels(self.kid)["money"], 1)
        # كود الباسورد مايبقاش باب خلفي لصلاحية أعلى
        self.call("member_reset", {"user": kid}, self.admin)
        self.call("member_levels", {"user": kid, "levels": {"lessons": 2}}, self.owner)
        self.assertEqual(self.code("member_reset", {"user": kid}, self.admin), 403)
        # تعديل حاجة تانية مايشيلش اللي صاحب العيلة إداه
        self.call("member_levels", {"user": kid, "levels": {"money": 0}}, self.admin)
        self.assertEqual((self.levels(self.kid)["lessons"], self.levels(self.kid)["money"]), (2, 0))

    def test_bad_levels(self):
        kid = self.uid(self.kid)
        for lv in ({"money": 3}, {"money": "2"}, {"nope": 1}, {"money": True}, {"money": None}):
            self.assertEqual(self.code("member_levels", {"user": kid, "levels": lv}, self.owner), 400, lv)

    def test_personal_expenses_private(self):
        self.call("my_expense_add", {"amount": 70, "category": "سر"}, self.kid)
        for t in (self.owner, self.admin):
            self.assertNotIn("سر", json.dumps(self.state(t), ensure_ascii=False))
        eid = self.state(self.kid)["my_expenses"][0]["id"]
        self.call("my_expense_delete", {"id": eid}, self.owner)
        self.call("expense_delete", {"id": eid}, self.owner)
        self.assertEqual(len(self.state(self.kid)["my_expenses"]), 1)
        # مشتريات اللي مالوش في فلوس البيت تتحسب عليه هو
        self.call("items_add", {"items": [{"name": "لبن", "qty": 1, "unit": "حبة", "price": 40}]}, self.kid)
        self.assertEqual((len(self.state(self.kid)["my_expenses"]), self.state(self.owner)["expenses"]), (2, []))

    def test_private_request(self):
        self.call("post", {"kind": "request", "text": "سر", "target": self.uid(self.kid)}, self.owner)
        self.assertEqual(self.state(self.admin)["posts"], [])
        self.assertNotIn("سر", [n["body"] for n in self.call("notifications?after=0", None, self.admin)["items"]])
        pid = self.state(self.kid)["posts"][0]["id"]
        self.assertEqual(self.code("reply", {"id": pid, "answer": "x"}, self.admin), 404)
        self.call("request_done", {"id": pid}, self.kid)

    def test_remove_and_transfer(self):
        kid = self.uid(self.kid)
        self.call("my_expense_add", {"amount": 70, "category": "x"}, self.kid)
        self.call("member_remove", {"user": kid}, self.owner)
        self.assertEqual(self.code("state", None, self.kid), 401)
        fam = self.app.data(self.app.q("SELECT id FROM families")[0]["id"])
        self.assertEqual((fam.q("SELECT * FROM expenses"), fam.q("SELECT * FROM perms WHERE user=?", kid)), ([], []))
        self.assertEqual(self.code("account_delete", {"confirm": PW}, self.owner), 400)
        self.call("transfer", {"user": self.uid(self.admin)}, self.owner)
        self.assertEqual((self.state(self.admin)["me"]["role"], self.state(self.owner)["me"]["role"]), ("owner", "admin"))
        self.assertFalse(self.state(self.admin)["me"]["has_recovery"])
        self.call("account_delete", {"confirm": PW}, self.owner)
        self.assertEqual(len(self.state(self.admin)["people"]), 1)


class IsolationTest(Base):
    def test_two_families(self):
        """نفس الأرقام في عيلتين: محدش يوصل للتاني بأي طلب"""
        a, b = self.signup("omar", "أ")["token"], self.signup("sara", "ب")["token"]
        ka, kb = self.invite(a, "kida"), self.invite(b, "kidb")
        for t, w in ((a, "سرأ"), (b, "سرب")):
            self.call("cash_take", {"amount": 100}, t)
            self.call("expense_add", {"amount": 5, "category": w}, t)
            self.call("items_add", {"items": [{"name": w, "qty": 1, "unit": "حبة"}]}, t)
            self.call("shop_add", {"name": w}, t)
            self.call("recipe_save", {"name": w, "ingredients": [w]}, t)
            self.call("student_save", {"name": w, "slots": [], "fee": 1, "every_days": 30, "due": "2027-01-01"}, t)
            self.call("post", {"kind": "message", "text": w}, t)
        before = json.dumps(self.state(b), ensure_ascii=False)
        self.assertNotIn("سرأ", before)
        self.assertNotIn("سرب", json.dumps(self.state(a), ensure_ascii=False))
        bad = self.uid(kb)
        for act, d in (("member_remove", {"user": bad}), ("member_levels", {"user": bad, "levels": {"money": 0}}), ("member_reset", {"user": bad}),
                       ("member_role", {"user": bad, "role": "admin"}), ("transfer", {"user": bad}), ("post", {"kind": "request", "text": "x", "target": bad})):
            self.assertEqual(self.code(act, d, a), 404, act)
        self.call("invite_create", {"label": "x"}, b)
        self.call("invite_cancel", {"id": self.state(b)["invites"][0]["id"]}, a)
        self.assertEqual(len(self.state(b)["invites"]), 1)
        # مسح عيلة كاملة مايمسش التانية
        self.assertEqual(self.code("family_delete", {"confirm": "x"}, a), 403)
        self.assertEqual(self.call("family_delete", {"confirm": PW}, a), {"gone": True})
        self.assertEqual((self.code("state", None, a), self.code("state", None, ka)), (401, 401))
        self.assertEqual(len(list((Path(self.dir.name) / "families").glob("*.db"))), 1)
        after = self.state(b)
        self.assertEqual((len(after["people"]), after["cash"]["balance"], after["items"][0]["name"]), (2, 95, "سرب"))

    def test_many_families_few_open_files(self):
        with mock.patch.object(accounts, "OPEN_FILES", 3):
            ts = [self.signup(f"user{i}")["token"] for i in range(8)]
            for i, t in enumerate(ts):
                self.call("shop_add", {"name": f"n{i}"}, t)
            self.assertEqual([self.state(t)["shopping"][0]["name"] for t in ts], [f"n{i}" for i in range(8)])
            self.assertLessEqual(len(self.app.open), 3)


class BetaTest(Base):
    beta = "TEST-CODE"

    def test_beta_code(self):
        d = {"family": "x", "name": "x", "username": "omar", "password": PW}
        self.assertTrue(self.call("info")["beta"])
        self.assertEqual(self.code("signup", d), 403)
        self.call("signup", {**d, "beta": "test code"})


class TransportTest(Base):
    real_disk = True

    def test_http(self):
        web = Path(self.dir.name) / "web"
        web.mkdir()
        (web / "index.html").write_text("HOME")
        srv = ThreadingHTTPServer(("127.0.0.1", 0), server.handler(self.app, web.resolve()))
        threading.Thread(target=srv.serve_forever, kwargs={"poll_interval": .02}, daemon=True).start()
        self.addCleanup(srv.server_close)
        self.addCleanup(srv.shutdown)

        def get(path, method="GET", body=None):
            c = http.client.HTTPConnection("127.0.0.1", srv.server_port, timeout=20)
            c.request(method, path, body)
            r = c.getresponse()
            out = r.status, r.read()
            c.close()
            return out

        self.assertEqual(get("/"), (200, b"HOME"))
        for p in ("/../main.db", "/x/../../main.db", "/..\\main.db"):
            self.assertNotIn(b"SQLite", get(p)[1])
        self.assertEqual(get("/api/state")[0], 401)
        self.assertEqual(get("/api/login", "POST", b"[1]")[0], 400)
        self.assertEqual(get("/api/login", "POST", b"{bad")[0], 400)

    def test_deleted_words_leave_the_file(self):
        t = self.signup("omar")["token"]
        s = self.call("post", {"kind": "message", "text": "SECRET-WORDS"}, t)["state"]
        fid = self.app.q("SELECT family f FROM users")[0]["f"]
        self.assertIn(b"SECRET-WORDS", self.app.path(fid).read_bytes())
        self.call("post_delete", {"id": s["posts"][0]["id"]}, t)
        self.assertNotIn(b"SECRET-WORDS", self.app.path(fid).read_bytes())

    def test_privacy_page_is_open_to_everyone(self):
        code, headers, body = server.respond(self.app, None, "GET", "/privacy", {})
        self.assertEqual((code, headers["Content-Type"]), (200, "text/html; charset=utf-8"))
        self.assertIn("خصوصية بيانات العيلة", body.decode())
        # الأرقام المكتوبة للناس هي اللي الكود بيعملها
        for n in (f"{accounts.SESSION_DAYS} يوم", f"آخر {backup.KEEP}"):
            self.assertIn(n, body.decode())

    def test_wsgi(self):
        app = validator(server.wsgi(lambda: self.app))

        def call(path, body=None, token=None, length=None):
            env, raw, got = {}, b"" if body is None else json.dumps(body).encode(), {}
            setup_testing_defaults(env)
            env.update(PATH_INFO=path, REQUEST_METHOD="GET" if body is None else "POST", CONTENT_LENGTH=str(length or len(raw)))
            env["wsgi.input"] = io.BytesIO(raw)
            if token:
                env["HTTP_AUTHORIZATION"] = "Bearer " + token
            out = app(env, lambda status, headers, exc=None: got.update(s=int(status[:3])))
            data = json.loads(b"".join(out))
            out.close()
            return got["s"], data

        t = call("/api/signup", {"family": "x", "name": "x", "username": "omar", "password": PW})[1]["token"]
        self.assertEqual(call("/api/state", token=t)[1]["me"]["username"], "omar")
        self.assertEqual(call("/api/post", {}, t, length=10**8)[0], 413)


    def test_hosting_runs_on_cairo_time(self):
        with mock.patch.dict(os.environ), mock.patch.object(server.time, "tzset", create=True) as tzset:
            server.wsgi(lambda: self.app)
            self.assertEqual((os.environ["TZ"], tzset.call_count), ("Africa/Cairo", 1))
            server.wsgi(lambda: self.app, zone="Asia/Kuwait")
            self.assertEqual(os.environ["TZ"], "Asia/Kuwait")


class Watched(dict):
    """بيسجل الفعل قرا أنهي خانات"""
    read = set()

    def get(self, k, default=None):
        self.read.add(k)
        return super().get(k, default)

    def __getitem__(self, k):
        self.read.add(k)
        return super().__getitem__(k)

    def __contains__(self, k):
        self.read.add(k)
        return super().__contains__(k)


class JunkBase(Base):
    """أي كلام غريب يرجع غلط مفهوم، مش وقوع سيرفر"""

    def throw_junk(self, part):
        t = self.signup("omar", relation="dad")["token"]
        kid = self.invite(t, "mona", relation="daughter")
        junk = [None, "", "x", "5", -1, 0, 1, 10**40, float("inf"), float("nan"), [], {}, [1], {"a": 1}, [{"name": 1}], True, "\ud800"]
        good = {"text": "x", "name": "x", "title": "x", "icon": "x", "amount": 5, "qty": 1, "unit": "x", "category": "x", "fee": 5, "every_days": 30,
                "due": "2027-01-01", "slots": [{"day": 1, "time": "05:00"}], "kind": "other", "month": 1, "day": 1, "at": int(time.time()) + 999,
                "template": "khatma" if part == 1 else "chores", "member_level": 1, "section": "c1", "vote": "yes", "id": 1, "meal": "x", "goal": 3,
                "ingredients": ["x"], "minutes": 60, "open_on": f"{time.localtime().tm_year + 1}-01-01", "code": "ramadan", "part": 1,
                "user": 2, "target": 2, "person": 2, "year": 1990, "days": 5, "label": "x", "role": "member", "levels": {"money": 1}, "status": "yes",
                "answer": "x", "phone": "1", "every": 7, "once": True, "note": "x", "notes": "x", "place": "fridge", "points": 1, "min_qty": 1, "enabled": True, "daily": True,
                "where": "home", "on": True, "lat": 30.0, "lng": 31.0, "acc": 20, "battery": 50, "radius": 200, "home": True, "leave": True, "arrive": True, "kids": [2],
                "ask": "outing", "who": "x", "until": int(time.time()) + 3600, "reward": 1, "yes": True, "relation": "daughter", "driver": 1, "weekdays": [1], "time": "05:00",
                "date": time.strftime("%Y-%m-%d"), "recipe": 1, "sizes": {"top": "x"}, "jobs": ["x"],
                "items": [{"name": "x", "qty": 1, "unit": "x", "price": 5}], "ids": ["c1"], "photo": "x", "to_shopping": True, "confirm": PW, "token": "x"}
        self.call("section_add", good, t)
        real_act = accounts.App.act
        last = {0: ["transfer"], 1: ["member_remove"]}.get(part, [])  # دول بيغيّروا مين ليه إيه، فكل واحد في الآخر
        skip = ("logout", "account_delete", "family_delete", "password_change", "transfer", "member_remove")
        # sorted: كل جزء برنامج لوحده، وترتيب المجموعات بيتغير من برنامج للتاني، فمن غيرها طلبات بتقع بين الأجزاء
        for a in [x for x in [*family.ACTIONS, *sorted(accounts.App.MANAGE)] if x not in skip][part::3] + last:
            # بيانات العيلة بتتبني مرة بعد كل فعل، مش بعد كل طلب، وإلا الاختبار ياخد دقايق
            with mock.patch.object(accounts.App, "state", lambda *a: {}), \
                    mock.patch.object(accounts.App, "act", lambda app, token, name, d: real_act(app, token, name, Watched(d))):
                Watched.read = set()

                def send(what, body):
                    self.app.limit.hits.clear()
                    self.assertNotIn(self.code(a, body, kid if a in ("ask_add", "ask_cancel", "ask_back", "share_set", "location") else t), (401, 500), (a, what))

                send("good", good)
                for j in junk:
                    send(j, dict.fromkeys(good, j))
                # الباقي سليم وواحدة بس غريبة: بيوصل لأعمق مكان في الدالة. خانة الفعل مابيقراهاش مش هتفرق،
                # فبنجرب اللي بيقراه بس، وبنكمّل لو ظهرت خانات جديدة
                tried = set()
                while new := Watched.read - tried - {"_token"}:  # دي السيرفر اللي بيحطها
                    self.assertLessEqual(new, set(good), f"{a}: ضيف الخانات الجديدة في good")
                    tried |= new
                    for k in new:
                        for j in junk:
                            send((k, j), {**good, k: j})
            self.state(t)


class JunkFirstTest(JunkBase):
    def test(self):
        self.throw_junk(0)


class JunkSecondTest(JunkBase):
    def test(self):
        self.throw_junk(1)


class JunkThirdTest(JunkBase):
    def test(self):
        self.throw_junk(2)


class AgreementTest(Base):
    def test_app_and_server_share_a_number(self):
        self.assertEqual({self.call("info")["api"], self.state(self.signup("omar")["token"])["api"]}, {common.API})
        app = Path(__file__).resolve().parent.parent / "app/lib/store.dart"
        self.assertIn(f"const serverNeeds = {common.API};", app.read_text("utf-8"))
        names = sorted({*family.ACTIONS, *accounts.App.MANAGE, *accounts.App.PUBLIC})
        self.assertEqual((common.API, accounts.digest(names)[:8]), (3, "1759b68f"),
                         "الطلبات اتغيرت: زوّد API في common.py وserverNeeds في store.dart، وحط الرقم والبصمة الجداد هنا")


class OddRequestsTest(Base):
    def test_odd_requests(self):
        t = self.signup("omar")["token"]
        self.call("post", {"kind": "message", "text": "أهلا \ud83d"}, t)
        self.assertEqual(self.state(t)["posts"][0]["text"].strip(), "أهلا")
        self.assertEqual(self.call("post", {"kind": "message", "text": "أهلا 😀"}, t)["state"]["posts"][0]["text"], "أهلا 😀")
        for name in ("nope", "__class__", "", "state", "photo"):
            self.assertEqual(self.code(name, {}, t), 404)
        for q in ("photo?id=x", "photo?id=1", "photo", "memories?day=&id=", "memories?day=x&id=x", "notifications?after=x", "nope", "act"):
            self.assertIn(self.code(q, None, t), (400, 404), q)


if __name__ == "__main__":
    unittest.main()
