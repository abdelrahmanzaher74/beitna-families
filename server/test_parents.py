"""ماما وبابا والأولاد: مين يشوف إيه، والمكان، والطلبات، والمصروف."""
import datetime as dt
import json
import sqlite3
import unittest

import accounts
from test_accounts import Base
from test_bond import BondBase

HOME = {"lat": 30.0444, "lng": 31.2357}


def north(m, acc=20, **k):
    """نقطة على بعد m متر من البيت"""
    return {"lat": round(HOME["lat"] + m / 111_195, 6), "lng": HOME["lng"], "acc": acc, **k}


class FamilyBase(BondBase):
    def setUp(self):
        super().setUp()
        for uid, r in zip(self.ids, ("dad", "mom", "son")):
            self.call("member_relation", {"user": uid, "relation": r}, self.a)
        self.d = self.invite(self.a, "laila", relation="daughter")
        self.t = self.invite(self.a, "teta", relation="grandma")
        self.ids += [self.uid(self.d), self.uid(self.t)]
        self.kid, self.girl = str(self.ids[2]), str(self.ids[3])
        self.read()

    def read(self):
        """اللي فات اتقرا"""
        self.seen = {t: self.call("notifications", None, t)["last"] for t in (self.a, self.b, self.c, self.d, self.t)}

    def fresh(self, t, body=False):
        got = self.call(f"notifications?after={self.seen[t]}", None, t)["items"] if self.seen[t] else self.call("notifications?after=0", None, t)["items"]
        return [n["body"] for n in got] if body else [n["title"] for n in got]

    def later(self, **k):
        self.clock += dt.timedelta(**k)

    def go(self, m, t=None, **k):
        self.app.limit.hits.clear()
        return self.call("location", north(m, **k), t or self.c)

    def place(self, by=None, **k):
        good = {"name": "البيت", "icon": "🏠", **HOME, "radius": 200, "home": True, "leave": True, "arrive": True}
        return self.call("place_save", {**good, **k}, by or self.b)["state"]["places"]


class RelationTest(Base):
    def test_who_is_who(self):
        dad = self.signup("omar", relation="dad")["token"]
        self.assertEqual(self.state(dad)["me"]["relation"], "dad")
        self.assertEqual(self.code("signup", {"family": "x", "name": "x", "username": "sara", "password": "correct horse", "relation": "king"}), 400)
        admin = self.invite(dad, "uncle", role="admin", relation="man")
        code = self.call("invite_create", {"label": "منى", "relation": "mom"}, dad)["code"]
        self.assertEqual(self.call("invite_info", {"code": code})["relation"], "mom")
        self.assertEqual(self.state(dad)["invites"][0]["relation"], "mom")
        # ماما وبابا بيشوفوا مكان الأولاد، فصاحب العيلة بس اللي يضيفهم أو يلغي دعوتهم
        self.assertEqual(self.code("invite_create", {"label": "x", "relation": "mom"}, admin), 403)
        self.assertEqual(self.code("invite_cancel", {"id": self.state(dad)["invites"][0]["id"]}, admin), 403)
        kid = self.invite(admin, "kid", relation="son")
        for t in (admin, kid):
            self.assertEqual(self.code("member_relation", {"user": self.uid(t), "relation": "dad"}, t), 403)
        self.call("member_relation", {"user": self.uid(admin), "relation": None}, dad)
        self.assertEqual([p["relation"] for p in self.state(kid)["people"]], ["dad", None, "son"])

    def test_old_data_gets_the_new_column(self):
        self.app.close()
        db = sqlite3.connect(self.app.folder / "main.db")
        for t in ("users", "invites"):
            db.execute(f"ALTER TABLE {t} DROP COLUMN relation")
        db.commit()
        db.close()
        for _ in range(2):
            self.app = accounts.App(self.dir.name)
            self.addCleanup(self.app.close)
        self.assertIsNone(self.state(self.signup("omar")["token"])["me"]["relation"])


