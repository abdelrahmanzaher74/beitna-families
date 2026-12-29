"""كل اللي بيقرّب العيلة من بعض. متاح لكل الأعضاء من غير صلاحيات.

الفكرة: كل حاجة حلوة العيلة بتعملها سوا بتكبّر شجرة الأسبوع. الشجرة بتاعة العيلة كلها،
ومفيش أي مكان بيقارن فرد بفرد.
"""
import base64
import binascii
import datetime as dt

from common import DAY, ApiError, choice, date, day_in, integer, midnight, short, text, today, ts, week_start
from ideas import CHALLENGES, OPENERS, QUESTIONS, RAMADAN
from seasons import MOVING, SEASONS, ramadan_day, season_date

BOND_ACTIONS = dict.fromkeys((
    "answer", "question_ask", "gather_set", "gather_config", "plan_add", "plan_vote", "plan_delete",
    "occasion_save", "occasion_delete", "relative_save", "relative_delete", "call_add", "call_undo",
    "thanks_add", "thanks_delete", "memory_add", "memory_delete", "heart", "challenge_toggle", "prefs_set",
    "mood_set", "quiet_start", "quiet_join", "quiet_stop", "capsule_add", "capsule_delete", "season_toggle"))

BOND_SCHEMA = """
CREATE TABLE IF NOT EXISTS questions(day TEXT PRIMARY KEY, text TEXT, by INTEGER, bank INTEGER DEFAULT 0);
CREATE TABLE IF NOT EXISTS moods(day TEXT, user INTEGER, mood INTEGER, note TEXT, PRIMARY KEY(day, user));
CREATE TABLE IF NOT EXISTS quiet(id INTEGER PRIMARY KEY AUTOINCREMENT, by INTEGER, minutes INTEGER, at INTEGER, stopped INTEGER DEFAULT 0);
CREATE TABLE IF NOT EXISTS quiet_in(quiet INTEGER, user INTEGER, PRIMARY KEY(quiet, user));
CREATE TABLE IF NOT EXISTS capsules(id INTEGER PRIMARY KEY AUTOINCREMENT, by INTEGER, text TEXT, open_on TEXT, at INTEGER);
CREATE TABLE IF NOT EXISTS asked(id INTEGER PRIMARY KEY AUTOINCREMENT, text TEXT, by INTEGER);
CREATE TABLE IF NOT EXISTS answers(day TEXT, user INTEGER, text TEXT, at INTEGER, PRIMARY KEY(day, user));
CREATE TABLE IF NOT EXISTS gather(day TEXT, user INTEGER, status TEXT, PRIMARY KEY(day, user));
CREATE TABLE IF NOT EXISTS plans(id INTEGER PRIMARY KEY AUTOINCREMENT, by INTEGER, title TEXT, place TEXT, note TEXT, at INTEGER, every INTEGER);
CREATE TABLE IF NOT EXISTS votes(plan INTEGER, user INTEGER, vote TEXT, PRIMARY KEY(plan, user));
CREATE TABLE IF NOT EXISTS occasions(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, kind TEXT, month INTEGER, day INTEGER, year INTEGER, person INTEGER, by INTEGER, code TEXT);
CREATE TABLE IF NOT EXISTS relatives(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, phone TEXT, every_days INTEGER, since TEXT, by INTEGER);
CREATE TABLE IF NOT EXISTS calls(id INTEGER PRIMARY KEY AUTOINCREMENT, relative INTEGER, user INTEGER, note TEXT, at INTEGER);
CREATE TABLE IF NOT EXISTS thanks(id INTEGER PRIMARY KEY AUTOINCREMENT, sender INTEGER, target INTEGER, text TEXT, at INTEGER);
CREATE TABLE IF NOT EXISTS memories(id INTEGER PRIMARY KEY AUTOINCREMENT, by INTEGER, text TEXT, day TEXT, photo INTEGER, at INTEGER);
CREATE TABLE IF NOT EXISTS photos(memory INTEGER PRIMARY KEY, data BLOB);
CREATE TABLE IF NOT EXISTS hearts(memory INTEGER, user INTEGER, PRIMARY KEY(memory, user));
CREATE TABLE IF NOT EXISTS challenges(week TEXT, user INTEGER, at INTEGER, PRIMARY KEY(week, user));
CREATE TABLE IF NOT EXISTS prefs(user INTEGER PRIMARY KEY, daily INTEGER);
"""

GATHER = {"yes", "late", "no"}
# الجمل كلها بتنفع للراجل والست: «شكر من منى» مش «منى بيشكرك»
VOTES = {"yes": "هاجي", "maybe": "يمكن", "no": "مش هقدر"}
REPEATS = (0, 7, 14, 28)  # بالأسابيع، عشان تفضل في نفس اليوم
OCCASIONS = {"birthday": "عيد ميلاد", "anniversary": "عيد جواز", "other": "مناسبة"}

