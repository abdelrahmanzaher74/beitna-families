"""مين فين: كل واحد بيقول هو فين بزرار، والأولاد يقدروا يشغّلوا المكان الأوتوماتيك لماما وبابا.

قواعد ماتتكسرش:
- المكان الأوتوماتيك للأولاد بس، وهما اللي بيشغّلوه وبيقفلوه. محدش يقدر يشغّله بدالهم.
- النقطة على الخريطة بيشوفها ماما وبابا بس، وصاحبها بيعرف مين شايفه.
- بنحفظ آخر نقطة بس، مش المشوار. ودخول وخروج الأماكن بيتمسح بعد أسبوع.
"""
import json
import math

from common import DAY, ApiError, choice, clock, integer, text, ts
from people import KIDS, PARENTS, say

WHERE = {"home", "way", "out"}
PLACE_ACTIONS = dict.fromkeys(("status_set", "share_set", "location", "place_save", "place_delete", "help_call", "help_seen"))

PLACE_SCHEMA = """
CREATE TABLE IF NOT EXISTS status(user INTEGER PRIMARY KEY, kind TEXT, label TEXT, at INTEGER);
CREATE TABLE IF NOT EXISTS sharing(user INTEGER PRIMARY KEY, since INTEGER);
CREATE TABLE IF NOT EXISTS points(user INTEGER PRIMARY KEY, lat REAL, lng REAL, acc INTEGER, battery INTEGER, at INTEGER);
CREATE TABLE IF NOT EXISTS places(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, icon TEXT, lat REAL, lng REAL, radius INTEGER, home INTEGER, leave INTEGER, arrive INTEGER, kids TEXT, by INTEGER);
CREATE TABLE IF NOT EXISTS inside(place INTEGER, user INTEGER, inside INTEGER, PRIMARY KEY(place, user));
CREATE TABLE IF NOT EXISTS moves(id INTEGER PRIMARY KEY AUTOINCREMENT, user INTEGER, name TEXT, out INTEGER, at INTEGER);
CREATE TABLE IF NOT EXISTS helps(id INTEGER PRIMARY KEY AUTOINCREMENT, user INTEGER, text TEXT, lat REAL, lng REAL, seen TEXT, at INTEGER);
"""

HAND_HOURS = 12  # «أنا في الشغل» بتاعة الصبح مالهاش معنى بالليل
STALE = 3 * 3600  # نقطة أقدم من كده مابنقولش بيها هو فين دلوقتي
MIN_RADIUS, MAX_RADIUS = 100, 50_000