class WhereTest(FamilyBase):
    def test_only_the_child_turns_it_on_and_only_parents_see(self):
        for t in (self.a, self.b, self.t):
            self.assertEqual(self.code("share_set", {"on": True}, t), 403)
        self.assertEqual(self.go(0), {"on": False})  # ماشغّلهاش، فمفيش حاجة بتتحفظ
        self.assertEqual(self.state(self.a)["track"], {})
        self.call("share_set", {"on": True}, self.c)
        self.assertEqual((self.fresh(self.a), self.fresh(self.b), self.fresh(self.d), self.fresh(self.t)), (["kid شغّل مشاركة المكان"], ["kid شغّل مشاركة المكان"], [], []))
        self.assertEqual(self.go(40, battery=61), {"on": True})
        for t in (self.a, self.b, self.c):
            got = self.state(t)["track"][self.kid]
            self.assertEqual((got["lat"], got["battery"], got["at"]), (north(40)["lat"], 61, int(self.clock.timestamp())))
        for t in (self.d, self.t):  # أخته وتيتة لأ
            s = self.state(t)
            self.assertEqual((s["track"], s["moves"], s["where"], s["places"]), ({}, [], {}, []))
            self.assertNotIn(str(HOME["lng"]), json.dumps(s))
        # محدش غيره يقفلها، ولما يقفلها كل حاجة بتتمسح
        self.read()
        self.call("share_set", {"on": False}, self.a)
        self.assertIn(self.kid, self.state(self.a)["track"])
        self.call("share_set", {"on": False}, self.c)
        fam = next(iter(self.app.open.values()))
        self.assertEqual((self.state(self.a)["track"], fam.q("SELECT * FROM points"), self.go(5)), ({}, [], {"on": False}))
        self.assertEqual(self.fresh(self.b), ["kid قفل مشاركة المكان"])
        self.call("share_set", {"on": True}, self.d)
        self.assertEqual(self.fresh(self.b)[-1], "laila شغّلت مشاركة المكان")

    def test_needs_a_parent(self):
        for uid in self.ids[:2]:
            self.call("member_relation", {"user": uid, "relation": None}, self.a)
        self.assertEqual(self.code("share_set", {"on": True}, self.c), 400)
        self.assertEqual(self.code("ask_add", {"ask": "money", "title": "x", "amount": 5}, self.c), 400)

    def test_leaving_and_arriving(self):
        self.assertEqual(self.code("place_save", {"name": "x", "icon": "x", **HOME, "radius": 200}, self.c), 403)
        self.place()
        self.call("share_set", {"on": True}, self.c)
        self.read()
        self.go(30)
        self.assertEqual((self.fresh(self.a), self.state(self.a)["where"][self.kid]["kind"]), ([], "home"))  # أول نقطة مش خبر
        for far, acc in ((230, 60), (900, 2000), (190, 900)):  # مش متأكدين: مانقلقش حد
            self.later(minutes=3)
            self.go(far, acc=acc)
        self.assertEqual(self.fresh(self.a), [])
        self.later(minutes=3)
        self.go(400)
        self.later(minutes=3)
        self.go(700)
        self.assertEqual((self.fresh(self.a), self.fresh(self.b), self.fresh(self.c), self.fresh(self.d)), (["kid خرج من البيت"], ["kid خرج من البيت"], [], []))
        self.assertEqual(self.fresh(self.a, body=True), ["الساعة 12:12 م. افتح الخريطة وشوف المكان دلوقتي"])
        self.assertEqual([n["urgent"] for n in self.call("notifications?after=0", None, self.a)["items"]][-1], 1)
        self.assertEqual(self.state(self.a)["where"][self.kid]["kind"], "out")
        self.later(minutes=30)
        self.go(10)
        self.assertEqual(self.fresh(self.a)[-1], "kid وصل البيت 🏠")
        self.assertEqual([m["out"] for m in self.state(self.a)["moves"]], [0, 1])
        self.assertEqual(len(self.state(self.c)["moves"]), 2)
        self.next_day(8)
        self.assertEqual(self.state(self.a)["moves"], [])
        # صفحة الخصوصية بتقول 7 أيام، والإشعارات فيها نفس الكلام
        fam = next(iter(self.app.open.values()))
        self.assertNotIn("خرج من البيت", "".join(fam.db.iterdump()))

    def test_school_and_wide_zone(self):
        self.place()
        self.place(name="المدرسة", icon="🏫", **{k: north(2000)[k] for k in ("lat", "lng")}, home=False, arrive=True, leave=False, kids=[int(self.girl)])
        places = self.place(name="المنطقة", icon="🏘️", radius=5000, home=False, arrive=False)
        self.assertEqual([p["name"] for p in places], ["البيت", "المدرسة", "المنطقة"])
        self.assertEqual([p["name"] for p in self.state(self.c)["places"]], ["البيت", "المنطقة"])  # كل واحد بيعرف اللي يخصه
        self.assertEqual(self.code("place_save", {"name": "x", "icon": "x", **HOME, "radius": 200, "kids": [self.ids[0]]}, self.a), 404)
        for t in (self.c, self.d):
            self.call("share_set", {"on": True}, t)
            self.go(0, t)
        self.read()
        self.later(minutes=20)
        for t in (self.c, self.d):
            self.go(2000, t)
        self.assertEqual(self.fresh(self.a), ["kid خرج من البيت", "laila خرجت من البيت", "laila وصلت المدرسة 🏫"])
        self.assertEqual({k: v["label"] for k, v in self.state(self.a)["where"].items()}, {self.kid: "المنطقة", self.girl: "المدرسة"})
        self.later(minutes=20)
        self.go(9000)
        self.assertEqual(self.fresh(self.a)[-1], "kid خرج من المنطقة")
        # نقل النطاق بيتحسب من جديد من غير إنذار كداب
        self.read()
        zone = self.state(self.a)["places"][0]
        self.call("place_save", {**zone, "radius": 3000}, self.a)
        self.assertEqual((self.fresh(self.a), self.state(self.a)["where"][self.girl]["kind"]), ([], "home"))
        self.call("place_delete", {"id": zone["id"]}, self.a)
        self.assertEqual(self.state(self.a)["where"][self.girl]["label"], "المدرسة")

    def test_odd_points(self):
        self.place()
        self.call("share_set", {"on": True}, self.c)
        now = int(self.clock.timestamp())
        self.go(0, at=now + 9999)  # ساعة الموبايل سابقة
        self.assertEqual(self.state(self.a)["track"][self.kid]["at"], now)
        self.go(500, at=now - 600)  # نقطة قديمة وصلت متأخر
        self.assertEqual(self.state(self.a)["track"][self.kid]["lat"], HOME["lat"])
        for bad in ({"lat": 91}, {"lng": "31"}, {"lat": None}, {"lat": float("nan")}, {"battery": 101}, {"acc": None}):
            self.assertEqual(self.code("location", {**north(0), **bad}, self.c), 400, bad)
        self.app.limit.hits.clear()
        self.assertEqual({self.code("location", north(0), self.c) for _ in range(241)}, {200, 429})
        self.later(hours=4)
        s = self.state(self.a)
        self.assertEqual((s["where"], s["track"][self.kid]["at"]), ({}, now))  # قديمة: مابنقولش هو فين، بس بنقول آخر مرة إمتى

    def test_by_hand(self):
        self.call("status_set", {"where": "out", "label": "الشغل"}, self.a)
        self.assertEqual(self.state(self.d)["where"][str(self.ids[0])], {"kind": "out", "label": "الشغل", "at": int(self.clock.timestamp())})
        self.assertEqual(self.fresh(self.b), [])
        self.call("status_set", {"where": "way"}, self.a)
        self.call("status_set", {"where": "way"}, self.a)
        self.assertEqual((self.fresh(self.b), self.fresh(self.a)), (["omar في السكة 🚗"], []))
        self.call("status_set", {"where": "home"}, self.a)
        self.call("status_set", {"where": "home"}, self.d)
        self.assertEqual((self.fresh(self.b)[1:], len(self.fresh(self.t))), (["laila وصلت البيت 🏠"], 1))  # رجوع الأولاد لماما وبابا بس
        self.later(hours=13)
        self.assertEqual(self.state(self.b)["where"], {})
        self.call("status_set", {"where": "home"}, self.a)
        self.call("status_set", {"where": ""}, self.a)
        self.assertEqual(self.state(self.b)["where"], {})
        self.assertEqual(self.code("status_set", {"where": "moon"}, self.a), 400)

    def test_map_beats_a_wrong_word(self):
        self.place()
        self.call("share_set", {"on": True}, self.c)
        self.go(900)
        self.read()
        self.later(minutes=1)
        self.call("status_set", {"where": "home"}, self.c)
        self.assertEqual(self.fresh(self.a), [])  # الخريطة بتقول برا
        self.later(minutes=5)
        self.go(900)
        self.assertEqual((self.state(self.a)["where"][self.kid]["kind"], self.state(self.d)["where"][self.kid]["kind"]), ("out", "home"))
        self.call("status_set", {"where": "way"}, self.c)
        self.later(minutes=5)
        self.go(800)
        self.assertEqual(self.state(self.a)["where"][self.kid]["kind"], "way")

    def test_new_parent_and_leaving(self):
        self.place(kids=[int(self.kid)])
        self.call("share_set", {"on": True}, self.c)
        self.go(10)
        self.invite(self.a, "step", relation="mom")
        self.call("member_relation", {"user": self.ids[4], "relation": "dad"}, self.a)
        self.call("member_relation", {"user": self.ids[4], "relation": "mom"}, self.a)  # كان شايف فعلًا
        self.assertEqual(self.fresh(self.c), ["step بقت تقدر تشوف مكانك", "teta بقى يقدر يشوف مكانك"])
        self.call("member_relation", {"user": self.ids[2], "relation": "man"}, self.a)
        self.assertEqual((self.state(self.a)["track"], self.code("share_set", {"on": True}, self.c)), ({}, 403))
        self.call("member_remove", {"user": self.ids[2]}, self.a)
        self.assertEqual(self.state(self.a)["places"], [])  # نطاق كان ليه لوحده

    def test_help(self):
        self.call("help_call", {"text": "العجلة نامت", **north(500)}, self.d)
        self.call("help_call", {}, self.d)
        self.assertEqual([len(self.fresh(t)) for t in (self.a, self.b, self.c, self.d, self.t)], [1, 1, 1, 0, 1])
        self.assertEqual((self.fresh(self.a), self.call("notifications?after=0", None, self.a)["items"][-1]["urgent"]), (["🆘 laila محتاجة مساعدة دلوقتي"], 1))
        h = self.state(self.c)["helps"][0]
        self.assertEqual((h["text"], h["lat"]), ("العجلة نامت", north(500)["lat"]))
        for _ in range(2):
            self.call("help_seen", {"id": h["id"]}, self.b)
        self.assertEqual((self.fresh(self.d), self.state(self.a)["helps"][0]["seen"]), (["mona شافت رسالتك"], [self.ids[1]]))
        self.call("help_seen", {"id": h["id"]}, self.d)
        self.assertEqual((self.state(self.a)["helps"], self.fresh(self.a)[-1]), ([], "laila: خلاص، أنا تمام 💚"))
        self.assertEqual(self.code("help_seen", {"id": h["id"]}, self.a), 404)