# كل حاجة بتزوّد الشجرة كام، وأقصى عدد يتحسب في الأسبوع
WEIGHTS = {"meals": (3, 7), "answers": (2, 7), "plans": (4, 3), "calls": (2, 6), "memories": (1, 5), "thanks": (1, 6), "challenge": (3, 1),
           "quiet": (4, 3)}
STAGES = (1, 6, 14, 26, 40)

MAX_PHOTO = 350_000
MAX_PHOTOS = 30_000_000


def clean_jpeg(b):
    """يشيل بيانات المكان والموبايل المستخبية في الصورة. بيرفض أي ملف مش JPEG سليم."""
    bad = ApiError("الصورة دي مش مدعومة")
    if b[:2] != b"\xff\xd8":
        raise bad
    out, i, scan = bytearray(b"\xff\xd8"), 2, False
    while True:
        j = b.find(b"\xff", i)
        if j < 0 or j + 1 >= len(b) or (not scan and j != i):
            raise bad
        m = b[j + 1]
        if m == 0xFF:  # حشو
            out += b[i:j] if scan else b""
            i = j + 1
            continue
        if scan and (m == 0 or 0xD0 <= m <= 0xD7):  # جزء من بيانات الصورة نفسها
            out += b[i:j + 2]
            i = j + 2
            continue
        out += b[i:j]
        if m == 0xD9:  # النهاية: أي حاجة متلزقة بعدها مش بتتاخد
            return bytes(out + b"\xff\xd9") if scan else _raise(bad)
        n = int.from_bytes(b[j + 2:j + 4], "big")
        if n < 2 or j + 2 + n > len(b):
            raise bad
        # APP0 وAPP14 محتاجينهم للألوان. باقي APP والتعليقات بيشيلوا مكان ونوع الموبايل
        if not (0xE1 <= m <= 0xED or m in (0xEF, 0xFE)):
            out += b[j:j + 2 + n]
        i = j + 2 + n
        scan = m == 0xDA or scan


def _raise(e):
    raise e


def next_date(month, day, start):
    for y in (start.year, start.year + 1):
        d = day_in(y, month, day)
        if d >= start:
            return d


