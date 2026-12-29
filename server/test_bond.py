"""الفيتشرز اللي بتقرّب العيلة."""
import base64
import datetime as dt
import json
import struct
import unittest
from unittest import mock

import bond
import common
import ideas
import seasons
from test_accounts import PW, Base


def jpeg(body=b"\x12\x34\xff\x00\x56", extra=b"", tail=b""):
    """أصغر ملف بشكل JPEG سليم، كفاية لاختبار التنضيف"""
    seg = lambda m, d: b"\xff" + bytes([m]) + struct.pack(">H", len(d) + 2) + d
    return b"\xff\xd8" + seg(0xE0, b"JFIF\0" + b"\0" * 9) + extra + seg(0xDB, b"\0" * 65) + seg(0xDA, b"\0" * 6) + body + b"\xff\xd9" + tail


class BondBase(Base):
    def setUp(self):
        super().setUp()
        self.clock = dt.datetime(2027, 1, 6, 12, 0)  # أربع
        p = mock.patch.object(common, "now", lambda: self.clock)
        p.start()
        self.addCleanup(p.stop)
        self.a = self.signup("omar")["token"]
        self.b = self.invite(self.a, "mona")
        self.c = self.invite(self.a, "kid")
        self.ids = [self.uid(t) for t in (self.a, self.b, self.c)]

    def at(self, *a):
        self.clock = dt.datetime(*a)

    def next_day(self, n=1, hour=12):
        self.clock = (self.clock + dt.timedelta(n)).replace(hour=hour)

    def news(self, t):
        return [n["title"] for n in self.call("notifications?after=0", None, t)["items"]]

    def week(self, t=None):
        return self.state(t or self.a)["weeks"][0]


class QuestionTest(BondBase):
    def test_answers_hidden_until_you_answer(self):
        self.call("answer", {"text": "سر عمر"}, self.a)
        s = self.state(self.b)
        self.assertNotIn("سر عمر", json.dumps(s, ensure_ascii=False))
        self.assertEqual((s["question"]["answered"], s["question"]["mine"]), ([self.ids[0]], False))
        s = self.call("answer", {"text": "أنا كمان"}, self.b)["state"]
        self.assertEqual([x["text"] for x in s["question"]["answers"]], ["سر عمر", "أنا كمان"])
        # بكرة الكل يشوفها حتى اللي ماجاوبش
        self.next_day()
        s = self.state(self.c)["question"]
        self.assertEqual((s["mine"], [x["text"] for x in s["past"][0]["answers"]]), (False, ["سر عمر", "أنا كمان"]))

    def test_same_question_then_next(self):
        q = [self.state(t)["question"]["text"] for t in (self.a, self.b)]
        self.assertEqual(q, [ideas.QUESTIONS[0]] * 2)
        self.next_day(5)
        self.assertEqual(self.state(self.a)["question"]["text"], ideas.QUESTIONS[1])  # مفيش سؤال بيضيع لو غابوا

    def test_family_question_comes_first(self):
        self.state(self.a)
        self.call("question_ask", {"text": "نسافر فين؟"}, self.b)
        self.assertEqual(self.state(self.a)["question"]["text"], ideas.QUESTIONS[0])  # سؤال النهاردة مايتغيرش
        self.next_day()
        q = self.state(self.a)["question"]
        self.assertEqual((q["text"], q["by"]), ("نسافر فين؟", self.ids[1]))
        self.next_day()
        self.assertEqual(self.state(self.a)["question"]["text"], ideas.QUESTIONS[1])

    def test_streak(self):
        for i in range(3):
            self.call("answer", {"text": "x"}, self.a)
            self.call("answer", {"text": "x"}, self.b)
            self.assertEqual(self.state(self.a)["question"]["streak"], i + 1)
            self.next_day()
        self.assertEqual(self.state(self.a)["question"]["streak"], 3)  # النهاردة لسه مخلصش
        self.call("answer", {"text": "x"}, self.a)
        self.next_day()
        self.assertEqual(self.state(self.a)["question"]["streak"], 0)

    def test_all_answered_notice_once(self):
        for t in (self.a, self.b, self.c, self.c):
            self.call("answer", {"text": "x"}, t)
        self.assertEqual(self.news(self.a).count("كلكم جاوبتوا 🎉"), 1)
        self.assertEqual(self.news(self.c).count("كلكم جاوبتوا 🎉"), 0)


