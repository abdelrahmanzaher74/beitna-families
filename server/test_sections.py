"""السيكشنز الجاهزة والكاستوم، وصلاحياتها."""
import datetime as dt
import json
import unittest

import custom
from test_bond import BondBase


class SectionsTest(BondBase):
    def add(self, template, level=1, by=None, **k):
        return self.call("section_add", {"title": "تجربة", "icon": "📌", "template": template, "member_level": level, **k}, by or self.a)["section"]

    def entries(self, t, sid):
        return self.state(t)["entries"].get(sid)

    def test_choose_at_signup(self):
        t = self.signup("sara", sections=["fridge", "shopping", "nope", 5])["token"]
        s = self.state(t)
        self.assertEqual([x["id"] for x in s["sections"]], ["fridge", "shopping"])
        self.assertNotIn("cash", s)
        self.assertEqual(self.code("cash_take", {"amount": 5}, t), 403)
        self.assertEqual([x["enabled"] for x in s["manage"]], [0, 1, 1, 0, 0])
        s = self.call("section_update", {"id": "money", "enabled": True, "title": "مصروف البيت", "icon": "💰"}, t)["state"]
        self.assertEqual([(x["id"], x["title"]) for x in s["sections"]][0], ("money", "مصروف البيت"))
        self.call("cash_take", {"amount": 5}, t)

    def test_disable_keeps_data(self):
        self.call("cash_take", {"amount": 100}, self.a)
        self.call("section_update", {"id": "money", "enabled": False}, self.a)
        self.assertNotIn("cash", self.state(self.a))
        s = self.call("section_update", {"id": "money", "enabled": True}, self.a)["state"]
        self.assertEqual(s["cash"]["balance"], 100)

    def test_list(self):
        sid = self.add("list", 2)
        self.call("entry_save", {"section": sid, "title": "خيمة", "person": self.ids[2], "amount": 5, "points": 5}, self.b)
        e = self.entries(self.c, sid)[0]
        self.assertEqual((e["title"], e["person"], e["amount"], e["points"], e["done"]), ("خيمة", self.ids[2], 0, 0, 0))
        self.assertIn("📌 تجربة: باسمك", self.news(self.c))
        self.assertNotIn("📌 تجربة: باسمك", self.news(self.a))
        for want in (1, 0):
            self.call("entry_done", {"id": e["id"]}, self.a)
            self.assertEqual(self.entries(self.a, sid)[0]["done"], want)

    def test_view_only_member(self):
        """بيشوف بس: يخلص اللي باسمه، ومايلمسش الباقي"""
        sid = self.add("chores", 1)
        for who, title in ((self.ids[2], "أوضتي"), (None, "الصالة"), (self.ids[1], "المطبخ")):
            self.call("entry_save", {"section": sid, "title": title, "person": who, "points": 10, "due": "2027-01-06", "every_days": 7}, self.a)
        ids = {e["title"]: e["id"] for e in self.entries(self.c, sid)}
        self.assertEqual(self.code("entry_save", {"section": sid, "title": "x"}, self.c), 403)
        for title in ("الصالة", "المطبخ"):
            self.assertEqual(self.code("entry_done", {"id": ids[title]}, self.c), 403)
        self.assertEqual(self.code("entry_delete", {"id": ids["أوضتي"]}, self.c), 403)
        self.assertEqual(self.code("entry_save", {"id": ids["أوضتي"], "title": "x"}, self.c), 403)
        s = self.call("entry_done", {"id": ids["أوضتي"]}, self.c)["state"]
        self.assertEqual(s["board"][sid], {str(self.ids[2]): 10})
        s = self.call("entry_undo", {"id": ids["أوضتي"]}, self.c)["state"]
        self.assertEqual((s["board"][sid], [e["due"] for e in s["entries"][sid]]), ({}, ["2027-01-06"] * 3))
        # مايرجّعش حاجة حد غيره خلصها
        self.call("entry_done", {"id": ids["أوضتي"]}, self.a)
        self.assertEqual(self.code("entry_undo", {"id": ids["أوضتي"]}, self.c), 403)

    def test_hidden_section(self):
        """مقفول عليه: مايشوفوش ومايوصلوش لمحتواه بالرقم"""
        sid = self.add("notes", 0, by=self.a)
        self.call("entry_save", {"section": sid, "title": "سر كبير"}, self.a)
        eid = self.entries(self.a, sid)[0]["id"]
        self.assertNotIn("سر كبير", json.dumps(self.state(self.b), ensure_ascii=False))
        for a in ("entry_save", "entry_done", "entry_delete", "entry_undo", "entry_qty"):
            self.assertEqual(self.code(a, {"id": eid, "title": "x", "qty": 1}, self.b), 404, a)
        self.assertEqual(self.code("entry_save", {"section": sid, "title": "x"}, self.b), 403)
        # ولا باسم سيكشن جاهز
        self.assertEqual(self.code("entry_save", {"section": "money", "title": "x"}, self.a), 404)

    def test_new_member_gets_section_level(self):
        a, b = self.add("notes", 1), self.add("notes", 0)
        code = self.call("invite_create", {"label": "x"}, self.a)["code"]
        c = self.add("notes", 2)  # اتعمل بعد الدعوة وقبل الدخول
        self.app.limit.hits.clear()
        t = self.call("join", {"code": code, "name": "x", "username": "late", "password": "correct horse"})["token"]
        lv = self.levels(t)
        self.assertEqual((lv.get(a), lv.get(b), lv.get(c)), (1, None, 2))

    def test_payments_schedule(self):
        """قسط متأخر بيتدفع مرة مرة، ويوم 31 يرجع 31"""
        sid = self.add("payments", 1)
        self.call("entry_save", {"section": sid, "title": "قسط", "amount": 500, "due": "2026-10-31", "every_days": 30}, self.a)
        eid, dues = self.entries(self.a, sid)[0]["id"], []
        for _ in range(4):
            dues.append(self.call("entry_done", {"id": eid}, self.a)["state"]["entries"][sid][0]["due"])
        self.assertEqual(dues, ["2026-11-30", "2026-12-31", "2027-01-31", "2027-02-28"])
        self.call("entry_save", {"id": eid, "title": "قسط العربية", "amount": 600, "due": "2027-02-28", "every_days": 30}, self.a)
        s = self.call("entry_done", {"id": eid}, self.a)["state"]["entries"][sid][0]
        self.assertEqual((s["due"], [x["amount"] for x in s["log"]]), ("2027-03-31", [600, 500, 500, 500, 500]))
        self.assertEqual(self.call("entry_undo", {"id": eid}, self.a)["state"]["entries"][sid][0]["due"], "2027-02-28")

    def test_missed_chore_catches_up(self):
        sid = self.add("chores", 2)
        self.call("entry_save", {"section": sid, "title": "غسيل", "due": "2026-12-01", "every_days": 7, "points": 5}, self.a)
        e = self.call("entry_done", {"id": self.entries(self.a, sid)[0]["id"]}, self.b)["state"]["entries"][sid][0]
        self.assertEqual(e["due"], "2027-01-12")  # بعد النهاردة، مش كل اللي فات

    def test_late_words(self):
        """بنفكّر كل 3 أيام تأخير، والعدد مكتوب صح"""
        sid = self.add("dates", 1)
        self.call("entry_save", {"section": sid, "title": "سنان", "due": "2027-01-04"}, self.a)
        said, after = "", 0
        for day in range(7, 17):
            self.at(2027, 1, day, 10)
            got = self.call(f"notifications?after={after}", None, self.b)
            said, after = said + json.dumps(got, ensure_ascii=False), got["last"]
        self.assertEqual([w for w in ("متأخر 3 أيام", "متأخر 4", "متأخر 9 أيام", "متأخر 12 يوم") if w in said], ["متأخر 3 أيام", "متأخر 9 أيام", "متأخر 12 يوم"])

    def test_one_time(self):
        sid = self.add("dates", 2)
        self.call("entry_save", {"section": sid, "title": "دكتور", "due": "2027-01-07"}, self.a)
        eid = self.entries(self.a, sid)[0]["id"]
        self.assertEqual(self.call("entry_done", {"id": eid}, self.a)["state"]["entries"][sid][0]["done"], 1)
        self.assertEqual(self.code("entry_done", {"id": eid}, self.a), 400)
        self.assertEqual(self.call("entry_undo", {"id": eid}, self.a)["state"]["entries"][sid][0]["done"], 0)

    def test_stock(self):
        sid = self.add("stock", 1)
        self.call("entry_save", {"section": sid, "title": "بنادول", "qty": 3, "unit": "شريط", "min_qty": 1, "due": "2027-01-10"}, self.a)
        eid = self.entries(self.a, sid)[0]["id"]
        self.call("entry_qty", {"id": eid, "qty": 2}, self.a)
        self.assertNotIn("بنادول قرب يخلص", self.news(self.b))
        for q in (1, 0):
            self.call("entry_qty", {"id": eid, "qty": q}, self.a)
        self.assertEqual(self.news(self.b).count("بنادول قرب يخلص"), 1)
        self.at(2027, 1, 7, 10)
        self.assertIn("📌 بنادول", self.news(self.b))
        self.assertIn("صلاحيته بتخلص بعد 3 أيام", json.dumps(self.call("notifications?after=0", None, self.b), ensure_ascii=False))
        self.assertEqual(self.code("entry_qty", {"id": eid, "qty": -1}, self.a), 400)
        self.assertEqual(self.code("entry_done", {"id": eid}, self.a), 400)

    def test_due_notices(self):
        hidden, open_ = self.add("payments", 0), self.add("dates", 1)
        self.call("entry_save", {"section": hidden, "title": "قسط سري", "amount": 5, "due": "2027-01-08"}, self.a)
        self.call("entry_save", {"section": open_, "title": "سباك", "due": "2027-01-08"}, self.a)
        self.call("entry_save", {"section": open_, "title": "دكتور", "due": "2027-01-08", "person": self.ids[2]}, self.a)
        self.at(2027, 1, 7, 10)
        got = {k: [n for n in self.news(t) if n.startswith("📌 ") and "باسمك" not in n] for k, t in (("a", self.a), ("b", self.b), ("c", self.c))}
        self.assertEqual({k: sorted(v) for k, v in got.items()}, {"a": ["📌 سباك", "📌 قسط سري"], "b": ["📌 سباك"], "c": ["📌 دكتور", "📌 سباك"]})

    def test_admin_only_touches_his_sections(self):
        self.call("member_role", {"user": self.ids[1], "role": "admin"}, self.a)
        mine, private = self.add("notes", 1, by=self.b), self.add("notes", 0, by=self.a)
        self.assertEqual(self.code("section_add", {"title": "x", "icon": "x", "template": "notes", "member_level": 1}, self.c), 403)
        for a in ("section_update", "section_delete"):
            self.assertEqual(self.code(a, {"id": private, "title": "x"}, self.b), 403, a)
            self.assertEqual(self.code(a, {"id": mine, "title": "x"}, self.c), 403, a)
        self.assertEqual(self.code("section_update", {"id": "lessons", "enabled": False}, self.b), 403)
        self.call("section_update", {"id": mine, "title": "جديد"}, self.b)
        self.call("section_delete", {"id": mine}, self.a)
        self.assertNotIn(mine, self.levels(self.b))
        self.assertEqual(self.code("section_delete", {"id": "money"}, self.a), 400)

    def test_khatma(self):
        sid = self.add("khatma", 2)
        part = lambda n, t, do="part_take": self.call(do, {"section": sid, "part": n}, t)["state"]["khatma"][sid]
        self.assertEqual(part(5, self.b), {"round": 1, "parts": {"5": [self.ids[1], 0]}})
        self.assertEqual(self.raw("part_take", {"section": sid, "part": 5}, self.c), (400, {"error": "الجزء ده مع mona"}))
        self.assertEqual(self.code("part_done", {"section": sid, "part": 5}, self.a), 400)
        self.assertEqual(part(5, self.a)["parts"], {})  # المسؤول رجّعه
        part(5, self.b, "part_done")
        self.assertEqual(self.code("part_take", {"section": sid, "part": 5}, self.a), 400)  # اتقرا خلاص
        self.assertEqual(part(5, self.b, "part_done")["parts"]["5"], [self.ids[1], 0])
        for bad in (0, 31, "x"):
            self.assertEqual(self.code("part_take", {"section": sid, "part": bad}, self.a), 400)
        self.assertEqual(self.code("entry_save", {"section": sid, "title": "x"}, self.a), 400)
        for i in range(1, 31):
            last = part(i, self.b if i == 5 else self.a, "part_done")
        self.assertEqual(last, {"round": 2, "parts": {}})
        self.assertEqual(self.news(self.c).count("ختمتوا القرآن سوا 🤲"), 1)
        self.assertEqual(self.code("part_take", {"section": self.add("list"), "part": 1}, self.a), 400)

    def test_khatma_needs_permission(self):
        sid = self.add("khatma", 1)
        self.assertEqual(self.code("part_take", {"section": sid, "part": 1}, self.b), 403)
        self.assertIn(sid, self.state(self.b)["khatma"])
        self.call("section_update", {"id": sid, "enabled": False}, self.a)
        self.assertNotIn(sid, self.state(self.a)["khatma"])

    def test_deleted_section_leaves_nothing(self):
        """سيكشن جديد ماياخدش محتوى أو صلاحيات واحد اتمسح"""
        old = self.add("chores", 2)
        self.call("entry_save", {"section": old, "title": "x", "points": 5}, self.a)
        self.call("entry_done", {"id": self.entries(self.a, old)[0]["id"]}, self.a)
        self.call("section_delete", {"id": old}, self.a)
        fam = next(iter(self.app.open.values()))
        for t in ("entries", "entry_log"):
            self.assertEqual(fam.q(f"SELECT * FROM {t}"), [])
        new = self.add("chores", 0)
        self.assertNotEqual(new, old)
        self.assertNotIn(new, self.levels(self.b))

    def test_order_and_limits(self):
        sid = self.add("notes")
        ids = [x["id"] for x in self.state(self.a)["manage"]]
        want = [sid, *[x for x in ids if x != sid]]
        self.assertEqual([x["id"] for x in self.call("section_order", {"ids": want}, self.a)["state"]["manage"]], want)
        for bad in (ids[:-1], ids + ["x"], ids[:-1] + ["x"], ids[:-1] + ids[:1]):
            self.assertEqual(self.code("section_order", {"ids": bad}, self.a), 400)
        for _ in range(custom.MAX_SECTIONS - 1):
            self.add("notes")
        self.assertEqual(self.code("section_add", {"title": "x", "icon": "x", "template": "notes", "member_level": 1}, self.a), 400)

    def test_admin_manages_what_they_see(self):
        t = self.invite(self.a, "admin", role="admin")
        secret, mine = self.add("notes", 0, title="هدية عيد ميلاد"), self.add("list", 1, by=t, title="السفر")
        self.assertNotIn("هدية عيد ميلاد", json.dumps(self.state(t), ensure_ascii=False))
        self.assertNotIn("هدية عيد ميلاد", self.raw("invite_create", {"label": "x", "levels": {secret: 1}}, t)[1]["error"])
        seen = lambda t: [x["id"] for x in self.state(t)["manage"]]
        self.assertEqual([x for x in seen(self.a) if x not in seen(t)], ["lessons", secret])  # الحصص مقفولة على المسؤول من الأول
        # بيرتّب اللي شايفه، والمخفي عنه بيفضل مكانه
        place = seen(self.a).index(secret)
        want = [mine, *[x for x in seen(t) if x != mine]]
        self.call("section_order", {"ids": want}, t)
        self.assertEqual((seen(t), seen(self.a).index(secret)), (want, place))
        self.assertEqual(self.code("section_order", {"ids": seen(self.a)}, t), 400)
        # اللي قفله يعرف يفتحه تاني
        for on in (False, True):
            s = self.call("section_update", {"id": mine, "enabled": on}, t)["state"]
            self.assertIn((mine, int(on), True), [(x["id"], x["enabled"], x["edit"]) for x in s["manage"]])


if __name__ == "__main__":
    unittest.main()
