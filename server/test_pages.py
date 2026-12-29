"""الصفحات اللي بتتفتح في المتصفح من غير التطبيق: كتاب العيلة ومسح الحساب."""
import base64
import re
import unittest
from unittest import mock

import accounts
import pages
import server
from test_accounts import PW, Base
from test_bond import BondBase, jpeg


class BookTest(BondBase):
    def get(self, path):
        code, headers, body = server.respond(self.app, None, "GET", path, {})
        return code, headers, body if headers["Content-Type"] == "image/jpeg" else body.decode()

    def link(self, t, year=2027):
        return self.call("book_link", {"year": year}, t)["path"]

    def book(self, t, year=2027):
        code, _, body = self.get(self.link(t, year))
        self.assertEqual(code, 200)
        return body

    def memory(self, t, text="", day="2027-01-02", photo=True):
        d = {"text": text, "day": day, **({"photo": base64.b64encode(jpeg()).decode()} if photo else {})}
        return self.call("memory_add", d, t)["state"]["memories"][0]["id"]

    def test_the_year_in_one_page(self):
        self.memory(self.a, "يوم البحر")
        self.memory(self.b, "كحك العيد", "2026-12-30", photo=False)
        self.call("thanks_add", {"target": self.ids[1], "text": "على الغدا"}, self.a)
        for t in (self.a, self.b):
            self.call("answer", {"text": "إجابة سوا"}, t)
            self.call("gather_set", {"status": "yes"}, t)
        self.call("capsule_add", {"text": "سر للمستقبل", "open_on": "2027-01-08"}, self.a)
        now = self.book(self.b)
        for here in ("عيلة", "2027", "يناير", "يوم البحر", "omar، 2 يناير", "«على الغدا»", "omar لـmona", "أكلنا سوا</td><td>1<"):
            self.assertIn(here, now)
        # سنة تانية، وإجابات النهاردة اللي لسه مقفولة على اللي ماجاوبش، ورسالة لسه يومها ماجاش
        for no in ("كحك العيد", "إجابة سوا", "سر للمستقبل"):
            self.assertNotIn(no, now)
        self.assertIn("كحك العيد", self.book(self.b, 2026))
        self.assertEqual(self.state(self.b)["books"], [2027, 2026])
        self.next_day(2)
        later = self.book(self.b)
        self.assertIn("إجابة سوا", later)
        self.assertIn("سر للمستقبل", later)

    def test_family_words_are_never_code(self):
        bad = "<script>alert(1)</script><img src=x onerror=y>\"'&"
        self.call("rename_me", {"name": "<b>x</b>"}, self.a)
        self.call("family_rename", {"name": "<i>بيت</i>"}, self.a)
        self.memory(self.a, bad)
        self.call("thanks_add", {"target": self.ids[1], "text": bad}, self.a)
        self.call("question_ask", {"text": bad}, self.a)
        for day in range(3):  # السؤال اللي كتبوه بييجي عليه الدور
            for t in (self.a, self.b):
                self.call("answer", {"text": bad}, t)
            self.next_day()
        self.call("capsule_add", {"text": bad, "open_on": self.clock.date().replace(day=self.clock.day + 1).isoformat()}, self.a)
        self.next_day()
        path = self.link(self.a)
        code, headers, body = self.get(path)
        self.assertEqual(code, 200)
        self.assertGreater(body.count("&lt;script&gt;"), 5)
        for no in ("<script>", "<img src=x", "<b>", "<i>"):
            self.assertNotIn(no, body)
        nonce = re.findall(r'<script nonce="([^"]+)">', body)
        self.assertEqual(len(nonce), 1)
        policy = headers["Content-Security-Policy"]
        self.assertIn(f"script-src 'nonce-{nonce[0]}';", policy)
        self.assertIn("default-src 'none'", policy)
        self.assertNotIn("unsafe-inline'; img", policy.split("script-src")[1])

    def test_only_the_link_opens_it(self):
        mid = self.memory(self.a, "البحر")
        path = self.link(self.c)
        self.assertEqual(self.get(f"{path}/{mid}.jpg")[::2], (200, jpeg()))
        for wrong in ("/book/", "/book/x", f"/book/x/{mid}.jpg", f"{path}/99.jpg", f"{path}/x.jpg", f"{path}/١.jpg", f"{path}/{'9' * 30}.jpg", f"{path}/../x"):
            code, headers, body = self.get(wrong)
            self.assertEqual(code, 404, wrong)
            self.assertNotIn("البحر", body)
        # كود الكتاب مابيدخلش الحساب، ورمز الدخول مابيفتحش كتاب
        self.assertEqual(self.code("state", None, path.split("/")[2]), 401)
        self.assertEqual(self.get("/book/" + self.a)[0], 404)
        self.assertEqual(self.code("book_link", {"year": 2027}, "x"), 401)
        # الكود نفسه مش متخزن
        self.assertNotIn(path.split("/")[2], str(self.app.books))
        # عيلة تانية بنفس أرقام الذكريات
        other = self.signup("stranger", "ناس تانية")["token"]
        theirs = self.link(other)
        self.assertNotIn("البحر", self.get(theirs)[2])
        self.assertEqual(self.get(f"{theirs}/{mid}.jpg")[0], 404)

    def test_the_link_ends(self):
        mid = self.memory(self.a, "البحر")
        old, gone = self.link(self.a), self.link(self.c)
        self.call("member_remove", {"user": self.ids[2]}, self.a)
        self.assertEqual((self.get(gone)[0], self.get(old)[0]), (404, 200))
        real = accounts.time.time
        with mock.patch.object(accounts.time, "time", lambda: real() + 3601):
            self.assertEqual((self.get(old)[0], self.get(f"{old}/{mid}.jpg")[0]), (404, 404))
            self.link(self.a)
            self.assertEqual(len(self.app.books), 1)  # القديم اتنضف

    def test_ready_on_new_year(self):
        ready = "كتاب 2027 جاهز 📖"
        other = self.signup("stranger")["token"]
        self.at(2027, 12, 30, 12)
        self.memory(self.a, "آخر السنة", "2027-12-30")
        self.at(2027, 12, 31, 12)
        self.assertNotIn(ready, self.news(self.b))
        self.at(2028, 1, 1, 10)
        self.assertEqual([self.news(t).count(ready) for t in (self.a, self.b, other)], [1, 1, 0])  # التانية مالهاش كتاب
        self.next_day()
        self.assertEqual(self.news(self.b).count(ready), 1)

    def test_years(self):
        for bad in (1999, 2028, "x", None):
            self.assertEqual(self.code("book_link", {"year": bad}, self.a), 400, bad)
        self.assertIn("لسه مفيهاش حاجة", self.book(self.a))
        self.assertEqual(self.state(self.a)["books"], [])


