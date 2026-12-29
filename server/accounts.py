"""الحسابات والعائلات والدعوات. main.db فيه الحسابات بس، وكل عيلة بياناتها في ملف لوحدها."""
import collections
import hashlib
import hmac
import json
import re
import secrets
import sqlite3
import threading
import time
from pathlib import Path

from common import API, DAY, ApiError, integer, text, today, ts, unknown
from family import FamilyData
from people import KIDS, PARENTS, relation, say

SCRYPT = {"n": 2**14, "r": 8, "p": 5}
SESSION_DAYS = 120
INVITE_DAYS = 7
MAX_MEMBERS = 20
OPEN_FILES = 40
LETTERS = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"

SCHEMA = """
CREATE TABLE IF NOT EXISTS families(id TEXT PRIMARY KEY, name TEXT, at INTEGER);
CREATE TABLE IF NOT EXISTS users(id INTEGER PRIMARY KEY AUTOINCREMENT, family TEXT, username TEXT UNIQUE, name TEXT, role TEXT, salt TEXT, pw TEXT, at INTEGER, relation TEXT, seen TEXT);
CREATE TABLE IF NOT EXISTS sessions(token TEXT PRIMARY KEY, user INTEGER, at INTEGER, push TEXT);
CREATE TABLE IF NOT EXISTS invites(id INTEGER PRIMARY KEY AUTOINCREMENT, code TEXT UNIQUE, family TEXT, label TEXT, role TEXT, levels TEXT, by INTEGER, expires INTEGER, relation TEXT);
CREATE TABLE IF NOT EXISTS resets(user INTEGER PRIMARY KEY, code TEXT, expires INTEGER);
CREATE TABLE IF NOT EXISTS recovery(user INTEGER PRIMARY KEY, code TEXT);
CREATE TABLE IF NOT EXISTS admin(salt TEXT, pw TEXT);
"""


def new_code(groups):
    return "-".join("".join(secrets.choice(LETTERS) for _ in range(4)) for _ in range(groups))


def digest(s):
    return hashlib.sha256(str(s).encode()).hexdigest()


def code_digest(s):
    """الكود يتقبل بأي شكل: حروف صغيرة أو من غير شرط"""
    return digest("".join(c for c in str(s or "").upper() if c.isalnum()))


def hash_pw(pw, salt):
    return hashlib.scrypt(pw.encode(), salt=salt.encode(), maxmem=2**27, **SCRYPT).hex()


class Limiter:
    """عدد محاولات محدود لكل اسم أو عنوان"""

    def __init__(self):
        self.hits, self.lock = {}, threading.Lock()

    def hit(self, k, limit, seconds):
        now = time.time()
        with self.lock:
            if len(self.hits) > 5000:
                self.hits = {a: b for a, b in self.hits.items() if b[1] > now}
            n, until = self.hits.get(k, (0, 0))
            if until <= now:
                n, until = 0, now + seconds
            if n >= limit:
                raise ApiError("محاولات كتير. استنى شوية وجرب تاني", 429)
            self.hits[k] = (n + 1, until)

    def clear(self, k):
        with self.lock:
            self.hits.pop(k, None)