class GatherTest(BondBase):
    def test_meal_and_tree(self):
        self.call("gather_set", {"status": "yes"}, self.a)
        self.assertEqual(self.week()["did"]["meals"], 0)
        self.call("gather_set", {"status": "late"}, self.b)
        s = self.call("gather_set", {"status": "yes"}, self.c)["state"]
        self.assertEqual(s["gather"]["today"], {str(self.ids[0]): "yes", str(self.ids[1]): "late", str(self.ids[2]): "yes"})
        self.assertEqual((self.week()["did"]["meals"], self.week()["drops"], self.week()["stage"]), (1, 3, 1))
        self.call("gather_set", {"status": ""}, self.c)
        self.assertEqual(self.week()["stage"], 0)
        self.assertEqual(self.code("gather_set", {"status": "أي كلام"}, self.a), 400)

    def test_everyone_coming(self):
        for t in (self.a, self.b, self.c):
            self.call("gather_set", {"status": "yes"}, t)
        self.call("gather_set", {"status": "no"}, self.c)
        self.call("gather_set", {"status": "yes"}, self.c)
        self.assertEqual(self.news(self.a).count("كلكم جايين 🎉"), 1)

    def test_config(self):
        self.assertEqual(self.code("gather_config", {"meal": "العشا", "goal": 5}, self.b), 403)
        self.assertEqual(self.code("gather_config", {"meal": "العشا", "goal": 9}, self.a), 400)
        g = self.call("gather_config", {"meal": "العشا", "goal": 5}, self.a)["state"]["gather"]
        self.assertEqual((g["meal"], g["goal"]), ("العشا", 5))

    def test_week_starts_saturday(self):
        self.call("gather_set", {"status": "yes"}, self.a)
        self.call("gather_set", {"status": "yes"}, self.b)
        self.at(2027, 1, 8, 23, 59)  # الجمعة
        self.assertEqual(self.week()["did"]["meals"], 1)
        self.at(2027, 1, 9, 0, 1)  # السبت: شجرة جديدة والقديمة في الجنينة
        w = self.state(self.a)["weeks"]
        self.assertEqual([(x["start"], x["did"]["meals"]) for x in w], [("2027-01-09", 0), ("2027-01-02", 1)])

    def test_every_deed_counts(self):
        soon = int(self.clock.timestamp()) + 3600
        for t in (self.a, self.b):
            self.call("answer", {"text": "x"}, t)
            self.call("challenge_toggle", {}, t)
        self.call("plan_add", {"title": "خروجة", "at": soon}, self.a)
        pid = self.state(self.a)["plans"][0]["id"]
        self.call("plan_vote", {"id": pid, "vote": "yes"}, self.b)
        self.call("relative_save", {"name": "تيتة", "every_days": 7}, self.a)
        rid = self.state(self.a)["relatives"][0]["id"]
        for _ in range(2):  # مكالمتين لنفس الشخص في يوم بيتحسبوا واحدة
            self.call("call_add", {"id": rid}, self.a)
        self.call("memory_add", {"text": "x"}, self.a)
        for _ in range(9):
            self.call("thanks_add", {"target": self.ids[1], "text": "x"}, self.a)
        self.assertEqual(self.week()["did"]["plans"], 0)  # لسه ماحصلتش
        self.at(2027, 1, 6, 14, 0)
        w = self.week()
        self.assertEqual(w["did"], {"meals": 0, "answers": 1, "plans": 1, "calls": 1, "memories": 1, "thanks": 9, "challenge": 1, "quiet": 0})
        self.assertEqual((w["drops"], w["stage"]), (2 + 4 + 2 + 1 + 6 + 3, 3))


