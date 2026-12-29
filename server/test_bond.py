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
        self.assertEqual(w["did"], {"meals": 0, "answers": 1, "plans": 1, "calls": 1, "memories": 1, "thanks": 9, "challenge": 1})
        self.assertEqual((w["drops"], w["stage"]), (2 + 4 + 2 + 1 + 6 + 3, 3))


class PlansTest(BondBase):
    def test_plan(self):
        when = int(dt.datetime(2027, 1, 8, 18).timestamp())
        self.call("plan_add", {"title": "عشا عند تيتة", "place": "شبرا", "at": when}, self.b)
        self.assertIn("mona عايز يلمّ العيلة 🎈", self.news(self.a))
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
        self.assertIn("تيتة وحشاه مكالمتكم 📞", self.news(self.c))
        s = self.call("call_add", {"id": r["id"], "note": "صحتها أحسن"}, self.b)["state"]["relatives"][0]
        self.assertEqual((s["left"], s["calls"][0]["note"]), (3, "صحتها أحسن"))
        self.call("call_undo", {"id": r["id"]}, self.a)  # مش بتاعته
        self.assertEqual(len(self.state(self.a)["relatives"][0]["calls"]), 1)
        self.call("call_undo", {"id": r["id"]}, self.b)
        self.assertEqual(self.state(self.a)["relatives"][0]["left"], 0)

    def test_thanks(self):
        self.assertEqual(self.code("thanks_add", {"target": self.ids[0], "text": "x"}, self.a), 400)
        self.assertEqual(self.code("thanks_add", {"target": 999, "text": "x"}, self.a), 400)
        self.call("thanks_add", {"target": self.ids[1], "text": "على الغدا"}, self.a)
        self.assertIn("omar بيشكرك 💛", self.news(self.b))
        self.assertNotIn("omar بيشكرك 💛", self.news(self.c))
        tid = self.state(self.c)["thanks"][0]["id"]
        self.call("thanks_delete", {"id": tid}, self.b)
        self.assertEqual(len(self.state(self.c)["thanks"]), 1)
        self.call("thanks_delete", {"id": tid}, self.a)
        self.assertEqual(self.state(self.c)["thanks"], [])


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
        self.assertEqual(([n["title"] for n in full["news"]], len(full["thanks"])), (["mona بيشكرك 💛"], 1))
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
        self.call("memory_add", {"text": "ذكرى للعيلة"}, self.c)
        self.call("occasion_save", {"name": "kid", "kind": "birthday", "month": 5, "day": 1, "person": self.ids[2]}, self.a)
        self.call("account_delete", {"confirm": PW}, self.c)
        self.call("answer", {"text": "x"}, self.a)
        s = json.dumps(self.state(self.a), ensure_ascii=False)
        self.assertNotIn("كلام شخصي", s)
        self.assertIn("ذكرى للعيلة", s)
        self.assertIsNone(self.state(self.a)["occasions"][0]["person"])


class IdeasTest(unittest.TestCase):
    def test_bank(self):
        for bank in (ideas.QUESTIONS, ideas.CHALLENGES):
            self.assertEqual(len(set(bank)), len(bank))
            self.assertTrue(all(8 < len(x) < 90 for x in bank))
        self.assertTrue(all(q.endswith("؟") for q in ideas.QUESTIONS))
        self.assertGreaterEqual(len(ideas.QUESTIONS), 60)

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