class App:
    def __init__(self, folder, beta_code=None):
        self.folder = Path(folder)
        (self.folder / "families").mkdir(parents=True, exist_ok=True)
        self.books = {}  # لينكات كتاب العيلة: بصمة الكود -> (العضو، السنة، بيخلص إمتى). في الذاكرة بس
        self.daily = None  # النسخة الاحتياطية اليومية، لو السيرفر اشتغل بيها
        self.push = None  # الإشعارات الفورية (push.py)، لو فيه مشروع Firebase
        self.wake = set()  # اللي جالهم إشعار في الطلب ده، وموبايلاتهم لسه ماتنبهتش
        self.admins = {}  # اللي داخل صفحة الإدارة: بصمة التذكرة -> بتخلص إمتى
        self.beta_code = beta_code  # لو موجود: عمل عيلة جديدة محتاج كود التجربة
        self.db = sqlite3.connect(self.folder / "main.db", check_same_thread=False, timeout=15)
        self.db.row_factory = sqlite3.Row
        self.lock = threading.RLock()
        self.limit = Limiter()
        self.open = collections.OrderedDict()
        self.seen = collections.OrderedDict()  # آخر رد اتبعت لكل عضو
        self.db.execute("PRAGMA secure_delete=ON")
        self.db.executescript("BEGIN;" + SCHEMA + "COMMIT;")
        for t, col in (("users", "relation"), ("invites", "relation"), ("users", "seen"), ("sessions", "push")):  # داتا من نسخة أقدم
            if col not in [c["name"] for c in self.q(f"PRAGMA table_info({t})")]:
                self.x(f"ALTER TABLE {t} ADD COLUMN {col} TEXT")

    def close(self):
        for f in self.open.values():
            f.close()
        self.open.clear()
        self.db.close()

    def q(self, sql, *a):
        return [dict(r) for r in self.db.execute(sql, a)]

    def x(self, sql, *a):
        return self.db.execute(sql, a)

    def path(self, fid):
        assert re.fullmatch(r"[0-9a-f]{24}", fid)
        return self.folder / "families" / f"{fid}.db"

    def data(self, fid):
        if fid not in self.open:
            self.open[fid] = FamilyData(self.path(fid), self.wake)
        self.open.move_to_end(fid)
        while len(self.open) > OPEN_FILES:
            self.open.popitem(last=False)[1].close()
        return self.open[fid]

    # ---------- التسجيل والدخول (من غير حساب) ----------
    def username(self, d):
        username = text(d, "username", 40).lower()
        if not re.fullmatch(r"[a-z0-9_.]{3,20}", username):
            raise ApiError("اسم المستخدم من 3 لـ 20 حرف إنجليزي أو رقم")
        return username

    def credentials(self, d):
        username, pw = self.username(d), self.password(d, "password")
        if pw.lower() == username:
            raise ApiError("الباسورد ماينفعش يبقى زي اسم المستخدم")
        return username, pw

    def password(self, d, k):
        pw = str(d.get(k) or "")
        if not 8 <= len(pw) <= 100:
            raise ApiError("الباسورد 8 حروف على الأقل")
        return pw

    def session(self, uid):
        token = secrets.token_urlsafe(32)
        self.x("INSERT INTO sessions(token,user,at) VALUES(?,?,?)", digest(token), uid, int(time.time()))
        return token

    def add_user(self, fid, username, name, role, rel, salt, pw, levels=None):
        try:
            uid = self.x("INSERT INTO users(family,username,name,role,relation,salt,pw,at) VALUES(?,?,?,?,?,?,?,?)",
                         fid, username, name, role, rel, salt, pw, int(time.time())).lastrowid
        except sqlite3.IntegrityError:
            raise ApiError("اسم المستخدم ده محجوز. جرب اسم تاني", 409)
        fam = self.data(fid)
        with fam.db:
            base = fam.default_levels(role)
            fam.set_levels(uid, base | {k: v for k, v in (levels or {}).items() if k in base})
        return uid

    def signup(self, d, ip):
        self.limit.hit("signup:" + ip, 10, 3600)
        if self.beta_code and not hmac.compare_digest(code_digest(d.get("beta")), code_digest(self.beta_code)):
            raise ApiError("كود التجربة مش صحيح", 403)
        family, name, wanted, rel = text(d, "family", 40), text(d, "name", 30), d.get("sections"), relation(d)
        username, pw = self.credentials(d)
        salt = secrets.token_hex(16)
        h, fid, recovery = hash_pw(pw, salt), secrets.token_hex(12), new_code(4)
        try:
            with self.lock, self.db:
                self.x("INSERT INTO families VALUES(?,?,?)", fid, family, int(time.time()))
                uid = self.add_user(fid, username, name, "owner", rel, salt, h)
                if isinstance(wanted, list):
                    fam = self.data(fid)
                    with fam.db:
                        fam.choose_sections(wanted)
                self.x("INSERT INTO recovery VALUES(?,?)", uid, code_digest(recovery))
                return {"token": self.session(uid), "recovery": recovery}
        except ApiError:
            with self.lock:
                self.drop_file(fid)
            raise

    def find_invite(self, code):
        r = self.q("SELECT i.*, f.name family_name FROM invites i JOIN families f ON f.id=i.family WHERE i.code=? AND i.expires>?",
                   code_digest(code), int(time.time()))
        if not r:
            raise ApiError("كود الدعوة غلط أو وقته خلص", 404)
        return r[0]

    def invite_info(self, d, ip):
        self.limit.hit("code:" + ip, 20, 600)
        with self.lock:
            i = self.find_invite(d.get("code"))
        return {"family": i["family_name"], "label": i["label"], "role": i["role"], "relation": i["relation"]}

    def join(self, d, ip):
        self.limit.hit("code:" + ip, 20, 600)
        with self.lock:
            self.find_invite(d.get("code"))
        name = text(d, "name", 30)
        username, pw = self.credentials(d)
        salt = secrets.token_hex(16)
        h = hash_pw(pw, salt)
        with self.lock, self.db:
            i = self.find_invite(d.get("code"))  # ممكن يكون اتستخدم خلال التشفير
            if len(self.members(i["family"])) >= MAX_MEMBERS:
                raise ApiError("العيلة وصلت لأقصى عدد أعضاء")
            uid = self.add_user(i["family"], username, name, i["role"], i["relation"], salt, h, json.loads(i["levels"]))
            self.x("DELETE FROM invites WHERE id=?", i["id"])
            fam, members = self.data(i["family"]), self.members(i["family"])
            with fam.db:
                fam.notify([m for m in members if m["role"] != "member"], uid, None, "عضو جديد في العيلة 👋", name)
                self.new_eyes(fam, members, uid)
            return {"token": self.session(uid)}

    def login(self, d, ip):
        username, pw = str(d.get("username") or "").strip().lower()[:40], str(d.get("password") or "")[:100]
        self.limit.hit("ip:" + ip, 40, 600)
        self.limit.hit("login:" + username, 8, 300)
        with self.lock:
            r = self.q("SELECT * FROM users WHERE username=?", username)
        # نفس الوقت ونفس الرد سواء الاسم موجود أو لأ
        ok = hmac.compare_digest(hash_pw(pw, r[0]["salt"] if r else "x"), r[0]["pw"] if r else "")
        if not ok:
            raise ApiError("اسم المستخدم أو الباسورد غلط", 401)
        self.limit.clear("login:" + username)
        with self.lock, self.db:
            self.x("DELETE FROM sessions WHERE at<?", int(time.time()) - SESSION_DAYS * DAY)
            if not self.q("SELECT 1 FROM users WHERE id=? AND pw=?", r[0]["id"], r[0]["pw"]):
                raise ApiError("اسم المستخدم أو الباسورد غلط", 401)
            return {"token": self.session(r[0]["id"])}

    def reset(self, d, ip):
        """باسورد جديد بكود من مسؤول العيلة، أو بكود الاسترجاع بتاع صاحبها"""
        username, code = str(d.get("username") or "").strip().lower()[:40], code_digest(d.get("code"))
        self.limit.hit("code:" + ip, 20, 600)
        self.limit.hit("reset:" + username, 8, 900)
        pw, salt = self.password(d, "password"), secrets.token_hex(16)
        h = hash_pw(pw, salt)
        with self.lock, self.db:
            u = self.q("SELECT * FROM users WHERE username=?", username)
            uid = u[0]["id"] if u else 0
            temp = self.q("SELECT 1 FROM resets WHERE user=? AND code=? AND expires>?", uid, code, int(time.time()))
            owner = self.q("SELECT 1 FROM recovery WHERE user=? AND code=?", uid, code)
            if not temp and not owner:
                raise ApiError("الاسم أو الكود غلط، أو وقت الكود خلص", 401)
            self.set_password(uid, salt, h)
            out = {"token": self.session(uid)}
            if owner:  # الكود بيتستخدم مرة واحدة
                out["recovery"] = self.new_recovery(uid)
            return out

    def set_password(self, uid, salt, h):
        self.x("UPDATE users SET salt=?, pw=? WHERE id=?", salt, h, uid)
        self.x("DELETE FROM sessions WHERE user=?", uid)
        self.x("DELETE FROM resets WHERE user=?", uid)

    def new_recovery(self, uid):
        code = new_code(4)
        self.x("INSERT OR REPLACE INTO recovery VALUES(?,?)", uid, code_digest(code))
        return code

    PUBLIC = {"signup", "invite_info", "join", "login", "reset"}

    # ---------- بعد الدخول ----------
    def user(self, token):
        r = self.q("SELECT u.* FROM sessions s JOIN users u ON u.id=s.user WHERE s.token=? AND s.at>?",
                   digest(token or ""), int(time.time()) - SESSION_DAYS * DAY)
        if not r:
            raise ApiError("سجل دخولك تاني", 401)
        return r[0]

    def members(self, fid):
        return self.q("SELECT id,name,role,username,relation FROM users WHERE family=? ORDER BY id", fid)

    def new_eyes(self, fam, members, uid):
        """ماما أو بابا جديد: اللي مشغّل مكانه لازم يعرف مين بقى شايفه"""
        m = next(m for m in members if m["id"] == uid)
        if m["relation"] in PARENTS:
            on = {r["user"] for r in fam.q("SELECT user FROM sharing")}
            fam.notify([k for k in members if k["id"] in on], uid, None, f"{m['name']} {say(m, 'بقى يقدر يشوف', 'بقت تقدر تشوف')} مكانك", "تقدر تقفل مشاركة المكان في أي وقت")

    def state(self, u):
        fam, members = self.data(u["family"]), self.members(u["family"])
        fam.tick(members)
        with fam.reading():
            s = {"api": API, **fam.state(u["id"], members)}
            manager = u["role"] != "member"
            s["me"] = {k: u[k] for k in ("id", "name", "role", "username", "relation")}
            if u["role"] == "owner":
                s["me"]["has_recovery"] = bool(self.q("SELECT 1 FROM recovery WHERE user=?", u["id"]))
            s["family"] = {"name": self.q("SELECT name FROM families WHERE id=?", u["family"])[0]["name"]}
            s["people"] = [{"id": m["id"], "name": m["name"], "role": m["role"], "relation": m["relation"],
                            **({"username": m["username"], "levels": fam.levels(m["id"])} if manager else {})} for m in members]
            if manager:
                s["invites"] = self.q("SELECT id,label,role,relation,expires FROM invites WHERE family=? AND expires>? ORDER BY id DESC",
                                      u["family"], int(time.time()))
                s["manage"] = fam.managed(u)
                s["defaults"] = {r: fam.default_levels(r) for r in ("member", "admin")}
            # بصمة: التطبيق بيبعتها المرة الجاية، ولو مفيش جديد السيرفر بيرد بكلمة واحدة بدل كل البيانات
            s["tag"] = digest(json.dumps(s, sort_keys=True))[:16]
            self.seen[u["id"]] = self.version(fam), s["tag"]
        self.seen.move_to_end(u["id"])
        while len(self.seen) > 5000:
            self.seen.popitem(last=False)
        return s

    def version(self, fam):
        # كل 5 دقايق نحسب من الأول، عشان الحاجات اللي بتتغير بالوقت لوحده زي لمّة ميعادها عدى
        return *fam.version(), self.db.total_changes, self.db.execute("PRAGMA data_version").fetchone()[0], ts() // 300

    def get(self, token, name, args):
        """طلبات القراية"""
        u = self.user(token)
        fam = self.data(u["family"])
        if name == "state":
            if u["seen"] != today().isoformat():  # اليوم بس، مش الساعة: كفاية نعرف العيلة لسه بتستخدمه ولا لأ
                with self.db:
                    self.x("UPDATE users SET seen=? WHERE id=?", today().isoformat(), u["id"])
            # التنبيهات الجديدة بتيجي مع نفس الطلب، بدل طلب تاني كل مرة
            fam.tick(self.members(u["family"]))
            news = {"news": fam.notifications(u["id"], integer(args, "after"))["items"]} if args.get("after") else {}
            # أغلب الطلبات «فيه جديد؟» والرد لأ، فمانبنيش كل البيانات عشان نقول لأ
            have = args.get("have")
            if have and self.seen.get(u["id"]) == (self.version(fam), have):
                return {"same": True, **news}
            s = self.state(u)
            return {"same": True, **news} if have == s["tag"] else {**s, **news}
        if name == "notifications":
            fam.tick(self.members(u["family"]))
            return fam.notifications(u["id"], integer(args, "after") if args.get("after") else 0)
        if name == "memories":  # الأقدم من آخر واحدة ظاهرة
            day, mid = text(args, "day", 10), integer(args, "id")
            return {"memories": fam.memories("day<? OR (day=? AND id<?)", day, day, mid)}
        if name == "photo":
            return fam.photo(integer(args, "id"))
        raise unknown()

    MANAGE = {"family_rename", "invite_create", "invite_cancel", "member_levels", "member_role", "member_relation", "member_reset",
              "member_remove", "transfer", "password_change", "recovery_new", "account_delete", "family_delete", "logout", "rename_me", "book_link", "push_token"}

    def act(self, token, name, d):
        with self.lock:
            u = self.user(token)
        if name in self.MANAGE:
            # التأكد من الباسورد بيتم برا القفل لأنه بطيء
            if name in ("password_change", "recovery_new", "account_delete", "family_delete"):
                self.limit.hit(f"confirm:{u['id']}", 8, 300)
                if not hmac.compare_digest(hash_pw(str(d.get("confirm") or "")[:100], u["salt"]), u["pw"]):
                    raise ApiError("الباسورد الحالي غلط", 403)
            if name == "password_change":
                salt = secrets.token_hex(16)
                d = {"salt": salt, "hash": hash_pw(self.password(d, "password"), salt)}
            with self.lock, self.db:
                u = self.user(token)
                extra = getattr(self, "do_" + name)(u, d) or {}
                if extra.pop("gone", False):
                    return {"gone": True}
                return {**extra, "state": self.state(self.user(extra.get("token") or token))}
        with self.lock:
            u = self.user(token)
            if name == "location":
                self.limit.hit(f"location:{u['id']}", 240, 3600)
            extra = self.data(u["family"]).act(u, self.members(u["family"]), name, d)
            # الموبايل بيبعت مكانه كل كام دقيقة وهو مقفول، فمايستاهلش كل بيانات العيلة في كل مرة
            return extra if name == "location" else {**extra, "state": self.state(u)}

    # ---------- الإشعارات الفورية ----------
    def do_push_token(self, u, d):
        """عنوان الموبايل ده عند Firebase. مربوط بالدخول، فالخروج أو تغيير الباسورد بيمسحه معاه"""
        token = text(d, "token", 4096)
        self.x("UPDATE sessions SET push=NULL WHERE push=?", token)  # نفس الموبايل كان داخل بحساب تاني
        self.x("UPDATE sessions SET push=? WHERE token=? AND user=?", token, d.get("_token", ""), u["id"])

    def wake_up(self):
        """بعد ما الرد يوصل لصاحبه: نصحّي موبايلات اللي جالهم إشعار. الموبايل اللي فاته ده بيسأل لوحده كل ربع ساعة"""
        if not self.wake:
            return
        with self.lock:
            who = [*self.wake]
            self.wake.clear()
            phones = [s["push"] for uid in who if self.push for s in
                      self.q("SELECT push FROM sessions WHERE user=? AND push IS NOT NULL ORDER BY at DESC LIMIT 5", uid)]
        gone = self.push.send(phones) if phones else []
        if gone:
            with self.lock, self.db:
                for token in gone:
                    self.x("UPDATE sessions SET push=NULL WHERE push=?", token)

    # ---------- كتاب العيلة ----------
    def do_book_link(self, u, d):
        """لينك لكتاب السنة يتفتح في المتصفح. بيشتغل ساعة"""
        year, at = integer(d, "year", 2000, today().year), time.time()
        self.limit.hit(f"book:{u['id']}", 30, 3600)
        self.books = {k: b for k, b in self.books.items() if b[2] > at}
        code = secrets.token_urlsafe(18)
        self.books[digest(code)] = u["id"], year, at + 3600
        return {"path": f"/book/{code}"}

    def book(self, code):
        uid, year, until = self.books.get(digest(code), (0, 0, 0))
        u = self.q("SELECT family FROM users WHERE id=?", uid) if until > time.time() else []
        if not u:
            raise ApiError("اللينك ده وقته خلص. افتح الكتاب من التطبيق تاني", 404)
        fid = u[0]["family"]
        return self.data(fid), self.q("SELECT name FROM families WHERE id=?", fid)[0]["name"], self.members(fid), year

    # ---------- إدارة العيلة ----------
    def need_manager(self, u):
        if u["role"] not in ("owner", "admin"):
            raise ApiError("ده لمسؤول العيلة بس", 403)

    def need_owner(self, u):
        if u["role"] != "owner":
            raise ApiError("ده لصاحب العيلة بس", 403)

    def target(self, u, d):
        """عضو في نفس العيلة ومسموح لي أديره: المسؤول بيدير الأعضاء العاديين بس"""
        self.need_manager(u)
        r = self.q("SELECT * FROM users WHERE id=? AND family=?", integer(d, "user"), u["family"])
        if not r:
            raise ApiError("العضو ده مش في العيلة", 404)
        if u["role"] == "admin" and r[0]["role"] != "member":
            raise ApiError("صاحب العيلة بس اللي يعدّل المسؤولين", 403)
        return r[0]

    def clean_levels(self, u, raw, base, current=None):
        """محدش يدي صلاحية أعلى من اللي معاه"""
        raw = raw if isinstance(raw, dict) else {}
        fam = self.data(u["family"])
        mine, titles, out = fam.levels(u["id"]), {s["id"]: s["title"] for s in fam.sections()}, dict(base)
        for k, v in raw.items():
            if k not in titles or type(v) is not int or v not in (0, 1, 2):
                raise ApiError("صلاحية مش معروفة")
            out[k] = v
        if u["role"] != "owner":
            for k, v in out.items():
                had = (current or {}).get(k, 0)
                if v > mine[k] and v > had:
                    if k in raw:
                        raise ApiError(f"ماتقدرش تدي صلاحية على {titles[k] if mine[k] else 'القسم ده'} أعلى من اللي معاك", 403)
                    out[k] = mine[k]
        return out

    def do_family_rename(self, u, d):
        self.need_manager(u)
        self.x("UPDATE families SET name=? WHERE id=?", text(d, "name", 40), u["family"])

    def do_rename_me(self, u, d):
        self.x("UPDATE users SET name=? WHERE id=?", text(d, "name", 30), u["id"])

    def do_invite_create(self, u, d):
        self.need_manager(u)
        role = d.get("role") or "member"
        if role not in ("member", "admin"):
            raise ApiError("الدور مش معروف")
        rel = relation(d)
        if role == "admin" or rel in PARENTS:  # ماما وبابا بيشوفوا مكان الأولاد، فمش أي حد يضيفهم
            self.need_owner(u)
        now = int(time.time())
        pending = self.q("SELECT COUNT(*) n FROM invites WHERE family=? AND expires>?", u["family"], now)[0]["n"]
        if pending + len(self.members(u["family"])) >= MAX_MEMBERS:
            raise ApiError("العيلة وصلت لأقصى عدد أعضاء ودعوات")
        levels, code = self.clean_levels(u, d.get("levels"), self.data(u["family"]).default_levels(role)), new_code(3)
        self.x("DELETE FROM invites WHERE expires<=?", now)
        self.x("INSERT INTO invites(code,family,label,role,relation,levels,by,expires) VALUES(?,?,?,?,?,?,?,?)", code_digest(code),
               u["family"], text(d, "label", 30), role, rel, json.dumps(levels), u["id"], now + INVITE_DAYS * DAY)
        return {"code": code, "days": INVITE_DAYS}

    def do_invite_cancel(self, u, d):
        self.need_manager(u)
        i = self.q("SELECT * FROM invites WHERE id=? AND family=?", integer(d, "id"), u["family"])
        if i and (i[0]["role"] == "admin" or i[0]["relation"] in PARENTS):
            self.need_owner(u)
        self.x("DELETE FROM invites WHERE id=? AND family=?", integer(d, "id"), u["family"])

    def do_member_levels(self, u, d):
        t, fam = self.target(u, d), self.data(u["family"])
        now = fam.levels(t["id"])
        with fam.db:
            fam.set_levels(t["id"], self.clean_levels(u, d.get("levels"), now, now))

    def do_member_role(self, u, d):
        self.need_owner(u)
        t = self.target(u, d)
        if t["id"] == u["id"] or d.get("role") not in ("member", "admin"):
            raise ApiError("الدور ده ماينفعش يتغير كده")
        self.x("UPDATE users SET role=? WHERE id=?", d["role"], t["id"])

    def do_member_relation(self, u, d):
        """ماما ولا بابا ولا ابن... صاحب العيلة بس اللي يحددها، ليه ولغيره"""
        self.need_owner(u)
        t, rel, fam = self.target(u, d), relation(d), self.data(u["family"])
        self.x("UPDATE users SET relation=? WHERE id=?", rel, t["id"])
        with fam.db:
            if rel not in KIDS:
                fam.stop_sharing(t["id"])
            if t["relation"] not in PARENTS:
                self.new_eyes(fam, self.members(u["family"]), t["id"])

    def do_member_reset(self, u, d):
        t = self.target(u, d)
        if t["id"] == u["id"]:
            raise ApiError("غيّر الباسورد بتاعك من حسابي")
        if u["role"] != "owner":
            # كود الباسورد بيفتح الحساب، فماينفعش يبقى طريق لصلاحيات مش مع المسؤول
            fam = self.data(u["family"])
            mine = fam.levels(u["id"])
            if any(v > mine[k] for k, v in fam.levels(t["id"]).items()):
                raise ApiError("العضو ده معاه صلاحيات مش معاك. صاحب العيلة بس اللي يطلّع الكود", 403)
        return {"code": self.reset_code(t["id"]), "username": t["username"]}

    def reset_code(self, uid):
        code = new_code(3)
        self.x("INSERT OR REPLACE INTO resets VALUES(?,?,?)", uid, code_digest(code), int(time.time()) + DAY)
        return code

    def remove(self, uid, fid):
        for t in ("sessions", "resets", "recovery"):
            self.x(f"DELETE FROM {t} WHERE user=?", uid)
        self.x("DELETE FROM users WHERE id=?", uid)
        fam = self.data(fid)
        with fam.db:
            fam.forget(uid)

    def do_member_remove(self, u, d):
        t = self.target(u, d)
        if t["role"] == "owner":
            raise ApiError("صاحب العيلة ماينفعش يتشال")
        self.x("DELETE FROM invites WHERE by=?", t["id"])
        self.remove(t["id"], u["family"])

    def do_transfer(self, u, d):
        self.need_owner(u)
        t = self.target(u, d)
        if t["id"] == u["id"]:
            raise ApiError("أنت صاحب العيلة فعلًا")
        self.x("UPDATE users SET role='admin' WHERE id=?", u["id"])
        self.x("UPDATE users SET role='owner' WHERE id=?", t["id"])
        self.x("DELETE FROM recovery WHERE user=?", u["id"])

    # ---------- حسابي ----------
    def do_logout(self, u, d):
        self.x("DELETE FROM sessions WHERE user=? AND token=?", u["id"], d.get("_token", ""))
        return {"gone": True}

    def do_password_change(self, u, d):
        self.set_password(u["id"], d["salt"], d["hash"])
        return {"token": self.session(u["id"])}

    def do_recovery_new(self, u, d):
        self.need_owner(u)
        return {"recovery": self.new_recovery(u["id"])}

    def do_account_delete(self, u, d):
        if u["role"] == "owner":
            raise ApiError("انقل ملكية العيلة لحد تاني الأول، أو امسح العيلة كلها")
        self.remove(u["id"], u["family"])
        return {"gone": True}

    def drop_file(self, fid):
        if fid in self.open:
            self.open.pop(fid).close()
        for p in (self.path(fid), Path(str(self.path(fid)) + "-journal")):
            p.unlink(missing_ok=True)

    def do_family_delete(self, u, d):
        self.need_owner(u)
        for m in self.members(u["family"]):
            for t in ("sessions", "resets", "recovery"):
                self.x(f"DELETE FROM {t} WHERE user=?", m["id"])
        self.x("DELETE FROM users WHERE family=?", u["family"])
        self.x("DELETE FROM invites WHERE family=?", u["family"])
        self.x("DELETE FROM families WHERE id=?", u["family"])
        self.drop_file(u["family"])
        return {"gone": True}
