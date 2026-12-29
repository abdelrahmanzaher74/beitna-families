"""بيانات عيلة واحدة، في ملف لوحدها. الكود هنا عمره ما بيشوف ملف عيلة تانية."""
import datetime as dt
import json
import sqlite3
import time

from common import ApiError, date, integer, number, text
from groceries import key, parse, place_for

DAY = 86400
PLACES = ("fridge", "freezer", "pantry")
NONE, VIEW, EDIT = 0, 1, 2

SECTIONS = {"money": "فلوس البيت", "fridge": "التلاجة", "shopping": "الطلبات", "meals": "الأكل", "lessons": "الحصص"}
# الفلوس والحصص مقفولين على العضو الجديد لحد ما حد يفتحهم له
DEFAULTS = {
    "owner": dict.fromkeys(SECTIONS, EDIT),
    "admin": {"money": EDIT, "fridge": EDIT, "shopping": EDIT, "meals": EDIT, "lessons": NONE},
    "member": {"money": NONE, "fridge": EDIT, "shopping": EDIT, "meals": VIEW, "lessons": NONE},
}

# كل فعل ومحتاج صلاحية إيه. فعل مش مكتوب هنا مش بيتنفذ.
ACTIONS = {
    "cash_take": ("money", EDIT), "cash_undo": ("money", EDIT), "cycle_set": ("money", EDIT),
    "expense_add": ("money", EDIT), "expense_delete": ("money", EDIT),
    "my_expense_add": None, "my_expense_delete": None,
    "parse": ("fridge", EDIT), "items_add": ("fridge", EDIT), "item_set": ("fridge", EDIT),
    "shop_add": ("shopping", EDIT), "shop_toggle": ("shopping", EDIT), "shop_clear": ("shopping", EDIT),
    "recipe_save": ("meals", EDIT), "recipe_delete": ("meals", EDIT),
    "student_save": ("lessons", EDIT), "student_delete": ("lessons", EDIT),
    "student_pay": ("lessons", EDIT), "student_unpay": ("lessons", EDIT),
    "post": None, "reply": None, "request_done": None, "post_delete": None,
}

SCHEMA = """
CREATE TABLE IF NOT EXISTS settings(k TEXT PRIMARY KEY, v TEXT);
CREATE TABLE IF NOT EXISTS perms(user INTEGER, section TEXT, level INTEGER, PRIMARY KEY(user, section));
CREATE TABLE IF NOT EXISTS cash(id INTEGER PRIMARY KEY, user INTEGER, amount REAL, at INTEGER);
CREATE TABLE IF NOT EXISTS expenses(id INTEGER PRIMARY KEY, user INTEGER, personal INTEGER, amount REAL, category TEXT, note TEXT, at INTEGER);
CREATE TABLE IF NOT EXISTS items(id INTEGER PRIMARY KEY, name TEXT, k TEXT, qty REAL, unit TEXT, place TEXT, at INTEGER);
CREATE TABLE IF NOT EXISTS recipes(id INTEGER PRIMARY KEY, name TEXT, ingredients TEXT);
CREATE TABLE IF NOT EXISTS students(id INTEGER PRIMARY KEY, name TEXT, slots TEXT, fee REAL, every_days INTEGER, due TEXT, notes TEXT);
CREATE TABLE IF NOT EXISTS payments(id INTEGER PRIMARY KEY, student INTEGER, amount REAL, at INTEGER, prev_due TEXT);
CREATE TABLE IF NOT EXISTS posts(id INTEGER PRIMARY KEY, sender INTEGER, target INTEGER, kind TEXT, text TEXT, done_by INTEGER, at INTEGER);
CREATE TABLE IF NOT EXISTS replies(post INTEGER, user INTEGER, answer TEXT, PRIMARY KEY(post, user));
CREATE TABLE IF NOT EXISTS shopping(id INTEGER PRIMARY KEY, name TEXT, user INTEGER, done INTEGER DEFAULT 0, at INTEGER);
CREATE TABLE IF NOT EXISTS notifications(id INTEGER PRIMARY KEY AUTOINCREMENT, user INTEGER, title TEXT, body TEXT, at INTEGER);
"""