class Bond:
    # ---------- سؤال اليوم ----------
    def question(self, day):
        """نفس السؤال لكل العيلة. اللي العيلة كتبته بييجي قبل اللي من البنك."""
        d = day.isoformat()
        got = self.q("SELECT * FROM questions WHERE day=?", d)
        if not got:
            mine = self.q("SELECT * FROM asked ORDER BY id LIMIT 1")
            if mine:
                self.x("DELETE FROM asked WHERE id=?", mine[0]["id"])
                txt, by, bank = mine[0]["text"], mine[0]["by"], 0
            elif self.ramadan(day):
                txt, by, bank = RAMADAN[self.ramadan(day) - 1], None, 0
            else:
                used = self.q("SELECT COUNT(*) n FROM questions WHERE bank=1")[0]["n"]
                txt, by, bank = QUESTIONS[used % len(QUESTIONS)], None, 1
            self.x("INSERT INTO questions VALUES(?,?,?,?)", d, txt, by, bank)
            got = self.q("SELECT * FROM questions WHERE day=?", d)
        return got[0]

    def streak(self, t):
        """كام يوم ورا بعض اتنين على الأقل جاوبوا. النهاردة لسه مخلصش فمابيكسرهاش."""
        days = {r["day"] for r in self.q("SELECT day FROM answers GROUP BY day HAVING COUNT(*)>1")}
        d, n = t if t.isoformat() in days else t - dt.timedelta(1), 0
        while d.isoformat() in days:
            n, d = n + 1, d - dt.timedelta(1)
        return n

    def do_answer(self, u, d, lv, members):
        day = today()
        self.question(day)
        before = self.q("SELECT user FROM answers WHERE day=?", day.isoformat())
        self.x("INSERT OR REPLACE INTO answers VALUES(?,?,?,?)", day.isoformat(), u["id"], text(d, "text", 500), ts())
        have = {r["user"] for r in before}
        if u["id"] not in have and len(members) > 1 and have | {u["id"]} >= {m["id"] for m in members}:
            self.notify(members, u["id"], None, "كلكم جاوبتوا 🎉", "افتح وشوف العيلة قالت إيه في سؤال النهاردة")

    def do_question_ask(self, u, d, lv, members):
        if self.q("SELECT COUNT(*) n FROM asked")[0]["n"] >= 14:
            raise ApiError("فيه أسئلة كتير مستنية دورها. جرب بعد كام يوم")
        self.x("INSERT INTO asked(text,by) VALUES(?,?)", text(d, "text", 200), u["id"])

    # ---------- لمّة الأكل ----------
    def do_gather_set(self, u, d, lv, members):
        day = today().isoformat()
        if not d.get("status"):
            self.x("DELETE FROM gather WHERE day=? AND user=?", day, u["id"])
            return
        self.x("INSERT OR REPLACE INTO gather VALUES(?,?,?)", day, u["id"], choice(d, "status", GATHER))
        yes = self.q("SELECT COUNT(*) n FROM gather WHERE day=? AND status='yes'", day)[0]["n"]
        if len(members) > 1 and yes == len(members) and self.get("full_table") != day:
            self.put("full_table", day)
            self.notify(members, u["id"], None, "كلكم جايين 🎉", f"العيلة كلها على {self.meal()} النهاردة")

    def meal(self):
        return "الفطار" if self.ramadan(today()) else self.get("meal", "الغدا")

    def do_gather_config(self, u, d, lv, members):
        self.need_manager(u)
        self.put("meal", text(d, "meal", 20))
        self.put("goal", integer(d, "goal", 1, 7))

    # ---------- لمّات وخروجات ----------
    def do_plan_add(self, u, d, lv, members):
        when = integer(d, "at")
        if not ts() - 3600 <= when <= ts() + 2 * 366 * 86400:
            raise ApiError("اختار ميعاد جاي")
        title, every = text(d, "title", 80), d.get("every") or 0
        if every not in REPEATS:
            raise ApiError("اختار بتتكرر كل قد إيه")
        if self.q("SELECT COUNT(*) n FROM plans WHERE at>?", ts() - DAY)[0]["n"] >= 50:
            raise ApiError("فيه 50 لمّة في القايمة. الغي حاجة منهم الأول")
        pid = self.x("INSERT INTO plans(by,title,place,note,at,every) VALUES(?,?,?,?,?,?)", u["id"], title,
                     text(d, "place", 80, False), text(d, "note", 300, False), when, every).lastrowid
        self.x("INSERT INTO votes VALUES(?,?,'yes')", pid, u["id"])
        self.notify(members, u["id"], None, f"دعوة للمّة من {u['name']} 🎈", title)

    def next_plan(self, p):
        """اللمّة الثابتة: المرة الجاية في نفس اليوم والساعة، والكل يرد من جديد"""
        when = dt.datetime.fromtimestamp(p["at"]) + dt.timedelta(p["every"])
        while when.timestamp() <= ts():  # لو العيلة غابت، المواعيد اللي فاتت بتتعدى
            when += dt.timedelta(p["every"])
        self.x("INSERT INTO plans(by,title,place,note,at,every) VALUES(?,?,?,?,?,?)",
               p["by"], p["title"], p["place"], p["note"], int(when.timestamp()), p["every"])
        self.x("UPDATE plans SET every=0 WHERE id=?", p["id"])
        return when

    def plan(self, d):
        p = self.q("SELECT * FROM plans WHERE id=?", integer(d, "id"))
        if not p:
            raise ApiError("اللمّة دي اتلغت", 404)
        return p[0]

    def do_plan_vote(self, u, d, lv, members):
        p, v = self.plan(d), choice(d, "vote", VOTES)
        old = self.q("SELECT vote FROM votes WHERE plan=? AND user=?", p["id"], u["id"])
        self.x("INSERT OR REPLACE INTO votes VALUES(?,?,?)", p["id"], u["id"], v)
        if p["by"] != u["id"] and (not old or old[0]["vote"] != v):
            self.notify(members, u["id"], p["by"], f"{u['name']}: {VOTES[v]}", p["title"])

    def do_plan_delete(self, u, d, lv, members):
        p = self.plan(d)
        self.need_author(u, p["by"])
        again = self.next_plan(p) if d.get("once") and p["every"] else None
        self.x("DELETE FROM plans WHERE id=?", p["id"])
        self.x("DELETE FROM votes WHERE plan=?", p["id"])
        if p["at"] > ts():
            self.notify(members, u["id"], None, "لمّة اتلغت", p["title"] + (f". المرة الجاية {short(again.date())}" if again else ""))

    # ---------- مناسبات ----------
    def do_occasion_save(self, u, d, lv, members):
        month, day = integer(d, "month", 1, 12), integer(d, "day", 1, 31)
        if day_in(2024, month, day).day != day:  # 2024 كبيسة، فـ29 فبراير مقبول
            raise ApiError("اليوم ده مش موجود في الشهر")
        year = integer(d, "year", 1900, today().year) if d.get("year") else None
        person = integer(d, "person") if d.get("person") else None
        if person and person not in [m["id"] for m in members]:
            raise ApiError("العضو ده مش في العيلة", 404)
        vals = (text(d, "name", 60), choice(d, "kind", OCCASIONS), month, day, year, person)
        if d.get("id"):
            self.x("UPDATE occasions SET name=?,kind=?,month=?,day=?,year=?,person=? WHERE id=? AND code IS NULL", *vals, integer(d, "id"))
        else:
            self.limit_rows("occasions", 200)
            self.x("INSERT INTO occasions(name,kind,month,day,year,person,by) VALUES(?,?,?,?,?,?,?)", *vals, u["id"])

    def do_season_toggle(self, u, d, lv, members):
        """مناسبة جاهزة بتاريخ بيتحسب لوحده: رمضان، الأعياد، شم النسيم"""
        code = choice(d, "code", SEASONS)
        old = self.q("SELECT id FROM occasions WHERE code=?", code)
        if old:
            self.delete_own(u, "occasions", old[0]["id"])
            return
        self.limit_rows("occasions", 200)
        self.x("INSERT INTO occasions(name,kind,by,code) VALUES(?,'season',?,?)", SEASONS[code][0], u["id"], code)

    def ramadan(self, day):
        """يوم كام في رمضان، للعيلة اللي ضافته بس"""
        n = ramadan_day(day)
        return n if n and self.q("SELECT 1 FROM occasions WHERE code='ramadan'") else 0

    def occasions_state(self, t):
        out = self.q("SELECT * FROM occasions")
        for o in out:
            nxt = season_date(o["code"], t) if o["code"] else next_date(o["month"], o["day"], t)
            o["left"], o["age"] = (nxt - t).days, nxt.year - o["year"] if o["year"] else None
            if o["code"]:
                o["month"], o["day"], o["icon"], o["about"] = nxt.month, nxt.day, SEASONS[o["code"]][1], o["code"] in MOVING
        return sorted(out, key=lambda o: (o["left"], o["name"]))

    def do_occasion_delete(self, u, d, lv, members):
        self.delete_own(u, "occasions", integer(d, "id"))

    # ---------- صلة الرحم ----------
    def do_relative_save(self, u, d, lv, members):
        phone = "".join(c for c in text(d, "phone", 30, False) if c in "+0123456789")
        vals = (text(d, "name", 60), phone, integer(d, "every_days", 1, 366))
        if d.get("id"):
            self.x("UPDATE relatives SET name=?,phone=?,every_days=? WHERE id=?", *vals, integer(d, "id"))
        else:
            self.limit_rows("relatives", 100)
            self.x("INSERT INTO relatives(name,phone,every_days,since,by) VALUES(?,?,?,?,?)", *vals, today().isoformat(), u["id"])

    def do_relative_delete(self, u, d, lv, members):
        rid = integer(d, "id")
        self.delete_own(u, "relatives", rid)
        self.x("DELETE FROM calls WHERE relative=?", rid)

    def do_call_add(self, u, d, lv, members):
        r = self.q("SELECT * FROM relatives WHERE id=?", integer(d, "id"))
        if not r:
            raise ApiError("الاسم ده مش موجود", 404)
        note = text(d, "note", 200, False)
        self.x("INSERT INTO calls(relative,user,note,at) VALUES(?,?,?,?)", r[0]["id"], u["id"], note, ts())
        self.notify(members, u["id"], None, f"مكالمة مع {r[0]['name']} 📞", f"من {u['name']}" + (f": {note}" if note else ""))

    def do_call_undo(self, u, d, lv, members):
        self.x("DELETE FROM calls WHERE id=(SELECT id FROM calls WHERE relative=? AND user=? AND at>=? ORDER BY id DESC LIMIT 1)",
               integer(d, "id"), u["id"], midnight(today()))

    def relatives_state(self, t):
        out, used = self.q("SELECT r.*, (SELECT COUNT(*) FROM calls WHERE relative=r.id) n FROM relatives r ORDER BY id"), set()
        for r in out:
            r["calls"] = self.q("SELECT user,note,at FROM calls WHERE relative=? ORDER BY id DESC LIMIT 5", r["id"])
            last = dt.date.fromtimestamp(r["calls"][0]["at"]) if r["calls"] else dt.date.fromisoformat(r["since"])
            r["left"] = (last + dt.timedelta(r["every_days"]) - t).days
            # سؤال يفتح الكلام: بيتغير بعد كل مكالمة، ومش نفس سؤال قريب تاني
            i = (r["id"] * 7 + r.pop("n")) % len(OPENERS)
            while i in used and len(used) < len(OPENERS):
                i = (i + 1) % len(OPENERS)
            used.add(i)
            r["ask"] = OPENERS[i]
        return sorted(out, key=lambda r: (r["left"], r["name"]))

    # ---------- شكرًا ----------
    def do_thanks_add(self, u, d, lv, members):
        to = integer(d, "target")
        if to == u["id"] or to not in [m["id"] for m in members]:
            raise ApiError("اختار حد من العيلة")
        body = text(d, "text", 200)
        self.x("INSERT INTO thanks(sender,target,text,at) VALUES(?,?,?,?)", u["id"], to, body, ts())
        self.notify(members, u["id"], to, f"كلمة شكر من {u['name']} 💛", body)

    def do_thanks_delete(self, u, d, lv, members):
        self.x("DELETE FROM thanks WHERE id=? AND sender=?", integer(d, "id"), u["id"])

    # ---------- ذكريات ----------
    def do_memory_add(self, u, d, lv, members):
        photo = None
        if d.get("photo"):
            try:
                raw = base64.b64decode(str(d["photo"]), validate=True)
            except (binascii.Error, ValueError):
                raise ApiError("الصورة دي مش مدعومة")
            photo = clean_jpeg(raw)
            if len(photo) > MAX_PHOTO:
                raise ApiError("الصورة كبيرة")
            if self.q("SELECT COALESCE(SUM(LENGTH(data)),0) n FROM photos")[0]["n"] + len(photo) > MAX_PHOTOS:
                raise ApiError("مساحة صور العيلة خلصت. امسح صور قديمة")
        body = text(d, "text", 500, required=not photo)
        day = date(d.get("day") or today())
        if day > today().isoformat():
            raise ApiError("الذكرى لازم تبقى حصلت")
        self.limit_rows("memories", 5000)
        mid = self.x("INSERT INTO memories(by,text,day,photo,at) VALUES(?,?,?,?,?)", u["id"], body, day, int(bool(photo)), ts()).lastrowid
        if photo:
            self.x("INSERT INTO photos VALUES(?,?)", mid, photo)
        self.notify(members, u["id"], None, f"ذكرى جديدة من {u['name']} 📷", body or "صورة")

    def do_memory_delete(self, u, d, lv, members):
        mid = integer(d, "id")
        self.delete_own(u, "memories", mid)
        self.x("DELETE FROM photos WHERE memory=?", mid)
        self.x("DELETE FROM hearts WHERE memory=?", mid)

    def do_heart(self, u, d, lv, members):
        mid = integer(d, "id")
        if self.x("DELETE FROM hearts WHERE memory=? AND user=?", mid, u["id"]).rowcount:
            return
        if not self.q("SELECT 1 FROM memories WHERE id=?", mid):
            raise ApiError("الذكرى دي اتمسحت", 404)
        self.x("INSERT INTO hearts VALUES(?,?)", mid, u["id"])

    def memories(self, where="1", *a, limit=40):
        out = self.q(f"SELECT * FROM memories WHERE {where} ORDER BY day DESC, id DESC LIMIT {int(limit)}", *a)
        for m in out:
            m["hearts"] = [h["user"] for h in self.q("SELECT user FROM hearts WHERE memory=? ORDER BY user", m["id"])]
        return out

    def photo(self, mid):
        r = self.q("SELECT data FROM photos WHERE memory=?", mid)
        if not r:
            raise ApiError("الصورة مش موجودة", 404)
        return r[0]["data"]

    # ---------- عاملين إيه النهاردة ----------
    def do_mood_set(self, u, d, lv, members):
        day, mood = today().isoformat(), integer(d, "mood", 0, 5)
        if not mood:
            self.x("DELETE FROM moods WHERE day=? AND user=?", day, u["id"])
            return
        note = text(d, "note", 140, False)
        self.x("INSERT OR REPLACE INTO moods VALUES(?,?,?,?)", day, u["id"], mood, note)
        # رقم 1 معناه «نفسي حد جنبي»، والتطبيق بيقول قبلها إن العيلة هيوصلها. مرة واحدة في اليوم
        if mood == 1 and self.get(f"need{u['id']}") != day:
            self.put(f"need{u['id']}", day)
            self.notify(members, u["id"], None, f"{u['name']}: نفسي حد جنبي 💛", note or "كلمة منك هتفرق النهاردة", urgent=True)

    # ---------- ساعة من غير موبايلات ----------
    def quiet_now(self):
        r = self.q("SELECT * FROM quiet WHERE stopped=0 AND at+minutes*60>? ORDER BY id DESC LIMIT 1", ts())
        return r[0] if r else None

    def do_quiet_start(self, u, d, lv, members):
        minutes = integer(d, "minutes", 15, 240)
        if self.quiet_now():
            raise ApiError("فيه قعدة شغالة دلوقتي. ادخل معاهم")
        qid = self.x("INSERT INTO quiet(by,minutes,at) VALUES(?,?,?)", u["id"], minutes, ts()).lastrowid
        self.x("INSERT INTO quiet_in VALUES(?,?)", qid, u["id"])
        self.notify(members, u["id"], None, "سيبوا الموبايلات وتعالوا 📵", f"قعدة {minutes} دقيقة مع {u['name']} من غير موبايلات")

    def quiet_active(self, d):
        now_on = self.quiet_now()
        if not now_on or now_on["id"] != integer(d, "id"):
            raise ApiError("القعدة دي خلصت", 404)
        return now_on

    def do_quiet_join(self, u, d, lv, members):
        qid = self.quiet_active(d)["id"]
        if not self.x("DELETE FROM quiet_in WHERE quiet=? AND user=?", qid, u["id"]).rowcount:
            self.x("INSERT INTO quiet_in VALUES(?,?)", qid, u["id"])

    def do_quiet_stop(self, u, d, lv, members):
        on = self.quiet_active(d)
        self.need_author(u, on["by"])
        self.x("UPDATE quiet SET stopped=1 WHERE id=?", on["id"])

    def quiet_state(self):
        """الشغالة دلوقتي، أو اللي خلصت من شوية عشان نقولهم برافو"""
        r = self.q("SELECT id,by,minutes,at FROM quiet WHERE stopped=0 AND at+minutes*60>? ORDER BY id DESC LIMIT 1", ts() - 6 * 3600)
        if not r:
            return None
        ends, inside = r[0]["at"] + r[0]["minutes"] * 60, [x["user"] for x in self.q("SELECT user FROM quiet_in WHERE quiet=? ORDER BY user", r[0]["id"])]
        return {**r[0], "ends": ends, "in": inside} if ends > ts() or len(inside) > 1 else None

    # ---------- رسايل للمستقبل ----------
    def do_capsule_add(self, u, d, lv, members):
        open_on = date(d.get("open_on"))
        if not today().isoformat() < open_on <= day_in(today().year + 20, today().month, today().day).isoformat():
            raise ApiError("اختار يوم جاي، ولحد 20 سنة")
        self.limit_rows("capsules", 200)
        self.x("INSERT INTO capsules(by,text,open_on,at) VALUES(?,?,?,?)", u["id"], text(d, "text", 2000), open_on, ts())
        self.notify(members, u["id"], None, f"رسالة للمستقبل من {u['name']} 💌", f"هتتفتح يوم {short(dt.date.fromisoformat(open_on))}")

    def do_capsule_delete(self, u, d, lv, members):
        self.delete_own(u, "capsules", integer(d, "id"))

    def capsules_state(self, t):
        """نص الرسالة مابيطلعش من السيرفر قبل يومها، حتى لصاحبها"""
        out = self.q("SELECT * FROM capsules ORDER BY open_on, id")
        for c in out:
            c["left"] = (dt.date.fromisoformat(c["open_on"]) - t).days
            if c["left"] > 0:
                del c["text"]
        return out

    # ---------- تحدي الأسبوع ----------
    def challenge(self, week):
        return CHALLENGES[(week - dt.date(2026, 1, 3)).days // 7 % len(CHALLENGES)]

    def do_challenge_toggle(self, u, d, lv, members):
        w = week_start(today()).isoformat()
        if not self.x("DELETE FROM challenges WHERE week=? AND user=?", w, u["id"]).rowcount:
            self.x("INSERT INTO challenges VALUES(?,?,?)", w, u["id"], ts())

    def do_prefs_set(self, u, d, lv, members):
        self.x("INSERT OR REPLACE INTO prefs VALUES(?,?)", u["id"], int(bool(d.get("daily"))))

    def daily_on(self, uid):
        r = self.q("SELECT daily FROM prefs WHERE user=?", uid)
        return not r or bool(r[0]["daily"])

    # ---------- شجرة الأسبوع ----------
    def together(self, start, members):
        """أيام كل حاجة العيلة عملتها سوا من يوم start. بيتحسب من البيانات نفسها، فمفيش عداد يتلخبط."""
        d0, t0 = start.isoformat(), midnight(start)
        enough = max(2, (len(members) + 1) // 2)  # نص العيلة على الأقل
        found = {
            "meals": self.q("SELECT day FROM gather WHERE status='yes' AND day>=? GROUP BY day HAVING COUNT(*)>=?", d0, enough),
            "answers": self.q("SELECT day FROM answers WHERE day>=? GROUP BY day HAVING COUNT(*)>1", d0),
            # لمّة حصلت فعلًا، واتنين على الأقل كانوا جايين
            "plans": self.q("SELECT at FROM plans p WHERE at>=? AND at<=? AND (SELECT COUNT(*) FROM votes WHERE plan=p.id AND vote='yes')>1", t0, ts()),
            # نفس القريب في نفس اليوم مكالمة واحدة
            "calls": self.q("SELECT MIN(at) at FROM calls WHERE at>=? GROUP BY relative, date(at,'unixepoch','localtime')", t0),
            "memories": self.q("SELECT at FROM memories WHERE at>=?", t0),
            "thanks": self.q("SELECT at FROM thanks WHERE at>=?", t0),
            "challenge": self.q("SELECT week day FROM challenges WHERE week>=? GROUP BY week HAVING COUNT(*)>1", d0),
            # كملت للآخر واتنين على الأقل كانوا فيها
            "quiet": self.q("SELECT at FROM quiet q WHERE stopped=0 AND at>=? AND at+minutes*60<=? AND (SELECT COUNT(*) FROM quiet_in WHERE quiet=q.id)>1", t0, ts()),
        }
        return {k: [dt.date.fromisoformat(r["day"]) if "day" in r else dt.date.fromtimestamp(r["at"]) for r in rows] for k, rows in found.items()}

    def weeks(self, this, members, count=8):
        did = {this - dt.timedelta(7 * i): dict.fromkeys(WEIGHTS, 0) for i in range(count)}
        for kind, days in self.together(this - dt.timedelta(7 * (count - 1)), members).items():
            for w in map(week_start, days):
                if w in did:
                    did[w][kind] += 1
        out = []
        for w, n in did.items():
            drops = sum(each * min(n[k], top) for k, (each, top) in WEIGHTS.items())
            out.append({"start": w.isoformat(), "did": n, "drops": drops, "stage": sum(drops >= x for x in STAGES)})
        return out

    def books(self):
        """السنين اللي ليها كتاب"""
        return [int(r["y"]) for r in self.q("SELECT DISTINCT substr(day,1,4) y FROM memories UNION SELECT DISTINCT substr(day,1,4) FROM answers ORDER BY 1 DESC")]

    # ---------- اللي بيتبعت للتطبيق ----------
    def bond_state(self, uid, members):
        t = today()
        d = t.isoformat()
        q = self.question(t)  # tick بيكون عملها قبل القراية
        answers = self.q("SELECT user,text FROM answers WHERE day=? ORDER BY at", d)
        mine = any(a["user"] == uid for a in answers)
        past = self.q("SELECT * FROM questions WHERE day<? AND day IN (SELECT day FROM answers) ORDER BY day DESC LIMIT 14", d)
        for p in past:
            p["answers"] = self.q("SELECT user,text FROM answers WHERE day=? ORDER BY at", p["day"])
        plans = self.q("SELECT * FROM plans WHERE at>? ORDER BY at", ts() - 86400)
        for p in plans:
            p["votes"] = {str(v["user"]): v["vote"] for v in self.q("SELECT * FROM votes WHERE plan=?", p["id"])}
        this = week_start(t)
        first = min([r["d"] for r in self.q("SELECT MIN(day) d FROM questions")] + [d])
        w = this.isoformat()
        return {
            # نص الإجابات مابيطلعش من السيرفر أصلًا قبل ما تجاوب
            "question": {"day": d, "text": q["text"], "by": q["by"], "answered": [a["user"] for a in answers], "mine": mine,
                         "answers": answers if mine else [], "streak": self.streak(t), "past": past},
            "ramadan": self.ramadan(t),
            "books": self.books(),
            "moods": {str(m["user"]): {"mood": m["mood"], "note": m["note"]} for m in self.q("SELECT * FROM moods WHERE day=?", d)},
            "quiet": self.quiet_state(),
            "capsules": self.capsules_state(t),
            "gather": {"meal": self.meal(), "usual": self.get("meal", "الغدا"), "goal": int(self.get("goal", 3)),
                       "today": {str(g["user"]): g["status"] for g in self.q("SELECT * FROM gather WHERE day=?", d)}},
            "plans": plans,
            "occasions": self.occasions_state(t),
            "relatives": self.relatives_state(t),
            "thanks": self.q("SELECT * FROM thanks ORDER BY id DESC LIMIT 30"),
            "memories": self.memories(),
            "on_this_day": self.memories("substr(day,6)=? AND day<?", d[5:], d, limit=5),
            "challenge": {"text": self.challenge(this), "done": [c["user"] for c in self.q("SELECT user FROM challenges WHERE week=?", w)]},
            "weeks": [x for x in self.weeks(this, members) if x["start"] == w or x["start"] >= week_start(dt.date.fromisoformat(first)).isoformat()],
            "prefs": {"daily": self.daily_on(uid)},
        }

    def bond_notices(self, members):
        """تنبيهات اليوم، بتتعمل مرة واحدة كل صبح"""
        t = today()
        self.question(t)
        for m in members:
            if self.daily_on(m["id"]):
                self.notify([m], None, None, "سؤال النهاردة 💬", self.question(t)["text"])
        if t == week_start(t) and len(members) > 1 and self.weeks(t, members, 2)[1]["drops"]:
            self.notify(members, None, None, "جريدة الأسبوع نزلت 🗞️", "شوفوا عملتوا إيه سوا الأسبوع اللي فات")
        if (t.month, t.day) == (1, 1) and t.year - 1 in self.books():
            self.notify(members, None, None, f"كتاب {t.year - 1} جاهز 📖", "سنتكم كلها في صفحة. افتحوه سوا من «ذكريات»")
        for c in self.q("SELECT * FROM capsules WHERE open_on=?", t.isoformat()):
            who = next((m["name"] for m in members if m["id"] == c["by"]), "حد من العيلة")
            self.notify(members, None, None, "رسالة من الماضي اتفتحت 💌", f"من {who}، اتكتبت يوم {short(dt.date.fromtimestamp(c['at']))}")
        for o in self.occasions_state(t):
            left = o["left"]
            if o["code"]:
                name, icon, _, tip = SEASONS[o["code"]]
                if left == 0:
                    self.notify(members, None, None, f"النهاردة {name} {icon}", "كل سنة وأنتم طيبين ومتجمعين")
                elif left in (1, 7):
                    self.notify(members, None, None, f"{name} {'بكرة' if left == 1 else 'بعد أسبوع'}{' تقريبًا' if o['about'] else ''} {icon}", tip)
                continue
            name = f"{OCCASIONS[o['kind']]} {o['name']}" if o["kind"] != "other" else o["name"]
            if left == 0:
                self.notify(members, None, None, f"النهاردة {name} 🎉", "كلمة حلوة منك هتفرق")
            elif left in (1, 3):  # صاحب المناسبة مايوصلوش، عشان المفاجأة
                self.notify([m for m in members if m["id"] != o["person"]], None, None,
                            f"{name} {'بكرة' if left == 1 else 'بعد 3 أيام'} 🎁", "لسه فيه وقت لمفاجأة صغيرة")
        for r in self.relatives_state(t):
            if r["left"] <= 0 and r["left"] % 3 == 0:  # نفكّر كل 3 أيام، مش كل يوم
                self.notify(members, None, None, f"بقالنا كتير ماكلمناش {r['name']} 📞", f"مين هيتصل النهاردة؟ اسألوا مثلًا: {r['ask']}")
        for p in self.q("SELECT * FROM plans WHERE every>0 AND at<?", midnight(t)):
            self.next_plan(p)
        a = midnight(t + dt.timedelta(1))
        for p in self.q("SELECT * FROM plans WHERE at>=? AND at<?", a, a + 86400):
            votes = {v["user"]: v["vote"] for v in self.q("SELECT user,vote FROM votes WHERE plan=?", p["id"])}
            for m in members:
                if votes.get(m["id"]) != "no":
                    self.notify([m], None, None, "بكرة لمّتنا 🎈", p["title"] + ("" if m["id"] in votes else ". مستنيين ردك"))

    # ---------- مساعدات ----------
    def need_manager(self, u):
        if u["role"] not in ("owner", "admin"):
            raise ApiError("ده لمسؤول العيلة بس", 403)

    def need_author(self, u, by):
        if by != u["id"] and u["role"] not in ("owner", "admin"):
            raise ApiError("اللي ضافها أو مسؤول العيلة بس اللي يمسحها", 403)

    def delete_own(self, u, table, rid):
        r = self.q(f"SELECT by FROM {table} WHERE id=?", rid)
        if not r:
            raise ApiError("اتمسحت قبل كده", 404)
        self.need_author(u, r[0]["by"])
        self.x(f"DELETE FROM {table} WHERE id=?", rid)

    def limit_rows(self, table, top):
        if self.q(f"SELECT COUNT(*) n FROM {table}")[0]["n"] >= top:
            raise ApiError("وصلتوا لأقصى عدد هنا. امسح حاجة قديمة الأول")

    def forget_bond(self, uid):
        """إجاباته واختياراته الشخصية تتمسح. الذكريات والمكالمات بتاعة العيلة تفضل."""
        for t in ("answers", "gather", "votes", "hearts", "challenges", "prefs", "moods", "quiet_in"):
            self.x(f"DELETE FROM {t} WHERE user=?", uid)
        self.x("UPDATE occasions SET person=NULL WHERE person=?", uid)
        self.x("DELETE FROM thanks WHERE target=? OR sender=?", uid, uid)
        self.x("DELETE FROM settings WHERE k=?", f"need{uid}")