class AsksTest(FamilyBase):
    def outing(self, t=None, hours=3, **k):
        s = self.call("ask_add", {"ask": "outing", "title": "النادي", "who": "أحمد", "until": int(self.clock.timestamp()) + hours * 3600, **k}, t or self.c)["state"]
        return s["asks"][0]["id"]

    def test_outing(self):
        self.assertEqual(self.code("ask_add", {"ask": "outing", "title": "x", "until": int(self.clock.timestamp()) + 60}, self.a), 403)
        for bad in ({"until": 5}, {"until": int(self.clock.timestamp()) + 5 * 86400}, {"title": " "}, {"ask": "x"}):
            self.assertEqual(self.code("ask_add", {"ask": "outing", "title": "x", "until": int(self.clock.timestamp()) + 60, **bad}, self.c), 400, bad)
        aid = self.outing()
        self.assertEqual((self.fresh(self.a), self.fresh(self.b, body=True), self.fresh(self.d), self.fresh(self.t)),
                         (["kid عايز يخرج"], ["النادي، مع أحمد، لحد 3:00 م"], [], []))
        self.assertEqual((self.state(self.d)["asks"], self.state(self.t)["asks"]), ([], []))
        self.assertEqual((self.code("ask_answer", {"id": aid, "yes": True}, self.c), self.code("ask_answer", {"id": aid, "yes": True}, self.t)), (403, 403))
        self.call("ask_answer", {"id": aid, "yes": True, "note": "خد بالك"}, self.b)
        self.assertEqual((self.fresh(self.c), self.fresh(self.c, body=True)), (["mona وافقت"], ["النادي. خد بالك"]))
        self.assertEqual(self.fresh(self.a)[-1], "kid: mona وافقت")
        self.assertEqual(self.code("ask_answer", {"id": aid, "yes": False}, self.a), 400)  # اترد عليها خلاص
        self.assertEqual(self.code("ask_back", {"id": aid}, self.d), 403)
        self.call("ask_back", {"id": aid}, self.c)
        s = self.state(self.a)
        self.assertEqual((s["asks"][0]["status"], s["where"][self.kid]["kind"], self.fresh(self.a)[-1]), ("back", "home", "kid رجع البيت 🏠"))

    def test_second_parent_sees_the_no(self):
        aid = self.outing(self.d)
        self.call("ask_answer", {"id": aid, "yes": False, "note": "بكرة امتحان"}, self.b)
        self.assertEqual((self.fresh(self.d), self.fresh(self.a)), (["mona ردت: مش المرة دي"], ["laila عايزة تخرج", "laila: mona ردت: مش المرة دي"]))
        self.assertEqual((self.state(self.a)["asks"][0]["status"], self.state(self.a)["asks"][0]["answer"]), ("no", "بكرة امتحان"))

    def test_permission_and_map_together(self):
        self.place()
        self.call("share_set", {"on": True}, self.c)
        self.go(0)
        aid = self.outing()
        self.call("ask_answer", {"id": aid, "yes": True}, self.a)
        self.go(5)  # لسه في البيت: الإذن مايتقفلش
        self.read()
        self.later(minutes=10)
        self.go(600)
        got = [n for n in self.call("notifications?after=0", None, self.b)["items"]][-1]
        self.assertEqual((got["title"], got["body"], got["urgent"]), ("kid خرج من البيت", "الساعة 12:10 م. معاه إذن لحد 3:00 م", 0))
        self.later(minutes=60)
        self.go(0)
        self.assertEqual(self.state(self.a)["asks"][0]["status"], "back")
        self.later(hours=5)
        self.assertNotIn("kid: ميعاد الرجوع جه", self.fresh(self.a))

    def test_late(self):
        self.call("ask_answer", {"id": self.outing(), "yes": True}, self.a)
        self.call("ask_answer", {"id": self.outing(self.d, title="خالتو"), "yes": True}, self.a)
        self.call("status_set", {"where": "home"}, self.d)
        self.read()
        self.later(hours=2, minutes=59)
        self.assertEqual(self.fresh(self.a), [])
        self.later(minutes=2)
        for _ in range(2):
            self.assertEqual((self.fresh(self.a), self.fresh(self.c), self.fresh(self.d)), (["kid: ميعاد الرجوع جه"], ["ميعاد رجوعك جه ⏰"], []))

    def test_expired_and_cancelled(self):
        aid = self.outing(hours=1)
        self.later(hours=2)
        self.assertEqual(self.code("ask_answer", {"id": aid, "yes": True}, self.a), 400)
        self.assertEqual(self.code("ask_cancel", {"id": aid}, self.d), 403)
        self.call("ask_cancel", {"id": aid}, self.c)
        self.assertEqual(self.code("ask_answer", {"id": aid, "yes": False}, self.a), 404)
        for _ in range(10):
            self.outing()
        self.assertEqual(self.code("ask_add", {"ask": "money", "title": "x", "amount": 5}, self.c), 400)

    def test_money(self):
        self.call("ask_add", {"ask": "money", "title": "كشكول رسم", "amount": 45}, self.d)
        self.assertEqual((self.fresh(self.b), self.fresh(self.b, body=True)), (["laila محتاجة 45 جنيه"], ["كشكول رسم"]))
        self.call("ask_answer", {"id": self.state(self.a)["asks"][0]["id"], "yes": True}, self.a)
        s = self.state(self.d)
        self.assertEqual((s["purses"][self.girl]["month"], s["purses"][self.girl]["got"][0]["note"], s["my_left"]), (45, "كشكول رسم", 45))