class FamilyData:
    def __init__(self, path):
        self.db = sqlite3.connect(path, check_same_thread=False, timeout=15)
        self.db.row_factory = sqlite3.Row
        with self.db:
            self.db.executescript(SCHEMA)

    def close(self):
        self.db.close()

    def q(self, sql, *a):
        return [dict(r) for r in self.db.execute(sql, a)]

    def x(self, sql, *a):
        return self.db.execute(sql, a)

    # ---------- الصلاحيات ----------
    def levels(self, uid):
        have = {r["section"]: r["level"] for r in self.q("SELECT * FROM perms WHERE user=?", uid)}
        return {s: have.get(s, NONE) for s in SECTIONS}

    def set_levels(self, uid, levels):
        for s, lv in levels.items():
            self.x("INSERT OR REPLACE INTO perms VALUES(?,?,?)", uid, s, lv)

    def forget(self, uid):
        """عضو خرج: بياناته الشخصية تتمسح، والمشترك بين العيلة يفضل"""
        self.x("DELETE FROM perms WHERE user=?", uid)
        self.x("DELETE FROM expenses WHERE user=? AND personal=1", uid)
        self.x("DELETE FROM notifications WHERE user=?", uid)
        self.x("DELETE FROM replies WHERE user=?", uid)
        self.x("DELETE FROM posts WHERE target=? AND target IS NOT NULL", uid)

    # ---------- اللي كل واحد يشوفه ----------
    def state(self, uid):
        lv = self.levels(uid)
        now = int(time.time())
        month = int(dt.datetime.now().replace(day=1, hour=0, minute=0, second=0, microsecond=0).timestamp())
        posts = self.q("SELECT * FROM posts WHERE target IS NULL OR target=? OR sender=? ORDER BY id DESC LIMIT 60", uid, uid)
        for p in posts:
            p["replies"] = {str(r["user"]): r["answer"] for r in self.q("SELECT * FROM replies WHERE post=?", p["id"])}

        def by_category(where, *a):
            return self.q(f"SELECT category, SUM(amount) total FROM expenses WHERE {where} AND at>=? GROUP BY category ORDER BY total DESC", *a, month)

        s = {"now": now, "posts": posts,
             "sections": [{"kind": k, "title": t, "level": lv[k]} for k, t in SECTIONS.items()],
             "my_expenses": self.q("SELECT * FROM expenses WHERE personal=1 AND user=? ORDER BY at DESC, id DESC LIMIT 200", uid),
             "my_month": by_category("personal=1 AND user=?", uid)}
        if lv["money"]:
            days = self.cycle_days()
            last = self.q("SELECT * FROM cash ORDER BY at DESC, id DESC LIMIT 1")
            total = lambda sql, *a: self.q(sql, *a)[0]["t"]
            s["expenses"] = self.q("SELECT * FROM expenses WHERE personal=0 ORDER BY at DESC, id DESC LIMIT 200")
            s["month"] = by_category("personal=0")
            s["cash"] = {
                "last": last[0] if last else None, "cycle_days": days,
                "next_due": last[0]["at"] + days * DAY if last and days else None,
                "balance": total("SELECT COALESCE(SUM(amount),0) t FROM cash") - total("SELECT COALESCE(SUM(amount),0) t FROM expenses WHERE personal=0"),
                "cycle_spent": total("SELECT COALESCE(SUM(amount),0) t FROM expenses WHERE personal=0 AND at>=?", last[0]["at"]) if last else 0}
        if lv["fridge"]:
            s["items"] = self.q("SELECT id,name,qty,unit,place,at FROM items ORDER BY name")
        if lv["shopping"]:
            s["shopping"] = self.q("SELECT * FROM shopping ORDER BY done, id DESC LIMIT 80")
        if lv["meals"]:
            s["recipes"] = self.recipes()
        if lv["lessons"]:
            s["students"] = self.q("SELECT * FROM students ORDER BY name")
            for st in s["students"]:
                st["slots"] = json.loads(st["slots"])
                st["payments"] = self.q("SELECT id,amount,at FROM payments WHERE student=? ORDER BY id DESC LIMIT 12", st["id"])
        return s

    def cycle_days(self):
        r = self.q("SELECT v FROM settings WHERE k='cycle_days'")
        return int(r[0]["v"]) if r else 30

    def recipes(self):
        stock = [set(key(r["name"]).split()) for r in self.q("SELECT name FROM items WHERE qty>0")]
        out = []
        for r in self.q("SELECT * FROM recipes"):
            r["ingredients"] = json.loads(r["ingredients"])
            r["missing"] = [i for i in r["ingredients"] if not any(set(key(i).split()) <= s for s in stock)]
            out.append(r)
        return sorted(out, key=lambda r: (len(r["missing"]) / max(1, len(r["ingredients"])), r["name"]))

    def notify(self, members, sender, target, title, body):
        for m in members:
            if m["id"] != sender and target in (None, m["id"]):
                self.x("INSERT INTO notifications(user,title,body,at) VALUES(?,?,?,?)", m["id"], title, body, int(time.time()))

    def notifications(self, uid, after):
        return {"items": self.q("SELECT id,title,body FROM notifications WHERE user=? AND id>? ORDER BY id LIMIT 30", uid, after)}

    # ---------- الأفعال ----------
    def act(self, me, members, name, d):
        if name not in ACTIONS:
            raise ApiError("طلب مش معروف", 404)
        need = ACTIONS[name]
        lv = self.levels(me["id"])
        if need and lv[need[0]] < need[1]:
            raise ApiError("مالكش صلاحية تعدّل هنا. كلم مسؤول العيلة", 403)
        with self.db:
            return getattr(self, "do_" + name)(me, d, lv, members) or {}

    def do_cash_take(self, u, d, lv, members):
        self.x("INSERT INTO cash(user,amount,at) VALUES(?,?,?)", u["id"], number(d, "amount"), int(time.time()))

    def do_cash_undo(self, u, d, lv, members):
        self.x("DELETE FROM cash WHERE id=(SELECT id FROM cash ORDER BY at DESC, id DESC LIMIT 1)")

    def do_cycle_set(self, u, d, lv, members):
        days = integer(d, "days")
        if not 0 <= days <= 366:
            raise ApiError("عدد الأيام من 0 لـ 366")
        self.x("INSERT OR REPLACE INTO settings VALUES('cycle_days',?)", str(days))

    def add_expense(self, uid, personal, amount, category, note):
        self.x("INSERT INTO expenses(user,personal,amount,category,note,at) VALUES(?,?,?,?,?,?)",
               uid, int(personal), amount, category, note, int(time.time()))

    def do_expense_add(self, u, d, lv, members):
        self.add_expense(u["id"], False, number(d, "amount"), text(d, "category", 40), text(d, "note", required=False))

    def do_expense_delete(self, u, d, lv, members):
        self.x("DELETE FROM expenses WHERE id=? AND personal=0", integer(d, "id"))

    def do_my_expense_add(self, u, d, lv, members):
        self.add_expense(u["id"], True, number(d, "amount"), text(d, "category", 40), text(d, "note", required=False))

    def do_my_expense_delete(self, u, d, lv, members):
        self.x("DELETE FROM expenses WHERE id=? AND personal=1 AND user=?", integer(d, "id"), u["id"])

    def do_parse(self, u, d, lv, members):
        return {"parsed": parse(text(d, "text", 2000))}

    def do_items_add(self, u, d, lv, members):
        rows = d.get("items")
        if not isinstance(rows, list) or not 0 < len(rows) <= 60 or not all(isinstance(r, dict) for r in rows):
            raise ApiError("مفيش حاجات تتضاف")
        total, names, now = 0, [], int(time.time())
        for r in rows:
            name, unit, qty = text(r, "name", 60), text(r, "unit", 20), number(r, "qty")
            place = r.get("place") if r.get("place") in PLACES else place_for(name)
            total += number(r, "price", zero=True) if r.get("price") else 0
            names.append(name)
            old = self.q("SELECT id FROM items WHERE k=? AND unit=? AND place=?", key(name), unit, place)
            if old:
                self.x("UPDATE items SET qty=qty+?, at=? WHERE id=?", qty, now, old[0]["id"])
            else:
                self.x("INSERT INTO items(name,k,qty,unit,place,at) VALUES(?,?,?,?,?,?)", name, key(name), qty, unit, place, now)
            for s in self.q("SELECT id,name FROM shopping WHERE done=0"):
                if key(s["name"]) == key(name):
                    self.x("UPDATE shopping SET done=1 WHERE id=?", s["id"])
        if total:
            # من فلوس البيت لو مسموح له، وإلا من مصروفه هو
            self.add_expense(u["id"], lv["money"] < EDIT, total, "أكل وطلبات", "، ".join(names)[:300])

    def do_item_set(self, u, d, lv, members):
        qty, iid = number(d, "qty", zero=True), integer(d, "id")
        row = self.q("SELECT * FROM items WHERE id=?", iid)
        if not row:
            raise ApiError("الصنف مش موجود", 404)
        if qty:
            self.x("UPDATE items SET qty=? WHERE id=?", qty, iid)
            return
        self.x("DELETE FROM items WHERE id=?", iid)
        if d.get("to_shopping") and lv["shopping"] >= EDIT:
            self.do_shop_add(u, {"name": row[0]["name"]}, lv, members)

    def do_recipe_save(self, u, d, lv, members):
        raw = d.get("ingredients")
        ing = [str(i).strip()[:60] for i in raw if str(i).strip()][:40] if isinstance(raw, list) else []
        if not ing:
            raise ApiError("اكتب مكونات الأكلة")
        name, js = text(d, "name", 80), json.dumps(ing, ensure_ascii=False)
        if d.get("id"):
            self.x("UPDATE recipes SET name=?, ingredients=? WHERE id=?", name, js, integer(d, "id"))
        else:
            self.x("INSERT INTO recipes(name,ingredients) VALUES(?,?)", name, js)

    def do_recipe_delete(self, u, d, lv, members):
        self.x("DELETE FROM recipes WHERE id=?", integer(d, "id"))

    def do_student_save(self, u, d, lv, members):
        slots = []
        raw = d.get("slots") or []
        if not isinstance(raw, list) or len(raw) > 14:
            raise ApiError("ميعاد الحصة مش صحيح")
        for s in raw:
            try:
                day, t = int(s["day"]), dt.time.fromisoformat(s["time"]).strftime("%H:%M")
            except (KeyError, TypeError, ValueError):
                raise ApiError("ميعاد الحصة مش صحيح")
            if not 1 <= day <= 7:
                raise ApiError("ميعاد الحصة مش صحيح")
            slots.append({"day": day, "time": t})
        vals = (text(d, "name", 80), json.dumps(slots), number(d, "fee", zero=True), max(1, int(number(d, "every_days"))),
                date(d.get("due")), text(d, "notes", 1000, required=False))
        if d.get("id"):
            self.x("UPDATE students SET name=?,slots=?,fee=?,every_days=?,due=?,notes=? WHERE id=?", *vals, integer(d, "id"))
        else:
            self.x("INSERT INTO students(name,slots,fee,every_days,due,notes) VALUES(?,?,?,?,?,?)", *vals)

    def do_student_delete(self, u, d, lv, members):
        self.x("DELETE FROM payments WHERE student=?", integer(d, "id"))
        self.x("DELETE FROM students WHERE id=?", integer(d, "id"))

    def do_student_pay(self, u, d, lv, members):
        st = self.q("SELECT * FROM students WHERE id=?", integer(d, "id"))
        if not st:
            raise ApiError("الاسم ده مش موجود", 404)
        st, due = st[0], dt.date.fromisoformat(st[0]["due"])
        if st["every_days"] == 30:  # شهري: نفس اليوم من الشهر اللي بعده
            y, m = due.year + due.month // 12, due.month % 12 + 1
            last = (dt.date(y + m // 12, m % 12 + 1, 1) - dt.timedelta(1)).day
            new = dt.date(y, m, min(due.day, last))
        else:
            new = due + dt.timedelta(st["every_days"])
        self.x("INSERT INTO payments(student,amount,at,prev_due) VALUES(?,?,?,?)", st["id"], st["fee"], int(time.time()), st["due"])
        self.x("UPDATE students SET due=? WHERE id=?", new.isoformat(), st["id"])

    def do_student_unpay(self, u, d, lv, members):
        sid = integer(d, "id")
        p = self.q("SELECT * FROM payments WHERE student=? ORDER BY id DESC LIMIT 1", sid)
        if p:
            self.x("DELETE FROM payments WHERE id=?", p[0]["id"])
            self.x("UPDATE students SET due=? WHERE id=?", p[0]["prev_due"], sid)

    def do_post(self, u, d, lv, members):
        kind = str(d.get("kind"))
        titles = {"lunch": "الغدا النهاردة 🍲", "request": f"{u['name']}: طلب منك", "message": u["name"], "out": f"{u['name']}: نازل 🛍️"}
        if kind not in titles:
            raise ApiError("نوع الرسالة مش معروف")
        if kind == "lunch" and lv["meals"] < EDIT:
            raise ApiError("الغدا بيحدده المسؤول عن الأكل", 403)
        target = integer(d, "target") if d.get("target") and kind in ("request", "message") else None
        if target and target not in [m["id"] for m in members]:
            raise ApiError("العضو ده مش في العيلة", 404)
        body = text(d, "text", 500)
        self.x("INSERT INTO posts(sender,target,kind,text,at) VALUES(?,?,?,?,?)", u["id"], target, kind, body, int(time.time()))
        self.notify(members, u["id"], target, titles[kind], body)

    def visible_post(self, u, pid):
        p = self.q("SELECT * FROM posts WHERE id=? AND (target IS NULL OR target=? OR sender=?)", pid, u["id"], u["id"])
        if not p:
            raise ApiError("الرسالة مش موجودة", 404)
        return p[0]

    def do_reply(self, u, d, lv, members):
        p, ans = self.visible_post(u, integer(d, "id")), text(d, "answer", 100)
        self.x("INSERT OR REPLACE INTO replies VALUES(?,?,?)", p["id"], u["id"], ans)
        if p["sender"] != u["id"]:
            self.notify(members, u["id"], p["sender"], f"رد من {u['name']}", f"{ans} - {p['text']}")

    def do_request_done(self, u, d, lv, members):
        p = self.visible_post(u, integer(d, "id"))
        if p["kind"] != "request" or p["done_by"]:
            return
        self.x("UPDATE posts SET done_by=? WHERE id=?", u["id"], p["id"])
        if p["sender"] != u["id"]:
            self.notify(members, u["id"], p["sender"], f"{u['name']}: الطلب خلص ✅", p["text"])

    def do_post_delete(self, u, d, lv, members):
        pid = integer(d, "id")
        if self.x("DELETE FROM posts WHERE id=? AND sender=?", pid, u["id"]).rowcount:
            self.x("DELETE FROM replies WHERE post=?", pid)

    def do_shop_add(self, u, d, lv, members):
        name = text(d, "name", 80)
        if not any(key(s["name"]) == key(name) for s in self.q("SELECT name FROM shopping WHERE done=0")):
            self.x("INSERT INTO shopping(name,user,at) VALUES(?,?,?)", name, u["id"], int(time.time()))

    def do_shop_toggle(self, u, d, lv, members):
        self.x("UPDATE shopping SET done=1-done WHERE id=?", integer(d, "id"))

    def do_shop_clear(self, u, d, lv, members):
        self.x("DELETE FROM shopping WHERE done=1")
