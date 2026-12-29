"""عيلة تجريبية بتلات أسابيع من الحياة: عشان نشوف التطبيق مليان، ونختبر الشاشات على ردود حقيقية.

python demo.py --run --open        -> فرجة سريعة: بيشغّل السيرفر عليها ويفتح المتصفح، وبتتمسح لما يقفل
python demo.py فولدر_جديد          -> بيانات تشتغل مع: server.py --data فولدر_جديد
python demo.py --states ملف.json   -> رد السيرفر لكل واحد، وأسامي كل الطلبات اللي يعرفها (لاختبار التطبيق)

الأسماء خيالية. الباسورد هنا معروف لأي حد يفتح الريبو، فماتشغّلهاش على سيرفر عليه ناس بجد.
"""
import datetime as dt
import json
import socket
import sys
import tempfile
from pathlib import Path
from unittest import mock

import accounts
import admin
import common
import family
import server

PASSWORD = "demo-family-tree"
TEXTS = {
    "omar": ["لما كنا في رأس البر وأنا عندي 7 سنين", "الكشري بتاع البيت", "نفسي نسافر أسوان كلنا", "جدي وهو بيحكي عن زمان", "الفجر، البيت كله هادي"],
    "mona": ["أول يوم مدرسة ليوسف، عيّطت أكتر منه", "أي أكلة ماطبختهاش أنا", "نقعد يوم كامل من غير موبايلات", "ريحة الخبيز عند تيتة", "وإحنا بنتعشى سوا"],
    "yousef": ["يوم ما النور قطع ولعبنا كوتشينة", "برجر", "نروح ملاهي", "لما كسبت الماتش وبابا كان هناك", "بعد المدرسة"],
    "laila": ["عيد ميلادي اللي فات", "مكرونة بشاميل", "قطة", "لما تيتة علمتني الكوتشينة", "الجمعة"],
}


# نقط عامة في القاهرة، مش بيت حد
HOME, SCHOOL, CLUB = (30.0444, 31.2357), (30.0561, 31.2394), (30.0626, 31.2197)


def spot(p, dx=0.0, dy=0.0):
    return {"lat": p[0] + dy, "lng": p[1] + dx}


