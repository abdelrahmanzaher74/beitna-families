"""ماما وبابا والأولاد: طلبات الأولاد والرد عليها، المصروف، المكافآت، الجدول والتوصيل، المنيو، المقاسات، والأجازة."""
import datetime as dt
import json

from common import (DAY, ApiError, advance, choice, clock, date, integer, midnight, number, text, today, ts, week_start)
from groceries import key
from people import KIDS, PARENTS, RELATIONS, say

EDIT = 2
PARENT_ACTIONS = {
    **dict.fromkeys(("ask_add", "ask_answer", "ask_cancel", "ask_back", "allowance_set", "allowance_give", "purse_add", "purse_delete",
                     "reward_save", "reward_delete", "bonus_add", "routine_save", "routine_delete", "ride_set",
                     "wish_add", "wish_delete", "profile_set", "dayoff_add", "dayoff_take", "dayoff_delete")),
    "menu_set": ("meals", EDIT), "menu_shop": ("shopping", EDIT),
}

PARENT_SCHEMA = """
CREATE TABLE IF NOT EXISTS asks(id INTEGER PRIMARY KEY AUTOINCREMENT, user INTEGER, ask TEXT, title TEXT, who TEXT, until INTEGER, amount REAL,
    status TEXT, by INTEGER, answer TEXT, at INTEGER, closed INTEGER, late INTEGER DEFAULT 0);
CREATE TABLE IF NOT EXISTS allowance(user INTEGER PRIMARY KEY, amount REAL, every INTEGER, due TEXT, anchor INTEGER);
CREATE TABLE IF NOT EXISTS purse(id INTEGER PRIMARY KEY AUTOINCREMENT, user INTEGER, amount REAL, note TEXT, by INTEGER, at INTEGER);
CREATE TABLE IF NOT EXISTS rewards(id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT, icon TEXT, points INTEGER, by INTEGER);
CREATE TABLE IF NOT EXISTS bonus(id INTEGER PRIMARY KEY AUTOINCREMENT, user INTEGER, points INTEGER, note TEXT, by INTEGER, at INTEGER);
CREATE TABLE IF NOT EXISTS routine(id INTEGER PRIMARY KEY AUTOINCREMENT, user INTEGER, title TEXT, icon TEXT, days TEXT, time TEXT, place TEXT, driver INTEGER, by INTEGER);
CREATE TABLE IF NOT EXISTS rides(routine INTEGER, day TEXT, user INTEGER, PRIMARY KEY(routine, day));
CREATE TABLE IF NOT EXISTS menu(day TEXT PRIMARY KEY, text TEXT, recipe INTEGER, by INTEGER);
CREATE TABLE IF NOT EXISTS wishes(id INTEGER PRIMARY KEY AUTOINCREMENT, user INTEGER, text TEXT, at INTEGER);
CREATE TABLE IF NOT EXISTS profile(user INTEGER PRIMARY KEY, phone TEXT, sizes TEXT);
CREATE TABLE IF NOT EXISTS dayoff(id INTEGER PRIMARY KEY AUTOINCREMENT, user INTEGER, day TEXT, by INTEGER);
CREATE TABLE IF NOT EXISTS dayoff_jobs(id INTEGER PRIMARY KEY AUTOINCREMENT, dayoff INTEGER, title TEXT, taker INTEGER);
"""

ASKS = {"outing", "money", "reward"}
SIZES = ("top", "bottom", "shoes", "note")