def meters(a, b):
    p1, p2 = math.radians(a["lat"]), math.radians(b["lat"])
    h = math.sin((p2 - p1) / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(math.radians(b["lng"] - a["lng"]) / 2) ** 2
    return 12_742_000 * math.asin(math.sqrt(min(1, h)))


def spot(d):
    lat, lng = d.get("lat"), d.get("lng")
    if type(lat) not in (int, float) or type(lng) not in (int, float) or not -90 <= lat <= 90 or not -180 <= lng <= 180:
        raise ApiError("المكان مش صحيح")
    return round(float(lat), 6), round(float(lng), 6)


class Places:
    # ---------- أنا فين ----------
    def hand(self, uid):
        r = self.q("SELECT kind,label,at FROM status WHERE user=? AND at>?", uid, ts() - HAND_HOURS * 3600)
        return r[0] if r else None

    def auto(self, uid):
        """من المكان الأوتوماتيك: جوه أنهي نطاق"""
        p = self.q("SELECT p.at FROM points p JOIN sharing s ON s.user=p.user WHERE p.user=? AND p.at>?", uid, ts() - STALE)
        if not p:
            return None
        z = self.q("SELECT p.name,p.home FROM inside i JOIN places p ON p.id=i.place WHERE i.user=? AND i.inside=1 ORDER BY p.home DESC, p.radius LIMIT 1", uid)
        if z:
            return {"kind": "home" if z[0]["home"] else "out", "label": "" if z[0]["home"] else z[0]["name"], "at": p[0]["at"], "auto": 1}
        # من غير نطاق للبيت مش هنعرف هو برا ولا في البيت
        known = self.q("SELECT 1 FROM inside i JOIN places p ON p.id=i.place WHERE i.user=? AND p.home=1", uid)
        return {"kind": "out", "label": "", "at": p[0]["at"], "auto": 1} if known else None

    def where(self, uid):
        hand, auto = self.hand(uid), self.auto(uid)
        if not auto or not hand:
            return auto or hand
        # «في السكة» بإيده أوضح من «برا» الأوتوماتيك
        plain = auto["kind"] == "out" and not auto["label"] and hand["kind"] != "home"
        return hand if plain or hand["at"] > auto["at"] else auto

    def do_status_set(self, u, d, lv, members):
        if not d.get("where"):
            self.x("DELETE FROM status WHERE user=?", u["id"])
            return
        kind, was = choice(d, "where", WHERE), self.where(u["id"])
        self.x("INSERT OR REPLACE INTO status VALUES(?,?,?,?)", u["id"], kind, text(d, "label", 24, False), ts())
        if was and was["kind"] == kind:
            return
        if kind == "way":
            self.notify(members, u["id"], None, f"{u['name']} في السكة 🚗", "في الطريق للبيت")
        elif kind == "home":
            self.close_outing(u["id"], was["at"] if was else 0)
            seen = self.auto(u["id"])  # بيقول في البيت والخريطة بتقول برا: مانبعتش خبر مش مظبوط
            if u["relation"] in KIDS and not (seen and seen["kind"] != "home"):
                self.notify(self.parents(members), u["id"], None, f"{u['name']} {say(u, 'وصل', 'وصلت')} البيت 🏠", f"الساعة {clock(ts())}")

    def close_outing(self, uid, left):
        """رجع البيت. left: آخر مرة عرفنا إنه برا، عشان إذن لسه ماستخدموش مايتقفلش"""
        self.x("UPDATE asks SET status='back', closed=? WHERE user=? AND ask='outing' AND status='yes' AND (until<=? OR closed<=?)", ts(), uid, ts(), left or 0)

    # ---------- المكان الأوتوماتيك ----------
    def do_share_set(self, u, d, lv, members):
        on = self.q("SELECT 1 FROM sharing WHERE user=?", u["id"])
        if d.get("on"):
            self.need_kid(u, members)
            if not on:
                self.x("INSERT INTO sharing VALUES(?,?)", u["id"], ts())
        else:
            self.stop_sharing(u["id"])
        if bool(on) != bool(d.get("on")):
            did = say(u, "شغّل", "شغّلت") if d.get("on") else say(u, "قفل", "قفلت", "قفل")
            self.notify(self.parents(members), u["id"], None, f"{u['name']} {did} مشاركة المكان", "تقدر تشوفه على الخريطة" if d.get("on") else "تنبيهات الخروج والوصول وقفت لحد ما تشتغل تاني")

    def stop_sharing(self, uid):
        for t in ("sharing", "points", "inside"):
            self.x(f"DELETE FROM {t} WHERE user=?", uid)

    def do_location(self, u, d, lv, members):
        """من خدمة الموبايل كل كام دقيقة. on=False معناها وقّف الخدمة"""
        if u["relation"] not in KIDS or not self.q("SELECT 1 FROM sharing WHERE user=?", u["id"]):
            return {"on": False}
        lat, lng = spot(d)
        at = integer(d, "at") if d.get("at") else ts()
        at = at if ts() - DAY < at <= ts() else ts()  # ساعة الموبايل ممكن تبقى غلط
        old = self.q("SELECT at FROM points WHERE user=?", u["id"])
        if old and old[0]["at"] > at:
            return {"on": True}
        battery = integer(d, "battery", 0, 100) if d.get("battery") is not None else None
        p = {"lat": lat, "lng": lng, "acc": min(100_000, max(0, integer(d, "acc"))), "at": at}
        self.x("INSERT OR REPLACE INTO points VALUES(?,?,?,?,?,?)", u["id"], lat, lng, p["acc"], battery, at)
        for z in self.places_for(u["id"]):
            self.cross(u, z, p, members)
        return {"on": True}

    def places_for(self, uid):
        return [z for z in self.places() if not z["kids"] or uid in z["kids"]]

    def places(self):
        out = self.q("SELECT * FROM places ORDER BY home DESC, id")
        for z in out:
            z["kids"] = json.loads(z["kids"])
        return out

    def cross(self, u, z, p, members=None):
        """members=None: بنعرف هو جوه ولا برا من غير تنبيه"""
        far = meters(p, z)
        if far <= z["radius"] and p["acc"] <= max(100, z["radius"]):
            now = 1
        elif far - p["acc"] > z["radius"]:
            now = 0
        else:
            return  # الدقة ماتكفيش نقول جوه ولا برا، فمانقلقش حد على الفاضي
        was = self.q("SELECT inside FROM inside WHERE place=? AND user=?", z["id"], u["id"])
        self.x("INSERT OR REPLACE INTO inside VALUES(?,?,?)", z["id"], u["id"], now)
        if not was or was[0]["inside"] == now or members is None:
            return
        self.x("INSERT INTO moves(user,name,out,at) VALUES(?,?,?,?)", u["id"], z["name"], 1 - now, p["at"])
        parents, when = self.parents(members), f"الساعة {clock(p['at'])}"
        if now:
            if z["home"]:
                self.close_outing(u["id"], self.q("SELECT MAX(at) t FROM moves WHERE user=? AND out=1 AND name=?", u["id"], z["name"])[0]["t"])
            if z["arrive"]:
                self.notify(parents, u["id"], None, f"{u['name']} {say(u, 'وصل', 'وصلت')} {z['name']} {z['icon']}", when)
        elif z["leave"]:
            leave = self.outing_now(u["id"])
            about = f"{say(u, 'معاه', 'معاها')} إذن لحد {clock(leave['until'])}" if leave else "افتح الخريطة وشوف المكان دلوقتي"
            self.notify(parents, u["id"], None, f"{u['name']} {say(u, 'خرج', 'خرجت')} من {z['name']}", f"{when}. {about}", urgent=not leave)

    # ---------- الأماكن ----------
    def do_place_save(self, u, d, lv, members):
        self.need_parent(u)
        lat, lng = spot(d)
        kids = d.get("kids") or []
        if not isinstance(kids, list) or not all(type(k) is int for k in kids):
            raise ApiError("اختار من الأولاد")
        for k in kids:
            self.kid(members, k)
        vals = (text(d, "name", 30), text(d, "icon", 8), lat, lng, integer(d, "radius", MIN_RADIUS, MAX_RADIUS),
                *(int(bool(d.get(k))) for k in ("home", "leave", "arrive")), json.dumps(sorted(set(kids))))
        if d.get("id"):
            pid = integer(d, "id")
            self.x("UPDATE places SET name=?,icon=?,lat=?,lng=?,radius=?,home=?,leave=?,arrive=?,kids=? WHERE id=?", *vals, pid)
            self.x("DELETE FROM inside WHERE place=?", pid)
        else:
            self.limit_rows("places", 20)
            pid = self.x("INSERT INTO places(name,icon,lat,lng,radius,home,leave,arrive,kids,by) VALUES(?,?,?,?,?,?,?,?,?,?)", *vals, u["id"]).lastrowid
        for z in self.places():
            for p in self.q("SELECT * FROM points") if z["id"] == pid else ():
                if not z["kids"] or p["user"] in z["kids"]:
                    self.cross({"id": p["user"]}, z, p)

    def do_place_delete(self, u, d, lv, members):
        self.need_parent(u)
        pid = integer(d, "id")
        self.x("DELETE FROM places WHERE id=?", pid)
        self.x("DELETE FROM inside WHERE place=?", pid)

    # ---------- محتاج مساعدة ----------
    def do_help_call(self, u, d, lv, members):
        lat, lng = spot(d) if d.get("lat") is not None else (None, None)
        if self.q("SELECT 1 FROM helps WHERE user=? AND at>?", u["id"], ts() - 60):
            return  # دوس على الزرار مرتين من القلق
        body = text(d, "text", 200, False)
        self.x("INSERT INTO helps(user,text,lat,lng,seen,at) VALUES(?,?,?,?,'[]',?)", u["id"], body, lat, lng, ts())
        self.notify(members, u["id"], None, f"🆘 {u['name']} {say(u, 'محتاج', 'محتاجة', 'محتاج')} مساعدة دلوقتي", body or "افتح التطبيق أو اتصل على طول", urgent=True)

    def do_help_seen(self, u, d, lv, members):
        h = self.q("SELECT * FROM helps WHERE id=? AND at>?", integer(d, "id"), ts() - DAY)
        if not h:
            raise ApiError("الطلب ده خلص", 404)
        seen = json.loads(h[0]["seen"])
        if h[0]["user"] == u["id"]:  # صاحبها بيقول «خلاص، أنا تمام»
            self.x("DELETE FROM helps WHERE id=?", h[0]["id"])
            self.notify(members, u["id"], None, f"{u['name']}: خلاص، أنا تمام 💚", "")
        elif u["id"] not in seen:
            self.x("UPDATE helps SET seen=? WHERE id=?", json.dumps([*seen, u["id"]]), h[0]["id"])
            self.notify(members, u["id"], h[0]["user"], f"{u['name']} {say(u, 'شاف', 'شافت', 'شاف')} رسالتك", "المساعدة في الطريق", urgent=True)

    # ---------- اللي بيتبعت للتطبيق ----------
    def places_state(self, me, members):
        uid, parent = me["id"], me["relation"] in PARENTS
        sees = lambda x: parent or x == uid  # الأوتوماتيك لماما وبابا وصاحبه بس
        where, track = {}, {}
        for m in members:
            w = self.where(m["id"]) if sees(m["id"]) else self.hand(m["id"])
            if w:
                where[str(m["id"])] = w
        for s in self.q("SELECT s.since, s.user, p.lat, p.lng, p.acc, p.battery, p.at FROM sharing s LEFT JOIN points p ON p.user=s.user"):
            if sees(s["user"]):
                track[str(s.pop("user"))] = s
        zones = self.places() if parent else self.places_for(uid) if me["relation"] in KIDS else []
        moves = self.q("SELECT user,name,out,at FROM moves WHERE at>? ORDER BY at DESC, id DESC LIMIT 60", ts() - 7 * DAY)
        helps = self.q("SELECT * FROM helps WHERE at>? ORDER BY id DESC LIMIT 5", ts() - 6 * 3600)
        for h in helps:
            h["seen"] = json.loads(h["seen"])
        return {"where": where, "track": track, "places": zones, "moves": [m for m in moves if sees(m["user"])], "helps": helps}

    def places_clean(self):
        self.x("DELETE FROM moves WHERE at<?", ts() - 7 * DAY)
        self.x("DELETE FROM helps WHERE at<?", ts() - 2 * DAY)

    def forget_places(self, uid):
        self.stop_sharing(uid)
        for t in ("status", "moves", "helps"):
            self.x(f"DELETE FROM {t} WHERE user=?", uid)
        for z in self.places():
            if uid in z["kids"]:
                left = [k for k in z["kids"] if k != uid]
                # نطاق كان ليه لوحده مايبقاش فجأة لكل إخواته
                self.x("UPDATE places SET kids=? WHERE id=?", json.dumps(left), z["id"]) if left else self.x("DELETE FROM places WHERE id=?", z["id"])