class Demo:
    def __init__(self, folder, throwaway=False):
        self.app, self.throwaway = accounts.App(folder), throwaway
        self.clock = dt.datetime.now().replace(hour=9, minute=0, second=0, microsecond=0)
        self.real = self.clock
        self.t, self.ids = {}, {}

    def call(self, who, action, /, **body):
        self.app.limit.hits.clear()
        head = {"Authorization": f"Bearer {self.t[who]}"} if who else {}
        with mock.patch.object(self.app, "state", lambda u: {}):  # مش محتاجين الرد الكامل بعد كل حركة
            code, _, out = server.respond(self.app, None, "POST", "/api/" + action, head, json.dumps(body).encode())
        out = json.loads(out)
        if code != 200:
            raise SystemExit(f"{action} {body}: {out['error']}")
        return out

    def state(self, who):
        return json.loads(server.respond(self.app, None, "GET", "/api/state", {"Authorization": f"Bearer {self.t[who]}"})[2])

    def day(self, back, hour=14):
        """النهاردة بيقف عند دلوقتي، عشان اللي يفتحها الصبح مايلاقيش رسالة الساعة 1 الضهر"""
        self.clock = min((self.real - dt.timedelta(back)).replace(hour=hour), dt.datetime.now())

    def ahead(self, n):
        return (self.clock.date() + dt.timedelta(n)).isoformat()

    def people(self):
        r = self.call(None, "signup", family="بيت عمر ومنى", name="عمر", username="demo_omar", password=PASSWORD, relation="dad",
                      sections=["money", "fridge", "shopping", "meals", "lessons"])
        self.t["omar"] = r["token"]
        for who, name, role, rel, levels in (("mona", "منى", "admin", "mom", {"lessons": 2}), ("yousef", "يوسف", "member", "son", {}),
                                             ("laila", "ليلى", "member", "daughter", {"money": 0, "fridge": 1, "meals": 0, "lessons": 0})):
            code = self.call("omar", "invite_create", label=name, role=role, relation=rel, levels=levels)["code"]
            self.t[who] = self.call(None, "join", code=code, name=name, username="demo_" + who, password=PASSWORD)["token"]
        self.ids.update({who: self.state(who)["me"]["id"] for who in self.t})

    def life(self):
        call, ids = self.call, self.ids
        self.day(21)
        self.people()
        if self.throwaway:
            for db in (self.app.db, *(f.db for f in self.app.open.values())):
                db.execute("PRAGMA synchronous=OFF")
        call("mona", "gather_config", meal="الغدا", goal=4)
        call("omar", "relative_save", name="تيتة أم عمر", phone="0100 000 0000", every_days=3)
        call("mona", "relative_save", name="خالتو هناء (الكويت)", phone="", every_days=14)
        rel = {r["name"].split()[0]: r["id"] for r in self.state("omar")["relatives"]}
        soon = self.real.date() + dt.timedelta(3)
        call("mona", "occasion_save", name="يوسف", kind="birthday", month=soon.month, day=soon.day, year=2012, person=ids["yousef"])
        call("omar", "occasion_save", name="عمر ومنى", kind="anniversary", month=9, day=15, year=2008)
        call("mona", "occasion_save", name="ذكرى تخرّج منى", kind="other", month=6, day=2)
        for code in ("ramadan", "fitr", "spring"):
            call("mona", "season_toggle", code=code)
        call("laila", "capsule_add", text="يا ليلى الكبيرة، لسه بتحبي القطط؟ ويوسف لسه بيغلبك في الكوتشينة؟", open_on=self.real.date().isoformat())
        call("omar", "capsule_add", text="السنة الجاية نكون سافرنا أسوان زي ما وعدتكم", open_on=self.ahead(386))
        chores = call("omar", "section_add", title="مهام البيت", icon="🧹", template="chores", member_level=1)["section"]
        bills = call("omar", "section_add", title="أقساط وفواتير", icon="💳", template="payments", member_level=0)["section"]
        drugs = call("omar", "section_add", title="صيدلية البيت", icon="💊", template="stock", member_level=2)["section"]
        dates = call("mona", "section_add", title="مواعيد الدكاترة", icon="📅", template="dates", member_level=1)["section"]
        trip = call("mona", "section_add", title="شنطة السفر", icon="🧳", template="list", member_level=2)["section"]
        notes = call("mona", "section_add", title="أرقام مهمة", icon="📝", template="notes", member_level=1)["section"]
        khatma = call("omar", "section_add", title="ختمة العيلة", icon="🕌", template="khatma", member_level=2)["section"]
        for part, who, do in ((1, "omar", "done"), (2, "omar", "take"), (3, "mona", "done"), (4, "mona", "take"), (30, "laila", "done"), (29, "yousef", "take")):
            call(who, "part_" + do, section=khatma, part=part)
        for title, who, points, every in (("غسيل المواعين", "yousef", 5, 1), ("ترتيب الأوضة", "laila", 5, 7), ("ري الزرع", None, 10, 3)):
            call("omar", "entry_save", section=chores, title=title, person=ids.get(who), points=points, every_days=every, due=self.ahead(0))
        for title, amount, at in (("إيجار الشقة", 4500, 24), ("النت", 390, 21), ("قسط التلاجة", 850, 18)):
            call("omar", "entry_save", section=bills, title=title, amount=amount, every_days=30, due=self.ahead(at))
        for title, qty, unit, low, due in (("باراسيتامول", 1, "علبة", 1, 300), ("دوا الكحة للأطفال", 1, "إزازة", 0, 23), ("لزق طبي", 14, "", 5, None)):
            call("mona", "entry_save", section=drugs, title=title, qty=qty, unit=unit, min_qty=low, due=due and self.ahead(due))
        call("mona", "entry_save", section=dates, title="متابعة أسنان ليلى", note="العيادة تأكد قبلها بيوم", every_days=180, due=self.ahead(22), person=ids["mona"])
        for title in ("شواحن", "كريم شمس", "لعب للطريق"):
            call("laila", "entry_save", section=trip, title=title)
        call("mona", "entry_save", section=notes, title="السباك (أ. حسن)", note="0100 000 0000\nبيشتغل بعد 5. آخر مرة صلّح سخان المطبخ.")
        for name, parts in (("كشري", ["رز", "عدس", "مكرونة", "بصل", "صلصة"]), ("مكرونة بشاميل", ["مكرونة", "لبن", "دقيق", "لحمة مفرومة"]),
                            ("شوربة عدس", ["عدس", "بصل", "جزر"]), ("رز بالفراخ", ["رز", "فراخ", "بصل"]),
                            ("مكرونة بالصلصة", ["مكرونة", "صلصة", "توم"]), ("ملوخية بالفراخ", ["ملوخية", "فراخ", "توم"])):
            call("mona", "recipe_save", name=name, ingredients=parts)
        for name, slots, fee in (("سارة", [(1, "17:00"), (4, "17:00")], 300), ("كريم", [(d, "19:30") for d in range(1, 8)], 250)):
            call("mona", "student_save", name=name, slots=[{"day": d, "time": t} for d, t in slots], fee=fee, every_days=30, due=self.ahead(20), notes="")

        for back in range(20, -1, -1):
            self.day(back, 13)
            n = 20 - back
            for i, who in enumerate(self.t):
                came = (n * 3 + i * 5) % 7
                call(who, "gather_set", status="no" if came == 0 else "late" if came == 1 else "yes") if back or i < 2 else None
                if (n + i) % 4 != 3 and (back or i == 0):
                    call(who, "answer", text=TEXTS[who][(n + i) % 5])
            if n % 4 == 0:
                call("omar", "cash_take", amount=1500)
            if n % 2 == 0:
                call("mona", "expense_add", amount=[185, 90, 240, 320][n // 2 % 4], category=["أكل وطلبات", "فواتير", "علاج"][n // 2 % 3], note=["سوق الجمعة", "", "صيدلية"][n // 2 % 3])
            if n % 5 == 1:
                call("yousef", "my_expense_add", amount=35, category="مواصلات", note="")
            if n % 3 == 0:
                call(["omar", "mona"][n % 2], "call_add", id=rel["تيتة"], note=["بتسلم عليكم", "", "صحتها أحسن الحمد لله"][n // 3 % 3])
            if n % 4 == 1:
                call("yousef", "entry_done", id=self.entry(chores, "غسيل المواعين"))
            if n % 7 == 2:
                call("laila", "entry_done", id=self.entry(chores, "ترتيب الأوضة"))
                call("mona", "thanks_add", target=ids["laila"], text="على ترتيب الأوضة من غير ما حد يقول")
            if n % 6 == 3:
                call("omar", "memory_add", text=["أول مرة نعمل بيتزا في البيت. اتحرقت، وكلناها.", "الفرجة على الماتش كلنا على كنبة واحدة", "تيتة علّمتنا الكحك"][n // 6 % 3], day=self.ahead(0))
                call("mona", "heart", id=self.state("mona")["memories"][0]["id"])
                call("yousef", "thanks_add", target=ids["mona"], text="على الغدا الحلو")
            if n % 7 == 5:
                call("omar", "challenge_toggle")
                call("mona", "challenge_toggle")
        self.day(6)
        call("omar", "plan_add", title="فيلم في البيت", place="", note="ليلى تختار", at=common.ts() + 86400 * 2)
        for who in ("mona", "yousef"):
            call(who, "plan_vote", id=self.state(who)["plans"][-1]["id"], vote="yes")
        self.day(9, 20)  # الأسبوع اللي فات
        call("mona", "quiet_start", minutes=60)
        call("yousef", "quiet_join", id=self.state("mona")["quiet"]["id"])
        self.day(0, 13)
        got = call("mona", "parse", text="2 كيلو طماطم وكيلو لبن و12 بيضة و2 كيلو فراخ و3 كيلو رز وكيلو عدس و2 كيس مكرونة وكيلو بصل و3 علب صلصة")["parsed"]
        call("mona", "items_add", items=got)
        for name in ("جزر", "عيش", "منظف أرضيات"):
            call("yousef", "shop_add", name=name)
        call("omar", "plan_add", title="زيارة تيتة", place="بيت تيتة", note="نجيب معانا الكحك", every=7, at=int((self.real + dt.timedelta(1)).replace(hour=17).timestamp()))
        plan = self.state("omar")["plans"][-1]["id"]
        call("mona", "plan_vote", id=plan, vote="yes")
        call("yousef", "plan_vote", id=plan, vote="maybe")
        call("yousef", "post", kind="message", text="يا جماعة، عندي ماتش بكرة الساعة 5. حد جاي؟")
        call("mona", "post", kind="request", text="هات عيش وأنت راجع", target=ids["omar"])
        call("omar", "post", kind="request", text="حد يشغّل السخان قبل ما أوصل", target=None)
        call("mona", "post", kind="lunch", text="كشري")
        call("omar", "question_ask", text="لو معانا أسبوع أجازة، نقضيه فين؟")
        call("omar", "invite_create", label="تيتة أم عمر", role="member", relation="grandma", levels={"money": 0})
        self.roles()
        self.clock = dt.datetime.now()  # شغالة دلوقتي بجد، مش بوقت العيلة التجريبية
        # آخر إشارة من الأولاد دلوقتي، وإلا شبابيكهم هتبان مطفية
        call("yousef", "location", acc=22, battery=34, **spot(SCHOOL if self.clock.hour < 15 else CLUB, dy=.0004))
        call("laila", "location", acc=15, battery=71, **spot(HOME, dx=.0003))
        call("omar", "quiet_start", minutes=60)
        call("laila", "quiet_join", id=self.state("omar")["quiet"]["id"])

    def roles(self):
        """ماما وبابا والأولاد"""
        call, ids = self.call, self.ids
        call("mona", "place_save", name="البيت", icon="🏠", radius=200, home=True, leave=True, arrive=True, **spot(HOME))
        call("mona", "place_save", name="المدرسة", icon="🏫", radius=250, leave=True, arrive=True, **spot(SCHOOL))
        call("omar", "place_save", name="النادي", icon="⚽", radius=300, arrive=True, kids=[ids["yousef"]], **spot(CLUB))
        call("omar", "place_save", name="المنطقة كلها", icon="🗺️", radius=4000, leave=True, **spot(HOME))
        for who in ("yousef", "laila"):
            call(who, "share_set", on=True)
            call(who, "location", acc=18, battery=80, **spot(HOME, dy=.0002))
        self.day(0, 13)
        call("yousef", "location", acc=22, battery=52, **spot(SCHOOL, dy=.0004))
        call("omar", "status_set", where="out", label="الشغل")
        call("mona", "status_set", where="home")
        t = self.real.date()
        late = int(min(dt.datetime.combine(t, dt.time(20)), self.clock + dt.timedelta(hours=5)).timestamp())
        call("yousef", "ask_add", ask="outing", title="السينما", who="صحابه في الفصل", until=max(late, common.ts() + 3600))
        call("laila", "ask_add", ask="money", title="ألوان مية للرسم", amount=60)
        call("omar", "allowance_set", user=ids["yousef"], amount=150, every_days=7, due=self.ahead(0))
        call("omar", "allowance_set", user=ids["laila"], amount=80, every_days=7, due=self.ahead(3))
        call("omar", "allowance_give", user=ids["laila"])
        call("mona", "purse_add", user=ids["yousef"], amount=50, note="شاطر في الامتحان")
        for title, icon, points in (("أختار فيلم السهرة", "🎬", 25), ("ساعة لعب زيادة", "🎮", 40), ("خروجة ليك لوحدك", "🍕", 150)):
            call("mona", "reward_save", title=title, icon=icon, points=points)
        call("mona", "bonus_add", user=ids["laila"], points=10, note="ساعدت في السفرة من غير ما حد يقول")
        d = self.real.isoweekday()
        call("mona", "routine_save", user=ids["laila"], title="سباحة", icon="🏊", weekdays=[d, (d + 2) % 7 + 1], time="17:00", place="النادي", driver=ids["omar"])
        call("mona", "routine_save", user=ids["yousef"], title="درس رياضة", icon="📐", weekdays=[d], time="18:30", place="", driver=None)
        call("yousef", "routine_save", user=ids["yousef"], title="كورة", icon="⚽", weekdays=[d % 7 + 1], time="16:00", place="النادي", driver=None)
        dishes = {r["name"]: r["id"] for r in self.state("mona")["recipes"]}
        for n, dish in enumerate(("كشري", "مكرونة بشاميل", "سمك مشوي", None, "شوربة عدس")):
            if dish:
                call("mona", "menu_set", date=self.ahead(n), text=dish, recipe=dishes.get(dish))
        call("yousef", "wish_add", text="بيتزا في البيت")
        call("omar", "profile_set", phone="0100 000 0001", sizes={"top": "XL", "shoes": "44"})
        call("mona", "profile_set", phone="0100 000 0002", sizes={"top": "L", "shoes": "39", "note": "بتحب الألوان الهادية"})
        call("mona", "profile_set", user=ids["laila"], sizes={"top": "10 سنين", "bottom": "10 سنين", "shoes": "34"})
        call("yousef", "dayoff_add", user=ids["mona"], date=self.ahead(1), jobs=["الغدا", "المواعين", "ترتيب الصالة", "الطلبات"])
        jobs = self.state("omar")["dayoff"][0]["jobs"]
        call("yousef", "dayoff_take", id=jobs[1]["id"])
        call("omar", "dayoff_take", id=jobs[0]["id"])

    def entry(self, section, title):
        return next(e["id"] for e in self.state("omar")["entries"][section] if e["title"] == title)


def run(options):
    print("Preparing a made-up family, about 10 seconds...", flush=True)
    with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as folder:
        d = Demo(folder)
        with mock.patch.object(common, "now", lambda: d.clock):
            d.life()
        admin.set_password(d.app, PASSWORD)
        d.app.close()
        print("Admin page: add /admin to the address below. Same password.", flush=True)
        print(f"Sign in as demo_omar (owner), demo_mona, demo_yousef or demo_laila. Password: {PASSWORD}", flush=True)
        try:
            socket.create_server(("127.0.0.1", 8771)).close()
            port = "8771"
        except OSError:  # شباك قديم لسه مفتوح: الجديد يفتح جنبه على عنوان تاني بدل ما يرفض
            port = "0"
        server.main(["--data", folder, "--port", port, *options])


def main():
    if sys.argv[1:2] == ["--run"]:
        return run(sys.argv[2:])
    states = sys.argv[1:2] == ["--states"]
    if len(sys.argv) != 2 + states:
        raise SystemExit(__doc__)
    folder = Path(tempfile.mkdtemp()) if states else Path(sys.argv[1])
    if not states and folder.exists() and any(folder.iterdir()):
        raise SystemExit("الفولدر ده فيه حاجات. اختار فولدر جديد عشان ماكتبش فوق بيانات حد")
    if states:
        accounts.SCRYPT.update(n=16, p=1)  # البيانات دي بتترمي، فمش محتاجة تشفير تقيل
    d = Demo(folder, throwaway=states)
    with mock.patch.object(common, "now", lambda: d.clock):
        d.life()
        if states:
            d.t["new"] = d.call(None, "signup", family="عيلة جديدة", name="نور", username="demo_nour", password=PASSWORD, sections=[])["token"]
            out = {who: d.state(who) for who in d.t}
            out["requests"] = sorted({*family.ACTIONS, *accounts.App.MANAGE, *accounts.App.PUBLIC})
            Path(sys.argv[2]).write_text(json.dumps(out, ensure_ascii=False), "utf-8")
    d.app.close()
    if states:
        for f in folder.iterdir():
            f.unlink() if f.is_file() else [x.unlink() for x in f.iterdir()] and f.rmdir()
        folder.rmdir()
    else:
        print("جاهزة. الحسابات: demo_omar (صاحب العيلة) وdemo_mona (مسؤول) وdemo_yousef وdemo_laila. الباسورد في أول الملف ده.")


if __name__ == "__main__":
    main()