class PlansTest(BondBase):
    def test_plan(self):
        when = int(dt.datetime(2027, 1, 8, 18).timestamp())
        self.call("plan_add", {"title": "عشا عند تيتة", "place": "شبرا", "at": when}, self.b)
        self.assertIn("دعوة للمّة من mona 🎈", self.news(self.a))
        p = self.state(self.a)["plans"][0]
        self.assertEqual(p["votes"], {str(self.ids[1]): "yes"})
        for _ in range(2):
            self.call("plan_vote", {"id": p["id"], "vote": "no"}, self.c)
        self.assertEqual(self.news(self.b).count("kid: مش هقدر"), 1)
        self.assertEqual(self.code("plan_delete", {"id": p["id"]}, self.c), 403)
        self.next_day(hour=10)
        self.assertIn("بكرة لمّتنا 🎈", self.news(self.a))
        self.assertNotIn("بكرة لمّتنا 🎈", self.news(self.c))  # قال مش جاي
        self.call("plan_delete", {"id": p["id"]}, self.a)
        self.assertEqual(self.state(self.a)["plans"], [])
        self.assertEqual(self.code("plan_vote", {"id": p["id"], "vote": "yes"}, self.c), 404)
        self.assertEqual(self.code("plan_add", {"title": "x", "at": 1000}, self.a), 400)

    def test_weekly_plan(self):
        when = lambda *a: int(dt.datetime(*a).timestamp())
        self.call("plan_add", {"title": "غدا الجمعة", "place": "عند تيتة", "at": when(2027, 1, 8, 14), "every": 7}, self.a)
        first = self.state(self.a)["plans"][0]
        self.call("plan_vote", {"id": first["id"], "vote": "yes"}, self.b)
        self.at(2027, 1, 7, 10)
        body = lambda t: [n["body"] for n in self.call("notifications?after=0", None, t)["items"] if n["title"] == "بكرة لمّتنا 🎈"]
        self.assertEqual([body(t) for t in (self.b, self.c)], [["غدا الجمعة"], ["غدا الجمعة. مستنيين ردك"]])
        self.at(2027, 1, 9, 10)
        for _ in range(2):  # بتتجدد مرة واحدة، ومن غير ردود الأسبوع اللي فات
            old, new = self.state(self.a)["plans"]
        self.assertEqual((old["id"], old["every"], len(old["votes"])), (first["id"], 0, 2))
        self.assertEqual((new["title"], new["place"], new["at"], new["every"], new["votes"]), ("غدا الجمعة", "عند تيتة", when(2027, 1, 15, 14), 7, {}))
        self.assertEqual(self.state(self.a)["weeks"][1]["did"]["plans"], 1)
        # العيلة غابت أربع شهور: ميعاد واحد جاي، في نفس اليوم والساعة حتى بعد التوقيت الصيفي
        self.at(2027, 5, 12, 10)
        plan, = self.state(self.a)["plans"]
        self.assertEqual(plan["at"], when(2027, 5, 14, 14))
        # إلغاء مرة، وبعدها كل المرات
        self.call("plan_delete", {"id": plan["id"], "once": True}, self.a)
        plan, = self.state(self.a)["plans"]
        self.assertEqual((plan["at"], plan["every"]), (when(2027, 5, 21, 14), 7))
        self.assertIn("غدا الجمعة. المرة الجاية 21/5/2027", json.dumps(self.call("notifications?after=0", None, self.b), ensure_ascii=False))
        self.call("plan_delete", {"id": plan["id"]}, self.a)
        self.at(2027, 6, 30, 10)
        self.assertEqual(self.state(self.a)["plans"], [])
        for bad in (1, 5, "7", [7], -7):
            self.assertEqual(self.code("plan_add", {"title": "x", "at": when(2027, 7, 8, 14), "every": bad}, self.a), 400, bad)
        for _ in range(50):
            self.call("plan_add", {"title": "x", "at": when(2027, 7, 8, 14)}, self.a)
        self.assertEqual(self.code("plan_add", {"title": "x", "at": when(2027, 7, 8, 14)}, self.a), 400)

    def test_occasions(self):
        self.call("occasion_save", {"name": "منى", "kind": "birthday", "month": 1, "day": 9, "year": 1980, "person": self.ids[1]}, self.c)
        o = self.state(self.a)["occasions"][0]
        self.assertEqual((o["left"], o["age"]), (3, 47))
        surprise = "عيد ميلاد منى بكرة 🎁"
        self.at(2027, 1, 8, 10)
        self.assertIn(surprise, self.news(self.a))
        self.assertNotIn(surprise, self.news(self.b))  # المفاجأة ماتوصلش لصاحبتها
        self.at(2027, 1, 9, 10)
        self.assertIn("النهاردة عيد ميلاد منى 🎉", self.news(self.b))
        self.at(2027, 1, 10, 10)
        self.assertEqual((self.state(self.a)["occasions"][0]["left"], self.state(self.a)["occasions"][0]["age"]), (364, 48))
        self.assertEqual(self.code("occasion_save", {"name": "x", "kind": "other", "month": 2, "day": 30}, self.a), 400)
        self.assertEqual(self.code("occasion_delete", {"id": o["id"]}, self.b), 403)
        self.call("occasion_delete", {"id": o["id"]}, self.c)

    def test_leap_birthday(self):
        self.call("occasion_save", {"name": "x", "kind": "birthday", "month": 2, "day": 29}, self.a)
        self.assertEqual(self.state(self.a)["occasions"][0]["left"], (dt.date(2027, 2, 28) - dt.date(2027, 1, 6)).days)

    def test_relatives(self):
        self.call("relative_save", {"name": "تيتة", "phone": "0100 123-4567 <b>", "every_days": 3}, self.a)
        r = self.state(self.b)["relatives"][0]
        self.assertEqual((r["left"], r["phone"]), (3, "01001234567"))
        self.next_day(3, 10)
        self.assertIn("بقالنا كتير ماكلمناش تيتة 📞", self.news(self.c))
        s = self.call("call_add", {"id": r["id"], "note": "صحتها أحسن"}, self.b)["state"]["relatives"][0]
        self.assertEqual((s["left"], s["calls"][0]["note"]), (3, "صحتها أحسن"))
        self.call("call_undo", {"id": r["id"]}, self.a)  # مش بتاعته
        self.assertEqual(len(self.state(self.a)["relatives"][0]["calls"]), 1)
        self.call("call_undo", {"id": r["id"]}, self.b)
        self.assertEqual(self.state(self.a)["relatives"][0]["left"], 0)

    def test_what_to_say_on_the_phone(self):
        for name in ("تيتة", "خالو"):
            self.call("relative_save", {"name": name, "phone": "", "every_days": 3}, self.a)
        ask = lambda: {r["name"]: r["ask"] for r in self.state(self.b)["relatives"]}
        first = ask()
        self.assertNotEqual(first["تيتة"], first["خالو"])
        self.next_day(3, 10)
        self.assertEqual(ask(), first)  # نفس السؤال لحد ما حد يتصل
        self.assertIn(first["تيتة"], json.dumps(self.call("notifications?after=0", None, self.c), ensure_ascii=False))
        rid = next(r["id"] for r in self.state(self.b)["relatives"] if r["name"] == "تيتة")
        self.call("call_add", {"id": rid}, self.b)
        self.assertNotEqual(ask()["تيتة"], first["تيتة"])
        self.assertEqual(ask()["خالو"], first["خالو"])
        for _ in range(8):  # في سكته بيعدي على سؤال خالو، ومايكررهوش
            self.assertEqual(len(set(ask().values())), 2)
            self.call("call_add", {"id": rid}, self.b)
        for i in range(30):  # قرايب أكتر من الأسئلة
            self.call("relative_save", {"name": f"قريب {i}", "phone": "", "every_days": 3}, self.a)
        self.assertEqual((len(ask()), len(set(ask().values()))), (32, len(ideas.OPENERS)))

    def test_thanks(self):
        self.assertEqual(self.code("thanks_add", {"target": self.ids[0], "text": "x"}, self.a), 400)
        self.assertEqual(self.code("thanks_add", {"target": 999, "text": "x"}, self.a), 400)
        self.call("thanks_add", {"target": self.ids[1], "text": "على الغدا"}, self.a)
        self.assertIn("كلمة شكر من omar 💛", self.news(self.b))
        self.assertNotIn("كلمة شكر من omar 💛", self.news(self.c))
        tid = self.state(self.c)["thanks"][0]["id"]
        self.call("thanks_delete", {"id": tid}, self.b)
        self.assertEqual(len(self.state(self.c)["thanks"]), 1)
        self.call("thanks_delete", {"id": tid}, self.a)
        self.assertEqual(self.state(self.c)["thanks"], [])