class MoneyTest(FamilyBase):
    def test_allowance(self):
        self.assertEqual(self.code("allowance_set", {"user": self.ids[2], "amount": 100, "every_days": 7, "due": "2027-01-07"}, self.c), 403)
        self.assertEqual(self.code("allowance_set", {"user": self.ids[1], "amount": 100, "every_days": 7, "due": "2027-01-07"}, self.a), 404)
        self.assertEqual(self.code("allowance_give", {"user": self.ids[2]}, self.a), 400)
        self.call("allowance_set", {"user": self.ids[2], "amount": 100, "every_days": 7, "due": "2027-01-07"}, self.a)
        self.next_day(hour=10)
        self.assertEqual([x for x in self.fresh(self.b) if "مصروف" in x], ["مصروف kid النهاردة 💰"])
        self.call("allowance_give", {"user": self.ids[2]}, self.b)
        self.assertEqual((self.fresh(self.c)[-1], self.state(self.a)["purses"][self.kid]["allowance"]["due"]), ("مصروفك وصل 💰", "2027-01-14"))
        self.call("allowance_give", {"user": self.ids[2]}, self.b)  # بدري: ده بتاع المرة الجاية
        self.assertEqual(self.state(self.a)["purses"][self.kid]["allowance"]["due"], "2027-01-21")
        self.next_day(40)
        self.call("allowance_give", {"user": self.ids[2]}, self.b)  # اتنسى كام أسبوع: مايتراكمش
        self.assertEqual(self.state(self.a)["purses"][self.kid]["allowance"]["due"], "2027-02-18")
        self.call("allowance_set", {"user": self.ids[2], "amount": 0}, self.a)
        self.assertIsNone(self.state(self.a)["purses"][self.kid]["allowance"])

    def test_spending_stays_private(self):
        self.call("my_expense_add", {"amount": 9, "category": "قبل ما نبدأ"}, self.c)
        self.later(hours=1)
        self.call("purse_add", {"user": self.ids[2], "amount": 200, "note": "العيدية"}, self.a)
        self.call("my_expense_add", {"amount": 70, "category": "سر"}, self.c)
        self.assertEqual(self.state(self.c)["my_left"], 130)
        for t in (self.a, self.b, self.d):
            s = self.state(t)
            self.assertEqual(s["my_left"], 0 if t == self.d else None)  # بتاعته هو بس
            self.assertNotIn("سر", json.dumps(s, ensure_ascii=False))
        self.assertNotIn(self.kid, self.state(self.d)["purses"])
        self.assertEqual(self.code("purse_delete", {"id": self.state(self.c)["purses"][self.kid]["got"][0]["id"]}, self.c), 403)
        self.call("purse_delete", {"id": self.state(self.a)["purses"][self.kid]["got"][0]["id"]}, self.a)
        self.assertEqual(self.state(self.c)["my_left"], 0)

    def test_points_and_rewards(self):
        sec = self.call("section_add", {"title": "مهام", "icon": "🧹", "template": "chores", "member_level": 1}, self.a)["section"]
        self.call("entry_save", {"section": sec, "title": "المواعين", "person": self.ids[2], "points": 30, "every_days": 1, "due": "2027-01-06"}, self.a)
        e = self.state(self.a)["entries"][sec][0]["id"]
        self.call("entry_done", {"id": e}, self.c)
        self.call("bonus_add", {"user": self.ids[2], "points": 15, "note": "ساعدت أختك"}, self.b)
        self.assertEqual((self.fresh(self.c)[-1], self.state(self.c)["points"], self.state(self.a)["points"]), ("+15 نقط من mona ⭐", {self.kid: 45}, {self.kid: 45, self.girl: 0}))
        self.assertEqual(self.code("reward_save", {"title": "x", "icon": "x", "points": 1}, self.c), 403)
        self.call("reward_save", {"title": "سينما", "icon": "🎬", "points": 40}, self.a)
        r = self.state(self.c)["rewards"][0]["id"]
        self.assertEqual(self.code("ask_add", {"ask": "reward", "reward": r}, self.d), 400)
        self.call("ask_add", {"ask": "reward", "reward": r}, self.c)
        self.assertEqual(self.code("ask_add", {"ask": "reward", "reward": r}, self.c), 400)  # نفس النقط مرتين لأ
        self.call("entry_delete", {"id": e}, self.a)  # مسح المهمة مايضيّعش نقطه
        self.assertEqual(self.state(self.c)["points"][self.kid], 45)
        self.call("ask_answer", {"id": self.state(self.a)["asks"][0]["id"], "yes": True}, self.a)
        self.assertEqual(self.state(self.c)["points"][self.kid], 5)
        self.call("reward_delete", {"id": r}, self.a)
        self.assertEqual((self.state(self.c)["points"][self.kid], self.state(self.c)["asks"][0]["title"]), (5, "🎬 سينما"))


