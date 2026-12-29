"""السيكشنز: الجاهزة (تتقفل وتتسمى) واللي كل عيلة بتعملها بنفسها من قالب.

كل القوالب بتخزن في جدول واحد، والقالب بيحدد الخانات المسموحة ومعنى «خلص».
"""
import datetime as dt

from common import ApiError, advance, choice, date, days, integer, midnight, number, text, today, ts, week_start

NONE, VIEW, EDIT = 0, 1, 2

# id: (الاسم، الأيقونة، صلاحية العضو العادي، صلاحية المسؤول)
# الفلوس والحصص مقفولين على العضو الجديد لحد ما حد يفتحهم له
BUILTIN = {
    "money": ("فلوس البيت", "💵", NONE, EDIT),
    "fridge": ("التلاجة", "❄️", EDIT, EDIT),
    "shopping": ("الطلبات", "🛒", EDIT, EDIT),
    "meals": ("الأكل", "🍲", VIEW, EDIT),
    "lessons": ("الحصص", "📖", NONE, NONE),
}

# القالب: الخانات اللي بيستخدمها
TEMPLATES = {
    "list": {"person"},
    "dates": {"due", "every_days", "person"},
    "payments": {"amount", "due", "every_days", "person"},
    "stock": {"qty", "unit", "min_qty", "due"},
    "chores": {"due", "every_days", "person", "points"},
    "notes": set(),
    "khatma": set(),  # مفيهاش حاجات بتتضاف: 30 جزء بيتوزعوا، ولما يخلصوا بتبدأ ختمة جديدة
}
PARTS = 30

SECTION_ACTIONS = dict.fromkeys(("section_add", "section_update", "section_delete", "section_order",
                                 "entry_save", "entry_delete", "entry_done", "entry_undo", "entry_qty", "part_take", "part_done"))

SECTION_SCHEMA = """
CREATE TABLE IF NOT EXISTS sections(id TEXT PRIMARY KEY, template TEXT, title TEXT, icon TEXT, enabled INTEGER, position INTEGER, member_level INTEGER, by INTEGER);
CREATE TABLE IF NOT EXISTS perms(user INTEGER, section TEXT, level INTEGER, PRIMARY KEY(user, section));
CREATE TABLE IF NOT EXISTS entries(id INTEGER PRIMARY KEY AUTOINCREMENT, section TEXT, title TEXT, note TEXT, amount REAL, qty REAL, unit TEXT, min_qty REAL,
    due TEXT, anchor INTEGER, every_days INTEGER, person INTEGER, points INTEGER, done INTEGER DEFAULT 0, by INTEGER, at INTEGER);
CREATE TABLE IF NOT EXISTS entry_log(id INTEGER PRIMARY KEY AUTOINCREMENT, entry INTEGER, section TEXT, user INTEGER, amount REAL, points INTEGER, prev_due TEXT, at INTEGER);
CREATE TABLE IF NOT EXISTS parts(section TEXT, round INTEGER, part INTEGER, user INTEGER, done INTEGER, at INTEGER, PRIMARY KEY(section, round, part));
CREATE INDEX IF NOT EXISTS entries_section ON entries(section);
CREATE INDEX IF NOT EXISTS log_entry ON entry_log(entry);
"""

MAX_SECTIONS = 20
MAX_ENTRIES = 300