class SeasonTest(BondBase):
    def left(self, code):
        return next(o["left"] for o in self.state(self.a)["occasions"] if o["code"] == code)

    def test_dates_move_every_year(self):
        for code in ("christmas", "ramadan", "spring"):
            self.call("season_toggle", {"code": code}, self.b)
        got = [(o["code"], o["month"], o["day"], o["about"]) for o in self.state(self.a)["occasions"]]
        self.assertEqual(got, [("christmas", 1, 7, False), ("ramadan", 2, 8, True), ("spring", 5, 3, False)])
        self.at(2027, 12, 1)  # رمضان اللي بعده في يناير 2028
        o = next(o for o in self.state(self.a)["occasions"] if o["code"] == "ramadan")
        self.assertEqual((o["month"], o["day"]), (1, 28))

    def test_toggle_belongs_to_who_added(self):
        self.call("season_toggle", {"code": "fitr"}, self.b)
        self.assertEqual(self.code("season_toggle", {"code": "fitr"}, self.c), 403)
        self.call("season_toggle", {"code": "fitr"}, self.a)
        self.assertEqual(self.state(self.a)["occasions"], [])
        self.assertEqual(self.code("season_toggle", {"code": "أي حاجة"}, self.a), 400)

    def test_season_is_not_editable(self):
        self.call("season_toggle", {"code": "fitr"}, self.a)
        o = self.state(self.a)["occasions"][0]
        self.call("occasion_save", {"id": o["id"], "name": "x", "kind": "other", "month": 1, "day": 1}, self.a)
        self.assertEqual(self.state(self.a)["occasions"][0]["name"], "عيد الفطر")

    def test_reminders(self):
        self.call("season_toggle", {"code": "ramadan"}, self.a)
        for day, title in ((1, "أول رمضان بعد أسبوع تقريبًا 🌙"), (7, "أول رمضان بكرة تقريبًا 🌙"), (8, "النهاردة أول رمضان 🌙")):
            self.at(2027, 2, day, 10)
            self.assertIn(title, self.news(self.c))
        self.at(2027, 2, 9, 10)
        self.assertEqual(sum("رمضان" in x for x in self.news(self.c)), 3)

    def test_ramadan_changes_meal_and_question(self):
        self.at(2027, 2, 9)
        self.assertEqual((self.state(self.a)["ramadan"], self.state(self.a)["gather"]["meal"]), (0, "الغدا"))  # العيلة ماضافتش رمضان
        used = self.state(self.a)["question"]["text"]
        self.call("season_toggle", {"code": "ramadan"}, self.a)
        s = self.state(self.a)
        self.assertEqual((s["ramadan"], s["gather"]["meal"], s["gather"]["usual"], s["question"]["text"]), (2, "الفطار", "الغدا", used))  # سؤال النهاردة مايتغيرش
        self.next_day()
        self.assertEqual(self.state(self.a)["question"]["text"], ideas.RAMADAN[2])
        self.at(2027, 3, 10)
        self.assertEqual((self.state(self.a)["ramadan"], self.state(self.a)["gather"]["meal"]), (0, "الغدا"))
        self.assertEqual(self.state(self.a)["question"]["text"], ideas.QUESTIONS[2])  # البنك كمّل من مكانه