class WeekTest(FamilyBase):
    def test_routine_and_rides(self):
        good = {"user": self.ids[3], "title": "سباحة", "icon": "🏊", "weekdays": [3, 6, 3], "time": "17:00", "place": "النادي", "driver": self.ids[0]}
        self.call("routine_save", good, self.b)
        for bad, want in (({"weekdays": []}, 400), ({"weekdays": [8]}, 400), ({"time": "x"}, 400), ({"driver": self.ids[2]}, 400), ({"user": self.ids[0]}, 404), ({"title": ""}, 400)):
            self.assertEqual(self.code("routine_save", {**good, **bad}, self.b), want, bad)
        r = self.state(self.t)["routine"][0]
        self.assertEqual((r["days"], r["driver"], r["rides"]), ([3, 6], self.ids[0], {}))
        self.assertEqual(self.code("routine_save", {**good, "id": r["id"]}, self.c), 403)  # جدول أخته
        self.assertEqual(self.code("routine_delete", {"id": r["id"]}, self.c), 403)
        self.call("routine_save", {**good, "user": self.ids[2], "title": "كورة", "driver": None}, self.c)
        self.assertEqual(self.code("ride_set", {"id": r["id"], "date": "2027-01-06"}, self.c), 403)
        self.read()
        self.call("ride_set", {"id": r["id"], "date": "2027-01-06"}, self.t)
        self.assertEqual((self.fresh(self.d), self.fresh(self.a), self.fresh(self.c)), (["التوصيل النهاردة: teta 🚗"], ["التوصيل النهاردة: teta 🚗"], []))
        self.assertEqual(self.state(self.a)["routine"][0]["rides"], {"2027-01-06": self.ids[4]})
        self.call("ride_set", {"id": r["id"], "date": "2027-01-06"}, self.t)
        self.assertEqual(self.state(self.a)["routine"][0]["rides"], {})
        self.assertEqual(self.code("ride_set", {"id": r["id"], "date": "2027-02-06"}, self.a), 400)
        self.call("member_remove", {"user": self.ids[3]}, self.a)
        self.assertEqual([x["title"] for x in self.state(self.a)["routine"]], ["كورة"])

    def test_menu(self):
        self.call("recipe_save", {"name": "كشري", "ingredients": ["رز", "عدس", "بصل"]}, self.a)
        self.call("items_add", {"items": [{"name": "رز", "qty": 1, "unit": "كيلو"}]}, self.a)
        self.call("shop_add", {"name": "بصل"}, self.a)
        r = self.state(self.a)["recipes"][0]["id"]
        self.assertEqual(self.code("menu_set", {"date": "2027-01-06", "recipe": r}, self.c), 403)
        self.call("menu_set", {"date": "2027-01-06", "recipe": r}, self.a)
        self.call("menu_set", {"date": "2027-01-07", "text": "سمك"}, self.a)
        self.assertEqual(self.state(self.a)["menu"], {"2027-01-06": {"text": "كشري", "recipe": r}, "2027-01-07": {"text": "سمك", "recipe": None}})
        self.assertEqual((self.call("menu_shop", {}, self.a)["added"], self.call("menu_shop", {}, self.a)["added"]), (1, 0))
        self.assertEqual(sorted(x["name"] for x in self.state(self.a)["shopping"]), ["بصل", "عدس"])
        self.assertEqual(self.code("menu_set", {"date": "2028-01-06", "text": "x"}, self.a), 400)
        self.call("member_levels", {"user": self.ids[2], "levels": {"meals": 0}}, self.a)
        self.assertEqual(list(self.state(self.c)["menu"]), ["2027-01-06"])  # أكل النهاردة مش سر
        self.assertEqual(self.code("menu_shop", {}, self.c), 403)
        self.call("menu_set", {"date": "2027-01-06"}, self.a)
        self.assertEqual(self.state(self.c)["menu"], {})

    def test_wishes(self):
        self.call("wish_add", {"text": "مكرونة بشاميل"}, self.c)
        self.assertEqual((self.fresh(self.a), self.fresh(self.b), self.fresh(self.d)), (["طلب أكلة من kid 😋"], [], []))  # اللي بيحدد الأكل بس
        w = self.state(self.a)["wishes"][0]["id"]
        self.assertEqual(self.code("wish_delete", {"id": w}, self.d), 403)
        self.call("wish_delete", {"id": w}, self.a)
        self.assertEqual(self.state(self.c)["wishes"], [])

    def test_profiles(self):
        self.call("profile_set", {"phone": "0100 000 0000", "sizes": {"top": "M", "shoes": "42", "x": "y"}}, self.c)
        self.assertEqual(self.state(self.t)["profiles"][self.kid], {"phone": "01000000000", "sizes": {"top": "M", "shoes": "42"}})
        self.call("profile_set", {"user": self.ids[2], "sizes": {"top": "L"}}, self.b)
        self.assertEqual(self.state(self.t)["profiles"][self.kid], {"phone": "01000000000", "sizes": {"top": "L"}})
        self.assertEqual(self.code("profile_set", {"user": self.ids[2], "phone": "1"}, self.d), 403)

    def test_dayoff(self):
        good = {"user": self.ids[1], "date": "2027-01-07", "jobs": ["الغدا", " ", "المواعين"]}
        for bad, want in (({"user": self.ids[2]}, 404), ({"date": "2026-01-01"}, 400), ({"jobs": []}, 400), ({"jobs": "x"}, 400), ({"jobs": [None, {}]}, 200)):
            self.assertEqual(self.code("dayoff_add", {**good, "date": "2027-01-20", **bad}, self.c), want, bad)
        self.call("dayoff_delete", {"id": self.state(self.a)["dayoff"][0]["id"]}, self.b)
        self.read()
        self.call("dayoff_add", good, self.c)
        self.assertEqual((self.fresh(self.b), self.code("dayoff_add", good, self.a)), (["بكرة أجازة ماما mona 💐"], 400))
        off = self.state(self.a)["dayoff"][0]
        a, b = (j["id"] for j in off["jobs"])
        self.assertEqual(self.code("dayoff_take", {"id": a}, self.b), 400)
        self.call("dayoff_take", {"id": a}, self.a)
        self.assertEqual(self.code("dayoff_take", {"id": a}, self.c), 400)
        self.next_day(hour=9)
        self.assertIn("النهاردة أجازة ماما mona 💐", self.fresh(self.a))
        self.assertEqual(self.week()["did"]["dayoff"], 0)
        self.call("dayoff_take", {"id": b}, self.d)
        self.assertEqual((self.fresh(self.b)[-1], self.week()["did"]["dayoff"], self.week()["drops"]), ("العيلة قسمت الشغل كله 💐", 1, 3))
        self.call("dayoff_take", {"id": b}, self.d)  # رجع في كلامه
        self.assertEqual(self.week()["did"]["dayoff"], 0)
        self.assertEqual(self.code("dayoff_delete", {"id": off["id"]}, self.d), 403)
        self.call("dayoff_delete", {"id": off["id"]}, self.b)

    def test_leaving_takes_everything_personal(self):
        self.call("ask_add", {"ask": "money", "title": "سر شخصي", "amount": 5}, self.c)
        self.call("purse_add", {"user": self.ids[2], "amount": 7, "note": "سر شخصي"}, self.a)
        self.call("bonus_add", {"user": self.ids[2], "points": 7, "note": "سر شخصي"}, self.a)
        self.call("wish_add", {"text": "سر شخصي"}, self.c)
        self.call("profile_set", {"phone": "1", "sizes": {"note": "سر شخصي"}}, self.c)
        self.call("status_set", {"where": "out", "label": "سر شخصي"}, self.c)
        self.call("help_call", {"text": "سر شخصي"}, self.c)
        self.call("dayoff_add", {"user": self.ids[4], "date": "2027-01-07", "jobs": ["x"]}, self.a)
        self.call("member_remove", {"user": self.ids[2]}, self.a)
        self.call("member_remove", {"user": self.ids[4]}, self.a)
        self.assertNotIn("سر شخصي", json.dumps(self.state(self.a), ensure_ascii=False))
        fam = next(iter(self.app.open.values()))
        for t in ("asks", "purse", "bonus", "wishes", "profile", "status", "helps", "dayoff", "dayoff_jobs"):
            self.assertEqual(fam.q(f"SELECT * FROM {t}"), [], t)


if __name__ == "__main__":
    unittest.main()