class Custom:
    def seed_sections(self):
        for i, (sid, (title, icon, member, _)) in enumerate(BUILTIN.items()):
            self.x("INSERT OR IGNORE INTO sections VALUES(?,?,?,?,1,?,?,NULL)", sid, sid, title, icon, i, member)

    def sections(self):
        return self.q("SELECT * FROM sections ORDER BY position, rowid")

    def choose_sections(self, wanted):
        """اختيارات أول مرة: اللي العيلة ماخترتوش يتقفل، ويتفتح بعدين من الإعدادات"""
        for sid in BUILTIN:
            self.x("UPDATE sections SET enabled=? WHERE id=?", int(sid in wanted), sid)

    # ---------- الصلاحيات ----------
    def levels(self, uid):
        have = {r["section"]: r["level"] for r in self.q("SELECT * FROM perms WHERE user=?", uid)}
        return {s["id"]: have.get(s["id"], NONE) if s["enabled"] else NONE for s in self.sections()}

    def set_levels(self, uid, levels):
        for s, lv in levels.items():
            self.x("INSERT OR REPLACE INTO perms VALUES(?,?,?)", uid, s, lv)

    def default_levels(self, role):
        if role == "owner":
            return {s["id"]: EDIT for s in self.sections()}
        return {s["id"]: BUILTIN[s["id"]][3] if role == "admin" and s["id"] in BUILTIN else s["member_level"] for s in self.sections()}

    # ---------- إدارة السيكشنز ----------
    def managed(self, u):
        """اللي بيظهر في صفحة الإدارة، حتى المقفول دلوقتي. قسم مخفي عن المسؤول مايظهرش له: اسمه لوحده ممكن يكون مفاجأة"""
        owner = u["role"] == "owner"
        rows = self.q("SELECT s.id, s.template, s.title, s.icon, s.enabled, COALESCE(p.level,0) level FROM sections s"
                      " LEFT JOIN perms p ON p.section=s.id AND p.user=? ORDER BY s.position, s.rowid", u["id"])
        return [{**r, "edit": owner or level == EDIT} for r in rows if (level := r.pop("level")) or owner]

    def section_for(self, u, sid, lv):
        """المسؤول بيدير اللي معاه تعديله بس. صاحب العيلة بيدير الكل."""
        self.need_manager(u)
        s = self.q("SELECT * FROM sections WHERE id=?", str(sid))
        if not s:
            raise ApiError("القسم ده مش موجود", 404)
        have = self.q("SELECT level FROM perms WHERE user=? AND section=?", u["id"], s[0]["id"])
        if u["role"] != "owner" and (not have or have[0]["level"] < EDIT):
            raise ApiError("القسم ده مش معاك تعدّله", 403)
        return s[0]

    def do_section_add(self, u, d, lv, members):
        self.need_manager(u)
        n = self.q("SELECT COUNT(*) n, COALESCE(MAX(position),0) p, COALESCE(MAX(rowid),0) r FROM sections")[0]
        if n["n"] >= MAX_SECTIONS + len(BUILTIN):
            raise ApiError("وصلتوا لأقصى عدد أقسام")
        level, tpl = integer(d, "member_level", 0, 2), choice(d, "template", TEMPLATES)
        # الرقم من عداد لوحده، عشان سيكشن جديد ماياخدش صلاحيات واحد اتمسح
        num = int(self.get("section_counter", 0)) + 1
        self.put("section_counter", num)
        sid = f"c{num}"
        self.x("INSERT INTO sections VALUES(?,?,?,?,1,?,?,?)", sid, tpl, text(d, "title", 30), text(d, "icon", 8), n["p"] + 1, level, u["id"])
        for m in members:
            self.set_levels(m["id"], {sid: EDIT if m["id"] == u["id"] or m["role"] == "owner" else level})
        return {"section": sid}

    def do_section_update(self, u, d, lv, members):
        s = self.section_for(u, d.get("id"), lv)
        title = text(d, "title", 30) if "title" in d else s["title"]
        icon = text(d, "icon", 8) if "icon" in d else s["icon"]
        enabled = int(bool(d["enabled"])) if "enabled" in d else s["enabled"]
        self.x("UPDATE sections SET title=?,icon=?,enabled=? WHERE id=?", title, icon, enabled, s["id"])

    def do_section_order(self, u, d, lv, members):
        self.need_manager(u)
        ids, mine = d.get("ids"), [s["id"] for s in self.managed(u)]
        if not isinstance(ids, list) or sorted(map(str, ids)) != sorted(mine):
            raise ApiError("الترتيب مش كامل")
        order = iter(ids)
        for i, s in enumerate(self.sections()):  # اللي مش ظاهر له بيفضل مكانه
            self.x("UPDATE sections SET position=? WHERE id=?", i, next(order) if s["id"] in mine else s["id"])

    def do_section_delete(self, u, d, lv, members):
        s = self.section_for(u, d.get("id"), lv)
        if s["id"] in BUILTIN:
            raise ApiError("القسم ده بيتقفل بس، مابيتمسحش")
        self.keep_points("section", s["id"])
        for t, k in (("sections", "id"), ("perms", "section"), ("entries", "section"), ("entry_log", "section"), ("parts", "section")):
            self.x(f"DELETE FROM {t} WHERE {k}=?", s["id"])

    # ---------- اللي جوه السيكشن ----------
    def custom(self, sid):
        s = self.q("SELECT * FROM sections WHERE id=?", str(sid))
        if not s or s[0]["id"] in BUILTIN or not s[0]["enabled"]:
            raise ApiError("القسم ده مش موجود", 404)
        return s[0]

    def need_level(self, lv, sid, level):
        if lv.get(sid, NONE) < level:
            raise ApiError("مالكش صلاحية تعدّل هنا. كلم مسؤول العيلة", 403)

    def entry(self, u, d, lv, own=False):
        """own: اللي الحاجة باسمه يقدر يخلصها حتى لو بيشوف السيكشن بس"""
        e = self.q("SELECT * FROM entries WHERE id=?", integer(d, "id"))
        if not e or not lv.get(e[0]["section"]):  # اللي مش شايفه كأنه مش موجود
            raise ApiError("الحاجة دي اتمسحت", 404)
        self.need_level(lv, e[0]["section"], VIEW if own and e[0]["person"] == u["id"] else EDIT)
        return e[0]

    def do_entry_save(self, u, d, lv, members):
        old = self.entry(u, d, lv) if d.get("id") else None
        s = self.custom(old["section"] if old else d.get("section"))
        self.need_level(lv, s["id"], EDIT)
        if s["template"] == "khatma":
            raise ApiError("الختمة بتتقسم أجزاء. اختار جزء")
        use = TEMPLATES[s["template"]]
        due = date(d["due"]) if "due" in use and d.get("due") else None
        every = integer(d, "every_days", 0, 3660) if "every_days" in use and d.get("every_days") else 0
        if every and not due:
            due = today().isoformat()
        person = integer(d, "person") if "person" in use and d.get("person") else None
        if person and person not in [m["id"] for m in members]:
            raise ApiError("العضو ده مش في العيلة", 404)
        vals = {
            "title": text(d, "title", 100), "note": text(d, "note", 1000, False), "due": due, "every_days": every, "person": person,
            "anchor": int(due[8:]) if due else None,
            "amount": number(d, "amount", True) if "amount" in use and d.get("amount") else 0,
            "qty": number(d, "qty", True) if "qty" in use and d.get("qty") not in (None, "") else (1 if "qty" in use else None),
            "unit": text(d, "unit", 20, False) if "unit" in use else "",
            "min_qty": number(d, "min_qty", True) if "min_qty" in use and d.get("min_qty") else 0,
            "points": integer(d, "points", 0, 100) if "points" in use and d.get("points") else 0,
        }
        if old:
            if due == old["due"]:  # 31 يناير بقى 28 فبراير: اليوم الأصلي يفضل 31
                vals["anchor"] = old["anchor"]
            self.x(f"UPDATE entries SET {','.join(k + '=?' for k in vals)} WHERE id=?", *vals.values(), old["id"])
            return
        if self.q("SELECT COUNT(*) n FROM entries WHERE section=?", s["id"])[0]["n"] >= MAX_ENTRIES:
            raise ApiError("القسم ده مليان. امسح حاجة قديمة الأول")
        vals |= {"section": s["id"], "by": u["id"], "at": ts()}
        self.x(f"INSERT INTO entries({','.join(vals)}) VALUES({','.join('?' * len(vals))})", *vals.values())
        if person and person != u["id"]:
            self.notify(members, u["id"], person, f"{s['icon']} {s['title']}: باسمك", vals["title"])

    def do_entry_delete(self, u, d, lv, members):
        e = self.entry(u, d, lv)
        self.keep_points("entry", e["id"])
        self.x("DELETE FROM entries WHERE id=?", e["id"])
        self.x("DELETE FROM entry_log WHERE entry=?", e["id"])

    def do_entry_done(self, u, d, lv, members):
        e = self.entry(u, d, lv, own=True)
        tpl = self.custom(e["section"])["template"]
        if tpl == "list":
            self.x("UPDATE entries SET done=1-done WHERE id=?", e["id"])
            return
        if tpl not in ("dates", "payments", "chores"):
            raise ApiError("القسم ده مفيهوش «خلص»")
        if e["done"]:
            raise ApiError("دي خلصت قبل كده")
        self.x("INSERT INTO entry_log(entry,section,user,amount,points,prev_due,at) VALUES(?,?,?,?,?,?,?)",
               e["id"], e["section"], u["id"], e["amount"], e["points"], e["due"], ts())
        if not e["every_days"]:
            self.x("UPDATE entries SET done=1 WHERE id=?", e["id"])
            return
        new = advance(dt.date.fromisoformat(e["due"]), e["every_days"], e["anchor"])
        # قسط متأخر شهرين لازم يتدفع مرتين. لكن مهمة أو ميعاد فات خلاص نكمل من النهاردة
        while tpl != "payments" and new <= today():
            new = advance(new, e["every_days"], e["anchor"])
        self.x("UPDATE entries SET due=? WHERE id=?", new.isoformat(), e["id"])

    def do_entry_undo(self, u, d, lv, members):
        e = self.entry(u, d, lv, own=True)
        last = self.q("SELECT * FROM entry_log WHERE entry=? ORDER BY id DESC LIMIT 1", e["id"])
        if not last:
            raise ApiError("مفيش حاجة نرجّعها")
        if last[0]["user"] != u["id"]:
            self.need_level(lv, e["section"], EDIT)
        self.x("DELETE FROM entry_log WHERE id=?", last[0]["id"])
        self.x("UPDATE entries SET due=?, done=0 WHERE id=?", last[0]["prev_due"], e["id"])

    def do_entry_qty(self, u, d, lv, members):
        e = self.entry(u, d, lv)
        if self.custom(e["section"])["template"] != "stock":
            raise ApiError("القسم ده مفيهوش كمية")
        qty = number(d, "qty", True)
        self.x("UPDATE entries SET qty=? WHERE id=?", qty, e["id"])
        if qty <= e["min_qty"] < e["qty"]:
            for m in members:
                if self.levels(m["id"]).get(e["section"]):
                    self.notify([m], u["id"], None, f"{e['title']} قرب يخلص", f"الباقي {qty:g} {e['unit']}".strip())

    # ---------- الختمة ----------
    def khatma_round(self, sid):
        return self.q("SELECT COALESCE(MAX(round),1) n FROM parts WHERE section=?", sid)[0]["n"]

    def khatma_part(self, u, d, lv, members, release=False):
        s = self.custom(d.get("section"))
        self.need_level(lv, s["id"], EDIT)
        if s["template"] != "khatma":
            raise ApiError("القسم ده مفيهوش أجزاء")
        n, part = self.khatma_round(s["id"]), integer(d, "part", 1, PARTS)
        r = self.q("SELECT * FROM parts WHERE section=? AND round=? AND part=?", s["id"], n, part)
        # المسؤول يقدر يرجّع جزء حد خده وماقراهوش، عشان الختمة ماتقفش
        if r and r[0]["user"] != u["id"] and not (release and not r[0]["done"] and u["role"] != "member"):
            who = next((m["name"] for m in members if m["id"] == r[0]["user"]), "حد تاني")
            raise ApiError(f"الجزء ده مع {who}")
        return s, n, part, r[0] if r else None

    def do_part_take(self, u, d, lv, members):
        s, n, part, taken = self.khatma_part(u, d, lv, members, release=True)
        if not taken:
            self.x("INSERT INTO parts VALUES(?,?,?,?,0,?)", s["id"], n, part, u["id"], ts())
        elif not taken["done"]:
            self.x("DELETE FROM parts WHERE section=? AND round=? AND part=?", s["id"], n, part)

    def do_part_done(self, u, d, lv, members):
        s, n, part, mine = self.khatma_part(u, d, lv, members)
        self.x("INSERT OR REPLACE INTO parts VALUES(?,?,?,?,?,?)", s["id"], n, part, u["id"], int(not (mine and mine["done"])), ts())
        if self.q("SELECT COALESCE(SUM(done),0) n FROM parts WHERE section=? AND round=?", s["id"], n)[0]["n"] == PARTS:
            # صف فاضي بيفتح الختمة الجديدة
            self.x("INSERT INTO parts VALUES(?,?,0,NULL,0,?)", s["id"], n + 1, ts())
            for m in members:
                if self.levels(m["id"]).get(s["id"]):
                    self.notify([m], None, None, "ختمتوا القرآن سوا 🤲", f"{s['title']}: ختمة رقم {n}، وبدأنا اللي بعدها")

    # ---------- اللي بيتبعت للتطبيق ----------
    def custom_state(self, uid, lv):
        entries, board, khatma, week = {}, {}, {}, midnight(week_start(today()))
        for s in self.sections():
            if s["id"] in BUILTIN or not lv[s["id"]]:
                continue
            if s["template"] == "khatma":
                n = self.khatma_round(s["id"])
                khatma[s["id"]] = {"round": n, "parts": {str(p["part"]): [p["user"], p["done"]] for p in self.q(
                    "SELECT * FROM parts WHERE section=? AND round=? AND part>0 ORDER BY part", s["id"], n)}}
                continue
            rows = self.q("SELECT id,title,note,amount,qty,unit,min_qty,due,every_days,person,points,done,by FROM entries "
                          "WHERE section=? ORDER BY done, due IS NULL, due, id DESC", s["id"])
            log = {}
            for r in self.q("SELECT entry,user,amount,at FROM entry_log WHERE section=? ORDER BY id DESC LIMIT 1000", s["id"]):
                log.setdefault(r.pop("entry"), []).append(r)
            for r in rows:
                r["log"] = log.get(r["id"], [])[:5]
            entries[s["id"]] = rows
            if s["template"] == "chores":
                board[s["id"]] = {str(r["user"]): r["p"] for r in self.q(
                    "SELECT user, SUM(points) p FROM entry_log WHERE section=? AND at>=? GROUP BY user", s["id"], week)}
        return {"entries": entries, "board": board, "khatma": khatma}

    def section_notices(self, members):
        t = today()
        soon = {"payments": 1, "dates": 1, "stock": 3}
        seen = {m["id"]: self.levels(m["id"]) for m in members}
        for e in self.q("SELECT e.*, s.template, s.title section_title, s.icon FROM entries e JOIN sections s ON s.id=e.section "
                        "WHERE s.enabled=1 AND e.done=0 AND e.due IS NOT NULL"):
            left = (dt.date.fromisoformat(e["due"]) - t).days
            before = soon.get(e["template"], 0)
            # يوم الميعاد، وقبله بشوية، ولو اتأخر كل 3 أيام
            if left not in (0, before) and not (left < 0 and left % 3 == 0 and e["template"] != "stock"):
                continue
            if e["template"] == "stock":
                body = "صلاحيته بتخلص النهاردة" if left == 0 else f"صلاحيته بتخلص بعد {days(left)}"
            else:
                body = "النهاردة" if left == 0 else "بكرة" if left == 1 else f"متأخر {days(-left)}"
            if e["amount"]:
                body += f"، {e['amount']:g} جنيه"
            for m in members:
                if seen[m["id"]].get(e["section"]) and e["person"] in (None, m["id"]):
                    self.notify([m], None, None, f"{e['icon']} {e['title']}", body)

    def forget_sections(self, uid):
        self.x("DELETE FROM perms WHERE user=?", uid)
        self.x("UPDATE entries SET person=NULL WHERE person=?", uid)
        self.x("DELETE FROM parts WHERE user=? AND done=0", uid)