class MoodTest(BondBase):
    def test_mood(self):
        s = self.call("mood_set", {"mood": 5, "note": "نجحت"}, self.b)["state"]
        self.assertEqual(s["moods"], {str(self.ids[1]): {"mood": 5, "note": "نجحت"}})
        self.assertFalse([x for x in self.news(self.a) if "mona" in x])
        self.next_day()
        self.assertEqual(self.state(self.a)["moods"], {})
        for bad in (6, -1, "x", None):
            self.assertEqual(self.code("mood_set", {"mood": bad}, self.b), 400)

    def test_needs_someone_notifies_once(self):
        for mood in (1, 4, 1, 2, 0):
            self.call("mood_set", {"mood": mood}, self.c)
        self.assertEqual(self.news(self.a).count("kid: نفسي حد جنبي 💛"), 1)
        self.assertEqual([n["title"] for n in self.call("notifications?after=0", None, self.a)["items"] if n["urgent"]], ["kid: نفسي حد جنبي 💛"])
        self.assertNotIn("kid: نفسي حد جنبي 💛", self.news(self.c))
        self.assertEqual(self.state(self.a)["moods"], {})
        self.next_day()
        self.call("mood_set", {"mood": 1}, self.c)
        self.assertEqual(self.news(self.a).count("kid: نفسي حد جنبي 💛"), 2)


class QuietTest(BondBase):
    def test_counts_only_when_finished_together(self):
        q = self.call("quiet_start", {"minutes": 60}, self.b)["state"]["quiet"]
        self.assertEqual((q["in"], q["ends"] - q["at"]), ([self.ids[1]], 3600))
        self.assertIn("سيبوا الموبايلات وتعالوا 📵", self.news(self.a))
        self.assertEqual(self.code("quiet_start", {"minutes": 60}, self.a), 400)  # واحدة شغالة
        self.call("quiet_join", {"id": q["id"]}, self.a)
        self.at(2027, 1, 6, 12, 50)
        self.assertEqual(self.week()["did"]["quiet"], 0)
        self.at(2027, 1, 6, 13, 0)
        self.assertEqual((self.week()["did"]["quiet"], self.week()["drops"]), (1, 4))
        self.assertEqual(self.code("quiet_join", {"id": q["id"]}, self.c), 404)
        self.assertEqual(self.state(self.a)["quiet"]["id"], q["id"])  # بتفضل شوية عشان نقولهم برافو
        self.at(2027, 1, 6, 19, 1)
        self.assertIsNone(self.state(self.a)["quiet"])

    def test_alone_or_stopped_does_not_count(self):
        for stop in (False, True):
            q = self.call("quiet_start", {"minutes": 15}, self.b)["state"]["quiet"]
            if stop:
                self.call("quiet_join", {"id": q["id"]}, self.c)
                self.assertEqual(self.code("quiet_stop", {"id": q["id"]}, self.c), 403)
                self.assertIsNone(self.call("quiet_stop", {"id": q["id"]}, self.a)["state"]["quiet"])
            self.clock += dt.timedelta(minutes=16)
        self.assertEqual(self.week()["did"]["quiet"], 0)
        self.assertEqual(self.code("quiet_start", {"minutes": 5}, self.a), 400)

    def test_changing_your_mind(self):
        q = self.call("quiet_start", {"minutes": 15}, self.b)["state"]["quiet"]
        self.assertEqual(self.call("quiet_join", {"id": q["id"]}, self.a)["state"]["quiet"]["in"], self.ids[:2])
        self.assertEqual(self.call("quiet_join", {"id": q["id"]}, self.a)["state"]["quiet"]["in"], [self.ids[1]])