class Parents:
    # ---------- طلبات الأولاد: خروج، فلوس، مكافأة ----------
    def ask(self, d, status):
        a = self.q("SELECT * FROM asks WHERE id=?", integer(d, "id"))
        if not a:
            raise ApiError("الطلب ده اتلغى", 404)
        if a[0]["status"] != status:
            raise ApiError("الطلب ده اترد عليه خلاص" if a[0]["status"] in ("yes", "no") else "الطلب ده خلص")
        return a[0]

    def do_ask_add(self, u, d, lv, members):
        self.need_kid(u, members)
        kind = choice(d, "ask", ASKS)
        if self.q("SELECT COUNT(*) n FROM asks WHERE user=? AND status='open'", u["id"])[0]["n"] >= 10:
            raise ApiError("فيه طلبات كتير مستنية رد")
        title, who, until, amount = "", "", None, 0
        if kind == "outing":
            title, who, until = text(d, "title", 60), text(d, "who", 60, False), integer(d, "until")
            if not ts() < until <= ts() + 3 * DAY:
                raise ApiError("اختار هترجع إمتى")
            line = f"{title}{'، مع ' + who if who else ''}، لحد {clock(until)}"
            head = say(u, "عايز يخرج", "عايزة تخرج")
        elif kind == "money":
            title, amount = text(d, "title", 80), number(d, "amount")
            line, head = title, f"{say(u, 'محتاج', 'محتاجة')} {amount:g} جنيه"
        else:
            r = self.q("SELECT * FROM rewards WHERE id=?", integer(d, "reward"))
            if not r:
                raise ApiError("المكافأة دي اتشالت", 404)
            title, amount = f"{r[0]['icon']} {r[0]['title']}", r[0]["points"]
            if self.points(u["id"], waiting=True) < amount:
                raise ApiError("نقطك لسه مش كفاية. قربت")
            line, head = title, f"{say(u, 'عايز يبدّل', 'عايزة تبدّل')} {amount:g} نقطة"
        self.x("INSERT INTO asks(user,ask,title,who,until,amount,status,at) VALUES(?,?,?,?,?,?,'open',?)", u["id"], kind, title, who, until, amount, ts())
        self.notify(self.parents(members), u["id"], None, f"{u['name']} {head}", line)

    def do_ask_answer(self, u, d, lv, members):
        self.need_parent(u)
        a, yes, note = self.ask(d, "open"), bool(d.get("yes")), text(d, "note", 200, False)
        kid = self.kid(members, a["user"])
        if yes and a["ask"] == "outing" and a["until"] <= ts():
            raise ApiError("ميعاد الخروجة دي عدّى")
        if yes and a["ask"] == "reward" and self.points(kid["id"]) < a["amount"]:
            raise ApiError("النقط مابقتش كفاية")
        self.x("UPDATE asks SET status=?, by=?, answer=?, closed=? WHERE id=?", "yes" if yes else "no", u["id"], note, ts(), a["id"])
        if yes and a["ask"] == "money":
            self.x("INSERT INTO purse(user,amount,note,by,at) VALUES(?,?,?,?,?)", kid["id"], a["amount"], a["title"], u["id"], ts())
        what = f"{a['title']}، {a['amount']:g} جنيه" if a["ask"] == "money" else a["title"]
        did = say(u, "وافق", "وافقت") if yes else say(u, "رد: مش المرة دي", "ردت: مش المرة دي")
        self.notify(members, u["id"], kid["id"], f"{u['name']} {did}", what + (f". {note}" if note else ""))
        # التاني يعرف، عشان اللي اترفض عند ماما مايتطلبش من بابا
        self.notify([m for m in self.parents(members) if m["id"] != u["id"]], u["id"], None, f"{kid['name']}: {u['name']} {did}", what)

    def do_ask_cancel(self, u, d, lv, members):
        a = self.ask(d, "open")
        if a["user"] != u["id"]:
            raise ApiError("الطلب ده مش بتاعك", 403)
        self.x("DELETE FROM asks WHERE id=?", a["id"])

    def do_ask_back(self, u, d, lv, members):
        """رجع من الخروجة: بيقولها هو، أو حد من أهله"""
        a = self.ask(d, "yes")
        if a["ask"] != "outing" or (a["user"] != u["id"] and u["relation"] not in PARENTS):
            raise ApiError("الطلب ده مش بتاعك", 403)
        self.x("UPDATE asks SET status='back', closed=? WHERE id=?", ts(), a["id"])
        if a["user"] == u["id"]:
            self.x("INSERT OR REPLACE INTO status VALUES(?,'home','',?)", u["id"], ts())
            self.notify(self.parents(members), u["id"], None, f"{u['name']} {say(u, 'رجع', 'رجعت')} البيت 🏠", a["title"])

    def outing_now(self, uid):
        r = self.q("SELECT * FROM asks WHERE user=? AND ask='outing' AND status='yes' AND until>? ORDER BY until DESC LIMIT 1", uid, ts())
        return r[0] if r else None

    def late_outings(self, members):
        """ميعاد الرجوع جه: مرة واحدة لكل خروجة"""
        rows = self.q("SELECT * FROM asks WHERE ask='outing' AND status='yes' AND late=0 AND until<=?", ts())
        if not rows:
            return
        with self.db:
            for a in rows:
                self.x("UPDATE asks SET late=1 WHERE id=?", a["id"])
                kid = next((m for m in members if m["id"] == a["user"]), None)
                w = kid and self.where(kid["id"])
                if not kid or a["until"] < ts() - DAY or (w and w["kind"] == "home" and w["at"] >= a["closed"]):
                    continue
                self.notify(members, None, kid["id"], "ميعاد رجوعك جه ⏰", "وصلت؟ دوس «رجعت». هتتأخر؟ كلم أهلك طمنهم")
                self.notify(self.parents(members), kid["id"], None, f"{kid['name']}: ميعاد الرجوع جه", f"{a['title']}، كان لحد {clock(a['until'])}، ولسه مفيش «رجعت»")

    # ---------- المصروف ----------
    def do_allowance_set(self, u, d, lv, members):
        self.need_parent(u)
        kid = self.kid(members, integer(d, "user"))
        amount = number(d, "amount", zero=True)
        if not amount:
            self.x("DELETE FROM allowance WHERE user=?", kid["id"])
            return
        every, due = integer(d, "every_days", 1, 31), date(d.get("due"))
        self.x("INSERT OR REPLACE INTO allowance VALUES(?,?,?,?,?)", kid["id"], amount, every, due, int(due[8:]))

    def do_allowance_give(self, u, d, lv, members):
        self.need_parent(u)
        kid = self.kid(members, integer(d, "user"))
        a = self.q("SELECT * FROM allowance WHERE user=?", kid["id"])
        if not a:
            raise ApiError("حدد المصروف الأول")
        a, due = a[0], dt.date.fromisoformat(a[0]["due"])
        while due <= today():
            due = advance(due, a["every"], a["anchor"])
        if due.isoformat() == a["due"]:  # بدري عن ميعاده: ده بتاع المرة الجاية
            due = advance(due, a["every"], a["anchor"])
        self.x("UPDATE allowance SET due=? WHERE user=?", due.isoformat(), kid["id"])
        self.x("INSERT INTO purse(user,amount,note,by,at) VALUES(?,?,?,?,?)", kid["id"], a["amount"], "المصروف", u["id"], ts())
        self.notify(members, u["id"], kid["id"], "مصروفك وصل 💰", f"{a['amount']:g} جنيه من {u['name']}")

    def do_purse_add(self, u, d, lv, members):
        self.need_parent(u)
        kid, amount, note = self.kid(members, integer(d, "user")), number(d, "amount"), text(d, "note", 80, False)
        self.x("INSERT INTO purse(user,amount,note,by,at) VALUES(?,?,?,?,?)", kid["id"], amount, note, u["id"], ts())
        self.notify(members, u["id"], kid["id"], f"{amount:g} جنيه من {u['name']} 💰", note or "زيادة على المصروف")

    def do_purse_delete(self, u, d, lv, members):
        self.need_parent(u)
        self.x("DELETE FROM purse WHERE id=?", integer(d, "id"))

    def purse_state(self, uid):
        got = self.q("SELECT id,amount,note,by,at FROM purse WHERE user=? ORDER BY id DESC LIMIT 20", uid)
        a = self.q("SELECT amount,every,due FROM allowance WHERE user=?", uid)
        month = midnight(today().replace(day=1))
        total = lambda sql, *p: self.q(sql, *p)[0]["t"]
        return {"allowance": a[0] if a else None, "got": got, "month": total("SELECT COALESCE(SUM(amount),0) t FROM purse WHERE user=? AND at>=?", uid, month)}

    def purse_left(self, uid):
        """معاه كام: اللي خده من يوم ما بدأنا نسجل، ناقص اللي كتبه في مصروفه. بيبان ليه هو بس"""
        r = self.q("SELECT COALESCE(SUM(amount),0) got, MIN(at) since FROM purse WHERE user=?", uid)[0]
        if r["since"] is None:
            return 0
        return r["got"] - self.q("SELECT COALESCE(SUM(amount),0) t FROM expenses WHERE personal=1 AND user=? AND at>=?", uid, r["since"])[0]["t"]

    # ---------- النقط والمكافآت ----------
    def points(self, uid, waiting=False):
        """نقط المهام والهدايا، ناقص اللي اتبدّل. waiting: ناقص كمان اللي مستني رد"""
        one = lambda sql: self.q(sql, uid)[0]["n"]
        spent = one(f"SELECT COALESCE(SUM(amount),0) n FROM asks WHERE user=? AND ask='reward' AND status IN ('yes'{', ' + chr(39) + 'open' + chr(39) if waiting else ''})")
        return int(one("SELECT COALESCE(SUM(points),0) n FROM entry_log WHERE user=?") + one("SELECT COALESCE(SUM(points),0) n FROM bonus WHERE user=?") - spent)

    def keep_points(self, where, arg):
        """مهمة هتتمسح: النقط اللي اتكسبت منها تفضل مع صاحبها"""
        for r in self.q(f"SELECT user, SUM(points) p FROM entry_log WHERE {where}=? AND points>0 GROUP BY user", arg):
            self.x("INSERT INTO bonus(user,points,note,at) VALUES(?,?,'مهام قديمة',?)", r["user"], r["p"], ts())

    def do_reward_save(self, u, d, lv, members):
        self.need_parent(u)
        vals = text(d, "title", 60), text(d, "icon", 8), integer(d, "points", 1, 100_000)
        if d.get("id"):
            self.x("UPDATE rewards SET title=?,icon=?,points=? WHERE id=?", *vals, integer(d, "id"))
        else:
            self.limit_rows("rewards", 50)
            self.x("INSERT INTO rewards(title,icon,points,by) VALUES(?,?,?,?)", *vals, u["id"])

    def do_reward_delete(self, u, d, lv, members):
        self.need_parent(u)
        self.x("DELETE FROM rewards WHERE id=?", integer(d, "id"))

    def do_bonus_add(self, u, d, lv, members):
        self.need_parent(u)
        kid, points, note = self.kid(members, integer(d, "user")), integer(d, "points", 1, 1000), text(d, "note", 100)
        self.x("INSERT INTO bonus(user,points,note,by,at) VALUES(?,?,?,?,?)", kid["id"], points, note, u["id"], ts())
        self.notify(members, u["id"], kid["id"], f"+{points} نقط من {u['name']} ⭐", note)

    # ---------- جدول الأولاد والتوصيل ----------
    def do_routine_save(self, u, d, lv, members):
        who = self.kid(members, integer(d, "user"))
        if u["relation"] not in PARENTS and u["id"] != who["id"]:
            raise ApiError("ده لماما وبابا بس", 403)
        days = d.get("weekdays")
        if not isinstance(days, list) or not days or not all(type(x) is int and 1 <= x <= 7 for x in days):
            raise ApiError("اختار الأيام")
        try:
            at = dt.time.fromisoformat(str(d.get("time"))).strftime("%H:%M")
        except ValueError:
            raise ApiError("اختار الساعة")
        driver = integer(d, "driver") if d.get("driver") else None
        if driver and not any(m["id"] == driver and m["relation"] not in KIDS for m in members):
            raise ApiError("اللي هيوصّل لازم يبقى حد كبير من العيلة")
        vals = who["id"], text(d, "title", 60), text(d, "icon", 8), json.dumps(sorted(set(days))), at, text(d, "place", 60, False), driver
        if d.get("id"):
            r = self.my_routine(u, integer(d, "id"))
            self.x("UPDATE routine SET user=?,title=?,icon=?,days=?,time=?,place=?,driver=? WHERE id=?", *vals, r["id"])
        else:
            self.limit_rows("routine", 100)
            self.x("INSERT INTO routine(user,title,icon,days,time,place,driver,by) VALUES(?,?,?,?,?,?,?,?)", *vals, u["id"])

    def my_routine(self, u, rid):
        r = self.q("SELECT * FROM routine WHERE id=?", rid)
        if not r:
            raise ApiError("الميعاد ده اتشال", 404)
        if u["relation"] not in PARENTS and r[0]["user"] != u["id"]:
            raise ApiError("ده لماما وبابا بس", 403)
        return r[0]

    def do_routine_delete(self, u, d, lv, members):
        r = self.my_routine(u, integer(d, "id"))
        self.x("DELETE FROM routine WHERE id=?", r["id"])
        self.x("DELETE FROM rides WHERE routine=?", r["id"])

    def do_ride_set(self, u, d, lv, members):
        """«هوصّل أنا» ليوم واحد، من غير ما نغيّر اللي بيوصّل كل أسبوع"""
        if u["relation"] in KIDS:
            raise ApiError("التوصيل للكبار", 403)
        day = date(d.get("date"))
        r = self.q("SELECT * FROM routine WHERE id=?", integer(d, "id"))
        if not r:
            raise ApiError("الميعاد ده اتشال", 404)
        if not today().isoformat() <= day <= (today() + dt.timedelta(7)).isoformat():
            raise ApiError("اختار يوم من الأسبوع ده")
        mine = self.q("SELECT 1 FROM rides WHERE routine=? AND day=? AND user=?", r[0]["id"], day, u["id"])
        self.x("DELETE FROM rides WHERE routine=? AND day=?", r[0]["id"], day)
        if mine:
            return
        self.x("INSERT INTO rides VALUES(?,?,?)", r[0]["id"], day, u["id"])
        kid = next((m["name"] for m in members if m["id"] == r[0]["user"]), "")
        when = "النهاردة" if day == today().isoformat() else "بكرة" if day == (today() + dt.timedelta(1)).isoformat() else f"يوم {day[8:]}/{day[5:7]}"
        tell = [m for m in members if m["relation"] in PARENTS or m["id"] == r[0]["user"]]
        self.notify(tell, u["id"], None, f"التوصيل {when}: {u['name']} 🚗", f"{kid}، {r[0]['title']}")

    def routine_state(self):
        out, d0 = self.q("SELECT * FROM routine ORDER BY time, id"), today().isoformat()
        for r in out:
            r["days"] = json.loads(r["days"])
            r["rides"] = {x["day"]: x["user"] for x in self.q("SELECT day,user FROM rides WHERE routine=? AND day>=?", r["id"], d0)}
        return out

    # ---------- منيو الأسبوع ----------
    def do_menu_set(self, u, d, lv, members):
        day = date(d.get("date"))
        if not week_start(today()).isoformat() <= day <= (today() + dt.timedelta(21)).isoformat():
            raise ApiError("اختار يوم قريب")
        r = self.q("SELECT id,name FROM recipes WHERE id=?", integer(d, "recipe")) if d.get("recipe") else []
        body = r[0]["name"] if r else text(d, "text", 80, False)
        if not body:
            self.x("DELETE FROM menu WHERE day=?", day)
            return
        self.x("INSERT OR REPLACE INTO menu VALUES(?,?,?,?)", day, body, r[0]["id"] if r else None, u["id"])

    def do_menu_shop(self, u, d, lv, members):
        """مكونات منيو الأسبوع اللي مش عندنا، على قايمة الطلبات"""
        if not lv.get("meals"):
            raise ApiError("الأكل مش مفتوح ليك", 403)
        d0, d1 = today().isoformat(), (today() + dt.timedelta(7)).isoformat()
        planned = {r["recipe"] for r in self.q("SELECT recipe FROM menu WHERE day>=? AND day<? AND recipe IS NOT NULL", d0, d1)}
        need = {}
        for r in self.recipes():
            if r["id"] in planned:
                need.update({key(i): i for i in r["missing"]})
        have = {key(s["name"]) for s in self.q("SELECT name FROM shopping WHERE done=0")}
        new = [name for k, name in need.items() if k not in have]
        for name in new:
            self.x("INSERT INTO shopping(name,user,at) VALUES(?,?,?)", name, u["id"], ts())
        return {"added": len(new)}

    def do_wish_add(self, u, d, lv, members):
        self.limit_rows("wishes", 60)
        body = text(d, "text", 60)
        self.x("INSERT INTO wishes(user,text,at) VALUES(?,?,?)", u["id"], body, ts())
        cooks = [m for m in members if self.levels(m["id"]).get("meals") == EDIT and m["relation"] not in KIDS]
        self.notify(cooks, u["id"], None, f"طلب أكلة من {u['name']} 😋", body)

    def do_wish_delete(self, u, d, lv, members):
        w = self.q("SELECT user FROM wishes WHERE id=?", integer(d, "id"))
        if w and w[0]["user"] != u["id"] and lv.get("meals", 0) < EDIT:
            raise ApiError("ده طلب حد تاني", 403)
        self.x("DELETE FROM wishes WHERE id=?", integer(d, "id"))

    # ---------- التليفون والمقاسات ----------
    def do_profile_set(self, u, d, lv, members):
        uid = integer(d, "user") if d.get("user") else u["id"]
        m = next((m for m in members if m["id"] == uid), None)
        if not m:
            raise ApiError("العضو ده مش في العيلة", 404)
        if uid != u["id"] and u["relation"] not in PARENTS and u["role"] == "member":
            raise ApiError("كل واحد بيكتب بياناته، أو ماما وبابا", 403)
        old = self.profile(uid)
        phone = "".join(c for c in text(d, "phone", 30, False) if c in "+0123456789") if "phone" in d else old["phone"]
        raw = d.get("sizes") if isinstance(d.get("sizes"), dict) else old["sizes"]
        sizes = {k: v for k in SIZES if (v := text(raw, k, 100 if k == "note" else 20, False))}
        self.x("INSERT OR REPLACE INTO profile VALUES(?,?,?)", uid, phone, json.dumps(sizes, ensure_ascii=False))

    def profile(self, uid):
        r = self.q("SELECT phone,sizes FROM profile WHERE user=?", uid)
        return {"phone": r[0]["phone"], "sizes": json.loads(r[0]["sizes"])} if r else {"phone": "", "sizes": {}}

    # ---------- يوم أجازة ----------
    def do_dayoff_add(self, u, d, lv, members):
        who = next((m for m in members if m["id"] == integer(d, "user") and m["relation"] not in KIDS), None)
        if not who:
            raise ApiError("الأجازة لحد كبير من العيلة", 404)
        day, jobs = date(d.get("date")), d.get("jobs")
        if not today().isoformat() <= day <= (today() + dt.timedelta(30)).isoformat():
            raise ApiError("اختار يوم في الشهر ده")
        jobs = [str(j).strip()[:60] for j in jobs if str(j).strip()][:15] if isinstance(jobs, list) else []
        if not jobs:
            raise ApiError("اكتب الشغل اللي هيتقسم")
        if self.q("SELECT 1 FROM dayoff WHERE user=? AND day=?", who["id"], day):
            raise ApiError("اليوم ده أجازة فعلًا")
        oid = self.x("INSERT INTO dayoff(user,day,by) VALUES(?,?,?)", who["id"], day, u["id"]).lastrowid
        for j in jobs:
            self.x("INSERT INTO dayoff_jobs(dayoff,title) VALUES(?,?)", oid, j)
        when = "النهاردة" if day == today().isoformat() else "بكرة" if day == (today() + dt.timedelta(1)).isoformat() else f"يوم {day[8:]}/{day[5:7]}"
        self.notify(members, u["id"], None, f"{when} أجازة {self.called(who)} 💐", f"{len(jobs)} حاجات محتاجة حد ياخدها. هتاخد إيه؟")

    def called(self, m):
        return f"{RELATIONS[m['relation']]} {m['name']}" if m["relation"] in ("mom", "dad", "grandpa", "grandma") else m["name"]

    def do_dayoff_take(self, u, d, lv, members):
        j = self.q("SELECT j.*, o.user, o.day FROM dayoff_jobs j JOIN dayoff o ON o.id=j.dayoff WHERE j.id=? AND o.day>=?", integer(d, "id"), today().isoformat())
        if not j:
            raise ApiError("اليوم ده عدّى", 404)
        j = j[0]
        if j["user"] == u["id"]:
            raise ApiError("ده يوم أجازتك! سيبهالهم")
        if j["taker"] not in (None, u["id"]):
            raise ApiError("حد تاني خدها")
        self.x("UPDATE dayoff_jobs SET taker=? WHERE id=?", None if j["taker"] else u["id"], j["id"])
        if not j["taker"] and not self.q("SELECT 1 FROM dayoff_jobs WHERE dayoff=? AND taker IS NULL", j["dayoff"]):
            who = next(m for m in members if m["id"] == j["user"])
            self.notify(members, u["id"], who["id"], "العيلة قسمت الشغل كله 💐", say(who, "ارتاح النهاردة", "ارتاحي النهاردة", "النهاردة راحة"))

    def do_dayoff_delete(self, u, d, lv, members):
        o = self.q("SELECT * FROM dayoff WHERE id=?", integer(d, "id"))
        if not o:
            raise ApiError("اتمسحت قبل كده", 404)
        if u["id"] not in (o[0]["user"], o[0]["by"]):
            self.need_author(u, o[0]["by"])
        self.x("DELETE FROM dayoff WHERE id=?", o[0]["id"])
        self.x("DELETE FROM dayoff_jobs WHERE dayoff=?", o[0]["id"])

    # ---------- اللي بيتبعت للتطبيق ----------
    def parents_state(self, me, members, lv):
        uid, parent, t = me["id"], me["relation"] in PARENTS, today()
        kids = [m["id"] for m in members if m["relation"] in KIDS and (parent or m["id"] == uid)]
        asks = []
        for k in kids:
            asks += self.q("SELECT * FROM asks WHERE user=? AND (status='open' OR (status='yes' AND ask='outing' AND until>?) OR closed>?) ORDER BY id DESC LIMIT 30",
                           k, ts() - DAY, ts() - 7 * DAY)
        off = self.q("SELECT * FROM dayoff WHERE day>=? ORDER BY day", t.isoformat())
        for o in off:
            o["jobs"] = self.q("SELECT id,title,taker FROM dayoff_jobs WHERE dayoff=? ORDER BY id", o["id"])
        days = self.q("SELECT * FROM menu WHERE day>=? ORDER BY day", week_start(t).isoformat())
        return {
            "asks": sorted(asks, key=lambda a: -a["id"]),
            "purses": {str(k): self.purse_state(k) for k in kids},
            "points": {str(k): self.points(k) for k in kids},
            "my_left": self.purse_left(uid) if uid in kids else None,
            "rewards": self.q("SELECT id,title,icon,points FROM rewards ORDER BY points, id"),
            "routine": self.routine_state(),
            "menu": {m["day"]: {"text": m["text"], "recipe": m["recipe"]} for m in days if lv["meals"] or m["day"] == t.isoformat()},
            "wishes": self.q("SELECT * FROM wishes ORDER BY id DESC") if lv["meals"] else self.q("SELECT * FROM wishes WHERE user=? ORDER BY id DESC", uid),
            "profiles": {str(m["id"]): self.profile(m["id"]) for m in members},
            "dayoff": off,
        }

    def parent_notices(self, members):
        d0 = today().isoformat()
        for a in self.q("SELECT * FROM allowance WHERE due=?", d0):
            kid = next((m for m in members if m["id"] == a["user"]), None)
            if kid:
                self.notify(self.parents(members), None, None, f"مصروف {kid['name']} النهاردة 💰", f"{a['amount']:g} جنيه")
        for o in self.q("SELECT * FROM dayoff WHERE day=?", d0):
            who = next((m for m in members if m["id"] == o["user"]), None)
            left = self.q("SELECT COUNT(*) n FROM dayoff_jobs WHERE dayoff=? AND taker IS NULL", o["id"])[0]["n"]
            if who:
                self.notify(members, who["id"], None, f"النهاردة أجازة {self.called(who)} 💐", f"لسه {left} من غير صاحب" if left else "والشغل كله متقسم")
        self.x("DELETE FROM rides WHERE day<?", d0)
        # المكافآت بتفضل عشان حساب النقط، والباقي مالوش لازمة بعد شهرين
        self.x("DELETE FROM asks WHERE (ask<>'reward' AND closed<?) OR (ask='outing' AND status='open' AND until<?)", ts() - 60 * DAY, ts() - DAY)
        self.x("DELETE FROM menu WHERE day<?", (today() - dt.timedelta(60)).isoformat())

    def forget_parents(self, uid):
        for t in ("asks", "allowance", "purse", "bonus", "wishes", "profile"):
            self.x(f"DELETE FROM {t} WHERE user=?", uid)
        self.x("DELETE FROM rides WHERE user=? OR routine IN (SELECT id FROM routine WHERE user=?)", uid, uid)
        self.x("DELETE FROM routine WHERE user=?", uid)
        self.x("UPDATE routine SET driver=NULL WHERE driver=?", uid)
        self.x("UPDATE dayoff_jobs SET taker=NULL WHERE taker=?", uid)
        self.x("DELETE FROM dayoff_jobs WHERE dayoff IN (SELECT id FROM dayoff WHERE user=?)", uid)
        self.x("DELETE FROM dayoff WHERE user=?", uid)