class PagesTest(Base):
    def test_delete_page_calls_real_actions(self):
        code, headers, body = server.respond(self.app, None, "GET", "/delete", {})
        page = body.decode()
        self.assertEqual((code, headers["Content-Type"]), (200, "text/html; charset=utf-8"))
        self.assertIn("connect-src 'self'", headers["Content-Security-Policy"])
        self.assertIn("frame-ancestors 'none'", headers["Content-Security-Policy"])
        for name in ("login", "account_delete", "family_delete", "logout"):
            self.assertIn(name, page)
            self.assertIn(name, self.app.PUBLIC | self.app.MANAGE)

    def test_what_the_page_does(self):
        """نفس الطلبات اللي الصفحة بتبعتها، بالترتيب"""
        owner = self.signup("omar")["token"]
        self.invite(owner, "mona")
        login = lambda u, pw=PW: self.raw("login", {"username": u, "password": pw})
        t = login("mona")[1]["token"]
        self.assertEqual(self.raw("account_delete", {"confirm": PW}, t), (200, {"gone": True}))
        self.assertEqual(login("mona")[0], 401)
        t = login("omar")[1]["token"]
        self.assertEqual(self.code("account_delete", {"confirm": PW}, t), 400)
        self.assertEqual(self.raw("family_delete", {"confirm": PW}, t), (200, {"gone": True}))
        self.assertEqual((login("omar")[0], self.code("state", None, owner)), (401, 401))

    def test_a_broken_page_hides_its_address(self):
        with mock.patch.object(pages, "headers", side_effect=RuntimeError("SECRET")), mock.patch("builtins.print") as log:
            code, _, body = server.respond(self.app, None, "GET", "/book/SECRET-CODE", {})
        self.assertEqual(code, 500)
        self.assertNotIn("SECRET", str(log.call_args_list) + body.decode())


if __name__ == "__main__":
    unittest.main()