class CapsuleTest(BondBase):
    def test_sealed_until_its_day(self):
        self.call("capsule_add", {"text": "سر المستقبل", "open_on": "2027-01-10"}, self.b)
        self.assertIn("رسالة للمستقبل من mona 💌", self.news(self.a))
        for t in (self.a, self.b, self.c):  # حتى صاحبتها
            s = self.state(t)
            self.assertNotIn("سر المستقبل", json.dumps(s, ensure_ascii=False))
            self.assertEqual(s["capsules"][0]["left"], 4)
        self.at(2027, 1, 10, 9)
        self.assertEqual(self.state(self.c)["capsules"][0]["text"], "سر المستقبل")
        self.assertIn("رسالة من الماضي اتفتحت 💌", self.news(self.b))

    def test_limits(self):
        for bad in ("2027-01-06", "2026-05-01", "2048-01-01", "x", None):
            self.assertEqual(self.code("capsule_add", {"text": "x", "open_on": bad}, self.a), 400, bad)
        self.assertEqual(self.code("capsule_add", {"text": " ", "open_on": "2028-01-01"}, self.a), 400)
        self.call("capsule_add", {"text": "x", "open_on": "2047-01-06"}, self.b)
        cid = self.state(self.a)["capsules"][0]["id"]
        self.assertEqual(self.code("capsule_delete", {"id": cid}, self.c), 403)
        self.call("capsule_delete", {"id": cid}, self.b)
        self.assertEqual(self.state(self.a)["capsules"], [])


class MemoryTest(BondBase):
    def photo(self, t, mid):
        import server
        return server.respond(self.app, None, "GET", f"/api/photo?id={mid}", {"Authorization": "Bearer " + t})

    def test_photo_is_private_and_clean(self):
        gps = b"\xff\xe1" + struct.pack(">H", 18) + b"Exif\0\0GPS-31.2N!"
        raw = jpeg(extra=gps + b"\xff\xfe\x00\x08SECRET", tail=b"HIDDEN VIDEO")
        self.call("memory_add", {"text": "البحر", "photo": base64.b64encode(raw).decode(), "day": "2026-08-01"}, self.a)
        m = self.state(self.b)["memories"][0]
        self.assertEqual((m["photo"], m["day"], m["hearts"]), (1, "2026-08-01", []))
        code, headers, body = self.photo(self.b, m["id"])
        self.assertEqual((code, headers["Content-Type"], body), (200, "image/jpeg", jpeg()))
        # عيلة تانية بنفس الرقم، ومن غير دخول
        other = self.signup("stranger")["token"]
        self.assertEqual((self.photo(other, m["id"])[0], self.photo("", m["id"])[0]), (404, 401))
        self.assertEqual(self.code("memory_delete", {"id": m["id"]}, self.c), 403)
        self.call("memory_delete", {"id": m["id"]}, self.a)
        self.assertEqual(self.photo(self.a, m["id"])[0], 404)

    def test_bad_photos(self):
        good = jpeg()
        for bad in (b"GIF89a", b"<svg onload=x>", good[:30], good[:-2], b"\xff\xd8\xff\xd9", b"\xff\xd8" + b"\xff" * 50, b"\xff\xd8\xff\xe0\xff\xff"):
            self.assertEqual(self.code("memory_add", {"photo": base64.b64encode(bad).decode()}, self.a), 400, bad)
        self.assertEqual(self.code("memory_add", {"photo": "مش base64"}, self.a), 400)
        big = jpeg(b"\x01" * (bond.MAX_PHOTO + 1))
        self.assertEqual(self.raw("memory_add", {"photo": base64.b64encode(big).decode()}, self.a), (400, {"error": "الصورة كبيرة"}))
        with mock.patch.object(bond, "MAX_PHOTOS", 200):
            self.call("memory_add", {"photo": base64.b64encode(good).decode()}, self.a)
            self.assertEqual(self.code("memory_add", {"photo": base64.b64encode(good).decode()}, self.a), 400)

    def test_real_jpeg_survives(self):
        """صورة حقيقية تفضل تتفتح بعد التنضيف"""
        try:
            from PIL import Image
        except ImportError:
            self.skipTest("Pillow مش موجودة")
        import io
        im, out = Image.effect_noise((320, 200), 80).convert("RGB"), io.BytesIO()
        for progressive in (False, True):
            out = io.BytesIO()
            im.save(out, "JPEG", quality=80, progressive=progressive, comment=b"hi")
            got = Image.open(io.BytesIO(bond.clean_jpeg(out.getvalue())))
            out.seek(0)
            self.assertEqual(list(got.getdata())[:500], list(Image.open(out).getdata())[:500])

    def test_hearts_paging_and_on_this_day(self):
        for i in range(45):
            self.call("memory_add", {"text": f"m{i}", "day": "2026-01-06" if i == 0 else "2026-12-01"}, self.a)
        s = self.state(self.a)
        self.assertEqual((len(s["memories"]), [m["text"] for m in s["on_this_day"]]), (40, ["m0"]))
        last = s["memories"][-1]
        more = self.call(f"memories?day={last['day']}&id={last['id']}", None, self.a)["memories"]
        self.assertEqual([m["text"] for m in more], ["m4", "m3", "m2", "m1", "m0"])
        mid = last["id"]
        self.assertEqual(self.call("heart", {"id": mid}, self.b)["state"]["memories"][-1]["hearts"], [self.ids[1]])
        self.assertEqual(self.call("heart", {"id": mid}, self.b)["state"]["memories"][-1]["hearts"], [])
        self.assertEqual(self.code("heart", {"id": 9999}, self.b), 404)
        self.assertEqual(self.code("memory_add", {"text": "x", "day": "2027-01-07"}, self.a), 400)


class MorningTest(BondBase):
    def test_once_a_day_after_nine(self):
        q = "سؤال النهاردة 💬"
        self.call("prefs_set", {"daily": False}, self.c)
        self.at(2027, 1, 7, 8, 59)
        self.state(self.a)
        before = [self.news(t).count(q) for t in (self.a, self.b, self.c)]
        self.at(2027, 1, 7, 9, 0)
        for t in (self.a, self.b, self.c, self.a):
            self.state(t)
        after = [self.news(t).count(q) for t in (self.a, self.b, self.c)]
        self.assertEqual([y - x for x, y in zip(before, after)], [1, 1, 0])  # التالت قافل تنبيه السؤال

    def test_paper_after_a_good_week(self):
        paper = "جريدة الأسبوع نزلت 🗞️"
        self.at(2027, 1, 9, 10)  # السبت، والأسبوع اللي فات مفيهوش حاجة
        self.assertNotIn(paper, self.news(self.a))
        for t in (self.a, self.b):
            self.call("answer", {"text": "x"}, t)
        self.at(2027, 1, 15, 10)
        self.assertNotIn(paper, self.news(self.a))
        self.at(2027, 1, 16, 10)
        self.assertEqual(self.news(self.c).count(paper), 1)

    def test_state_tag_saves_data(self):
        s = self.state(self.a)
        self.assertEqual(self.call(f"state?have={s['tag']}", None, self.a), {"same": True})
        self.call("post", {"kind": "message", "text": "x"}, self.b)
        self.assertIn("posts", self.call(f"state?have={s['tag']}", None, self.a))

    def test_quick_answer_never_hides_news(self):
        """اختصار «مفيش جديد» مايخبيش تغيير من عضو تاني أو من الحسابات أو من الوقت"""
        same = lambda t, s: self.call(f"state?have={s['tag']}", None, t) == {"same": True}
        pid = lambda: self.state(self.b)["posts"][0]["id"]
        changes = [
            lambda: self.call("post", {"kind": "message", "text": "x"}, self.b),
            lambda: self.call("reply", {"id": pid(), "answer": "x"}, self.c),
            lambda: self.call("post_delete", {"id": pid()}, self.b),
            lambda: self.call("rename_me", {"name": "اسم جديد"}, self.b),
            lambda: self.call("family_rename", {"name": "اسم جديد"}, self.a),
            lambda: self.call("member_levels", {"user": self.ids[1], "levels": {"money": 1}}, self.a),
            lambda: self.call("member_remove", {"user": self.ids[2]}, self.a),
            lambda: self.next_day(),
        ]
        for i, change in enumerate(changes):
            s = self.state(self.b)
            self.assertTrue(same(self.b, s), i)
            with mock.patch.object(type(self.app), "state", side_effect=AssertionError):
                self.assertTrue(same(self.b, s), i)  # من غير ما يبني البيانات
            change()
            self.assertFalse(same(self.b, s), i)

    def test_two_server_copies_see_each_other(self):
        import accounts
        s = self.state(self.b)
        other = accounts.App(self.dir.name)
        self.addCleanup(other.close)
        first, self.app = self.app, other
        self.call("post", {"kind": "message", "text": "من النسخة التانية"}, self.a)
        self.app = first
        self.assertIn("posts", self.call(f"state?have={s['tag']}", None, self.b))

    def test_news_with_state(self):
        s = self.state(self.a)
        self.assertNotIn("news", s)
        last = self.call("notifications?after=0", None, self.a)["last"]
        self.call("thanks_add", {"target": self.ids[0], "text": "x"}, self.b)
        full = self.call(f"state?have={s['tag']}&after={last}", None, self.a)
        self.assertEqual(([n["title"] for n in full["news"]], len(full["thanks"])), (["كلمة شكر من mona 💛"], 1))
        again = self.call(f"state?have={full['tag']}&after={last}", None, self.a)  # مفيش جديد في البيانات بس التنبيه يوصل
        self.assertEqual((again["same"], len(again["news"])), (True, 1))
        self.assertEqual(self.call(f"state?have={full['tag']}&after={full['news'][-1]['id']}", None, self.a), {"same": True, "news": []})

    def test_gzip(self):
        import gzip
        import server
        self.call("post", {"kind": "message", "text": "كلام " * 90}, self.b)
        h = {"Authorization": "Bearer " + self.a}
        plain = server.respond(self.app, None, "GET", "/api/state", h)[2]
        code, headers, small = server.respond(self.app, None, "GET", "/api/state", h | {"Accept-Encoding": "gzip, br"})
        self.assertEqual((headers["Content-Encoding"], json.loads(gzip.decompress(small))), ("gzip", json.loads(plain)))
        self.assertLess(len(small) * 2, len(plain))

    def test_leaving_member(self):
        self.call("answer", {"text": "كلام شخصي"}, self.c)
        self.call("mood_set", {"mood": 1, "note": "كلام شخصي"}, self.c)
        self.call("quiet_join", {"id": self.call("quiet_start", {"minutes": 30}, self.a)["state"]["quiet"]["id"]}, self.c)
        self.call("memory_add", {"text": "ذكرى للعيلة"}, self.c)
        self.call("occasion_save", {"name": "kid", "kind": "birthday", "month": 5, "day": 1, "person": self.ids[2]}, self.a)
        self.call("account_delete", {"confirm": PW}, self.c)
        self.call("answer", {"text": "x"}, self.a)
        s = json.dumps(self.state(self.a), ensure_ascii=False)
        self.assertNotIn("كلام شخصي", s)
        self.assertIn("ذكرى للعيلة", s)
        self.assertIsNone(self.state(self.a)["occasions"][0]["person"])
        self.assertEqual((self.state(self.a)["quiet"]["in"], self.state(self.a)["moods"]), ([self.ids[0]], {}))


class IdeasTest(unittest.TestCase):
    def test_bank(self):
        for bank in (ideas.QUESTIONS, ideas.CHALLENGES, ideas.RAMADAN, ideas.OPENERS):
            self.assertEqual(len(set(bank)), len(bank))
            self.assertTrue(all(8 < len(x) < 90 for x in bank))
        self.assertTrue(all(q.endswith("؟") for q in ideas.QUESTIONS + ideas.RAMADAN + ideas.OPENERS))
        self.assertEqual(len(ideas.RAMADAN), 30)
        self.assertGreaterEqual(len(ideas.QUESTIONS), 60)

    def test_known_holidays(self):
        """تواريخ حقيقية. الهجري مسموح له بيوم فرق عن الرؤية"""
        near = {"ramadan": ["2025-03-01", "2026-02-18"], "fitr": ["2025-03-30", "2026-03-20"], "adha": ["2025-06-06", "2026-05-27"],
                "mawlid": ["2025-09-04", "2026-08-25"]}
        exact = {"easter": ["2025-04-20", "2026-04-12", "2027-05-02"], "spring": ["2025-04-21", "2026-04-13", "2027-05-03"], "mother": ["2027-03-21"]}
        for table, slack in ((near, 1), (exact, 0)):
            for code, days in table.items():
                for d in map(dt.date.fromisoformat, days):
                    got = seasons.season_date(code, dt.date(d.year, 1, 1))
                    self.assertLessEqual(abs((got - d).days), slack, (code, d, got))

    def test_every_season_always_has_a_next_date(self):
        for y in range(2026, 2060):
            for code in seasons.SEASONS:
                for start in (dt.date(y, 1, 1), dt.date(y, 7, 15), dt.date(y, 12, 31)):
                    self.assertTrue(0 <= (seasons.season_date(code, start) - start).days <= 384, (code, start))

    def test_ramadan_days(self):
        first = seasons.season_date("ramadan", dt.date(2027, 1, 1))
        days = [seasons.ramadan_day(first + dt.timedelta(i)) for i in range(-1, 32)]
        self.assertEqual(days[:3] + days[-2:], [0, 1, 2, 0, 0])
        self.assertEqual(max(days), 30)

    def test_advance_keeps_original_day(self):
        d, got = dt.date(2027, 12, 31), []
        for _ in range(4):
            d = common.advance(d, 30, 31)
            got.append(d.isoformat())
        self.assertEqual(got, ["2028-01-31", "2028-02-29", "2028-03-31", "2028-04-30"])
        self.assertEqual(common.advance(dt.date(2028, 2, 29), 365, 29), dt.date(2029, 2, 28))
        self.assertEqual(common.advance(dt.date(2027, 1, 1), 14), dt.date(2027, 1, 15))


if __name__ == "__main__":
    unittest.main()
