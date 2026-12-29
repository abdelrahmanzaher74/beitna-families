"""صفحة الإدارة: مين سجّل، وإمتى، وآخر يوم فتح فيه التطبيق، وحالة السيرفر. ومنها تعديل أي عيلة أو فرد أو مسحه.

أي تعديل بيوصل للعيلة في إشعار باسم «إدارة التطبيق»، عشان مفيش حاجة تتغير في حساب حد من غير ما يعرف.
مابتعرضش رسايل العائلات ولا صورهم ولا مصاريفهم ولا مكان حد. ده مكتوب للناس في privacy.html، فأي إضافة هنا تتكتب هناك الأول.
من غير باسورد إدارة (setup_online.py بيسأل عليه) الصفحة مش موجودة أصلًا.
"""
import datetime as dt
import hmac
import secrets
import sqlite3
import time
from html import escape
from urllib.parse import parse_qs, parse_qsl

from accounts import digest, hash_pw
from backup import copies
from common import ApiError, days, integer, short, text, today
from pages import headers, shell
from people import RELATIONS

COOKIE, HOURS = "beitna_admin", 12
DISK = 512 * 2**20  # مساحة الحساب المجاني، والكود والنسخ الاحتياطية محسوبين منها
ROLES = {"owner": "صاحب العيلة", "admin": "مسؤول", "member": "عضو"}

STYLE = """<style>
main { max-width: 920px; }
.top { display: flex; align-items: center; justify-content: space-between; gap: 12px; margin-bottom: 18px; }
.top h1 { font-size: 26px; }
.tiles { display: grid; grid-template-columns: repeat(auto-fit, minmax(140px, 1fr)); gap: 12px; margin-bottom: 14px; }
.tile { background: #fff; border-radius: 18px; padding: 12px 16px; }
.tile b { display: block; font-size: 32px; line-height: 1.3; }
.tile span, .soft { color: #51615b; font-size: 14px; }
.meter { height: 8px; border-radius: 4px; background: #D5E3DD; overflow: hidden; margin: 4px 0 10px; }
.meter i { display: block; height: 100%; border-radius: 4px; background: #1F5C49; }
summary { cursor: pointer; display: flex; flex-wrap: wrap; align-items: baseline; gap: 2px 14px; }
summary b { font-size: 19px; }
summary::before { content: "◂"; color: #1F5C49; } details[open] summary::before { content: "▾"; }
.wide { overflow-x: auto; margin-top: 10px; }
.wide table { min-width: 640px; font-size: 15px; }
.slim table { min-width: 0; }
.wide th { text-align: right; color: #51615b; font-weight: 400; font-size: 14px; }
.wide th, .wide td { padding: 7px 0 7px 14px; border-top: 1px solid #E3E9F0; }
.wide td, .wide td:last-child { text-align: right; font-weight: 400; color: inherit; }
.ltr { direction: ltr; unicode-bidi: isolate; white-space: nowrap; }
input, select { font: inherit; background: #fff; color: inherit; width: 100%; box-sizing: border-box; padding: 10px 14px; border: 1px solid #9fb0a9; border-radius: 12px; margin: 6px 0 14px; }
.quiet { color: #1F5C49; background: #DCE9E3; }
.wrong { color: #A3262A; font-weight: 700; }
.done { background: #DCE9E3; }
.done b { font-size: 24px; display: block; }
.danger { background: #A3262A; }
.card h2 { margin: 0 0 6px; font-size: 20px; }
.row { display: flex; flex-wrap: wrap; gap: 10px; }
.card .soft { margin-bottom: 10px; }
a { color: #1F5C49; }
</style>"""


def set_password(app, pw):
    if len(pw) < 12:
        raise ApiError("باسورد الإدارة 12 حرف على الأقل")
    salt = secrets.token_hex(16)
    with app.lock, app.db:
        app.x("DELETE FROM admin")
        app.x("INSERT INTO admin VALUES(?,?)", salt, hash_pw(pw, salt))
    app.admins.clear()


def page(app, method, asked, raw, ip, query=""):
    """(رقم الرد، الهيدرز، المحتوى)، أو None لو الصفحة مش متشغّلة"""
    with app.lock:
        key = app.q("SELECT * FROM admin")
    if not key:
        return None
    now, code, wrong, done = time.time(), 200, "", ""
    ticket = next((c.split("=", 1)[1] for c in (asked.get("Cookie") or "").split("; ") if c.startswith(COOKIE + "=")), "")
    inside, where = app.admins.get(digest(ticket), 0) > now, dict(parse_qsl(query))
    form = {k: v[0] for k, v in parse_qs(raw.decode("utf-8", "replace")).items()} if method == "POST" else {}
    if form.get("do") == "out":
        app.admins.pop(digest(ticket), None)
        return back("", 0)
    if "do" in form:
        if not inside:
            code, wrong = 403, "الدخول خلص وقته. اكتب الباسورد تاني"
        else:
            try:
                done, where = change(app, form, stamp(ticket))
            except ApiError as e:
                code, wrong = e.code, str(e)
    elif method == "POST":
        inside = False
        try:
            app.limit.hit("admin:" + ip, 8, 900)
            app.limit.hit("admin", 60, 3600)
            if hmac.compare_digest(hash_pw(form.get("password", "")[:100], key[0]["salt"]), key[0]["pw"]):
                ticket = secrets.token_urlsafe(32)
                app.admins = {**{k: v for k, v in app.admins.items() if v > now}, digest(ticket): now + HOURS * 3600}
                return back(ticket, HOURS * 3600)
            code, wrong = 403, "الباسورد غلط"
        except ApiError as e:
            code, wrong = e.code, str(e)
    if inside:
        try:
            body = view(app, where, stamp(ticket))
        except ApiError as e:  # اتمسح، أو لينك قديم
            code, wrong, body = e.code, wrong or str(e), board(app)
        note = f'<p class="card wrong" role="alert">{escape(wrong)}</p>' if wrong else f'<div class="card done" role="status">{done}</div>' if done else ""
        body = note + body
    else:
        body = door(wrong)
    return code, headers(form="'self'"), shell("إدارة بيتنا للعائلات", STYLE + body).encode()


# ---------- التعديل ----------
def stamp(ticket):
    """بيتحط في كل فورم: صفحة تانية على النت ماتقدرش تبعت الفورم بدالك"""
    return digest("form " + ticket)


def person(app, d):
    r = app.q("SELECT * FROM users WHERE id=?", integer(d, "user"))
    if not r:
        raise ApiError("الحساب ده مش موجود. ممكن يكون اتمسح", 404)
    return r[0]


def house(app, fid):
    r = app.q("SELECT * FROM families WHERE id=?", fid)
    if not r:
        raise ApiError("العيلة دي مش موجودة. ممكن تكون اتمسحت", 404)
    return r[0]


def tell(app, fid, body, only=None):
    fam = app.data(fid)
    with fam.db:
        fam.notify(app.members(fid), 0, only, "إدارة التطبيق", body)


def sure(form, word):
    """المسح مالوش رجوع، فلازم الاسم يتكتب"""
    if " ".join(form.get("sure", "").split()).lower() != " ".join(word.split()).lower():
        raise ApiError(f"ماتمسحش حاجة. عشان تمسح اكتب «{word}» بالظبط")


def change(app, form, key):
    """(كلام يتعرض، الصفحة اللي بعدها). boss: صاحب العيلة، عشان نستخدم نفس القواعد اللي في التطبيق"""
    if not hmac.compare_digest(form.get("key", "").encode(), key.encode()):
        raise ApiError("الصفحة دي قديمة. افتحها من الأول", 403)
    do = form["do"]
    with app.lock, app.db:
        if do in FAMILY:
            f = house(app, form.get("family"))
            return FAMILY[do](app, app.q("SELECT * FROM users WHERE family=? AND role='owner'", f["id"])[0], f, form)
        if do in PERSON:
            t = person(app, form)
            return PERSON[do](app, app.q("SELECT * FROM users WHERE family=? AND role='owner'", t["family"])[0], t, form)
    raise ApiError("طلب مش معروف", 404)


def save(app, boss, t, form):
    name, username, role, rel = text(form, "name", 30), app.username(form), form.get("role"), form.get("relation")
    who, news, done = {"user": t["id"]}, [], []
    if name != t["name"]:
        app.do_rename_me(t, form)
        news.append(f"الاسم «{t['name']}» بقى «{name}»")
    if username != t["username"]:
        try:
            app.x("UPDATE users SET username=? WHERE id=?", username, t["id"])
        except sqlite3.IntegrityError:
            raise ApiError("اسم المستخدم ده محجوز. جرب اسم تاني", 409)
        done.append(f"اسم المستخدم بقى «{username}»")
    if role and role != t["role"]:
        app.do_member_role(boss, {**who, "role": role})
        news.append(f"دور «{name}»: {ROLES[role]}")
    if rel and rel != t["relation"]:
        app.do_member_relation(boss, {**who, "relation": rel})
        news.append(f"صفة «{name}» في العيلة: {RELATIONS[rel]}")
    if done:
        tell(app, t["family"], f"اسم الدخول بتاعك بقى: {username}", t["id"])
    if news:
        tell(app, t["family"], "، و".join(news))
    return escape("اتحفظ. " + "، و".join(news + done) if news + done else "مفيش حاجة اتغيرت"), who


def reset(app, boss, t, form):
    code = app.reset_code(t["id"])
    tell(app, t["family"], f"طلع كود لتغيير باسورد «{t['name']}»")
    return (f'كود الباسورد الجديد: <b class="ltr">{code}</b>من شاشة الدخول: «نسيت الباسورد»، واسم المستخدم '
            f'<span class="ltr">{escape(t["username"])}</span>، والكود ده. بيشتغل يوم واحد، ومش هيظهر هنا تاني.'), {"user": t["id"]}


def kick(app, boss, t, form):
    app.x("DELETE FROM sessions WHERE user=?", t["id"])
    tell(app, t["family"], f"اتعمل خروج لحساب «{t['name']}» من كل الأجهزة")
    return "اتعمل خروج من كل الأجهزة. الدخول تاني بنفس الباسورد.", {"user": t["id"]}


def crown(app, boss, t, form):
    app.do_transfer(boss, {"user": t["id"]})
    tell(app, t["family"], f"دور «{t['name']}»: {ROLES['owner']}")
    return escape(f"العيلة بقت باسم «{t['name']}»، و«{boss['name']}» دوره {ROLES['admin']}"), {"user": t["id"]}


def remove(app, boss, t, form):
    sure(form, t["username"])
    app.do_member_remove(boss, {"user": t["id"]})
    tell(app, t["family"], f"اتمسح حساب «{t['name']}»")
    return escape(f"اتمسح حساب «{t['name']}»"), {"family": t["family"]}


def family_save(app, boss, f, form):
    app.do_family_rename(boss, form)
    name = house(app, f["id"])["name"]
    if name == f["name"]:
        return "مفيش حاجة اتغيرت", {"family": f["id"]}
    tell(app, f["id"], f"اسم العيلة بقى «{name}»")
    return escape(f"اسم العيلة بقى «{name}»"), {"family": f["id"]}


def family_remove(app, boss, f, form):
    sure(form, f["name"])
    app.do_family_delete(boss, {})
    return escape(f"اتمسحت عيلة «{f['name']}» بكل حساباتها وبياناتها"), {}


PERSON = {"save": save, "reset": reset, "kick": kick, "crown": crown, "remove": remove}
FAMILY = {"family_save": family_save, "family_remove": family_remove}


def view(app, where, key):
    with app.lock:
        if where.get("user"):
            t = person(app, where)
            return person_page(house(app, t["family"]), t, key)
        if where.get("family"):
            f = house(app, where["family"])
            return family_page(f, app.members(f["id"]), key)
    return board(app)


def box(key, kind, i, inside):
    """العنوان فيه مين اللي بيتعدل، فلو الصفحة اتحدثت تفضل عليه"""
    return (f'<form method="post" action="/admin?{kind}={i}" class="card"><input type="hidden" name="key" value="{key}">'
            f'<input type="hidden" name="{kind}" value="{i}">{inside}</form>')


def pick(name, options, now):
    return f'<select name="{name}">' + "".join(
        f'<option value="{k}"{" selected" if k == now else ""}>{v}</option>' for k, v in options.items()) + "</select>"


def erase(do, word, about, label):
    return (f'<h2>{label}</h2><p class="soft">{about} مفيش رجوع من الصفحة دي.</p>'
            f'<label>اكتب <bdi><b>{escape(word)}</b></bdi> للتأكيد<input name="sure" autocomplete="off" required></label>'
            f'<button name="do" value="{do}" class="danger">{label}</button>')


def person_page(f, t, key):
    owner = t["role"] == "owner"
    role = (f'<p class="soft">الدور: {ROLES["owner"]}. عشان تغيّره، افتح حساب تاني من العيلة وانقلها ليه.</p>' if owner else
            f'<label>دوره{pick("role", {k: ROLES[k] for k in ("member", "admin")}, t["role"])}</label>')
    rel = pick("relation", ({} if t["relation"] else {"": "لسه"}) | RELATIONS, t["relation"] or "")
    out = [f'<p><a href="/admin">كل العائلات</a> ◂ <a href="/admin?family={f["id"]}">{escape(f["name"])}</a></p>'
           f'<div class="top"><h1>{escape(t["name"])}</h1></div><p class="soft">يوم التسجيل: {day(t["at"])}، وآخر فتح: {seen(t["seen"])}</p>',
           box(key, "user", t["id"],
                f'<h2>البيانات</h2><label>الاسم<input name="name" value="{escape(t["name"])}" maxlength="30" required></label>'
                f'<label>اسم المستخدم<input name="username" value="{escape(t["username"])}" dir="ltr" maxlength="20" autocomplete="off" required></label>'
                f'<label>مين في العيلة{rel}</label><p class="soft">ماما وبابا بيشوفوا مكان الأولاد اللي مشغّلينه، والأولاد بيوصلهم إشعار لو حد جديد بقى يشوفهم.</p>'
                f'{role}<button name="do" value="save">احفظ</button>'),
           box(key, "user", t["id"],
                '<h2>الدخول</h2><p class="soft">الكود بيفتح الحساب، فطلّعه لما صاحبه يطلبه بس.</p><div class="row">'
                '<button name="do" value="reset" class="quiet">كود باسورد جديد</button>'
                '<button name="do" value="kick" class="quiet">خروج من كل الأجهزة</button></div>')]
    if owner:
        out.append('<p class="card">الحساب ده صاحب العيلة، فماينفعش يتمسح لوحده. انقل العيلة لحساب تاني الأول، '
                   f'أو <a href="/admin?family={f["id"]}">امسح العيلة كلها</a>.</p>')
    else:
        out.append(box(key, "user", t["id"], f'<h2>صاحب العيلة</h2><p class="soft">صاحب العيلة الحالي هيبقى {ROLES["admin"]}.</p>'
                                              '<button name="do" value="crown" class="quiet">انقل العيلة للحساب ده</button>'))
        out.append(box(key, "user", t["id"], erase(
            "remove", t["username"], "بيتمسح الحساب وإجاباته واختياراته ومصاريفه الشخصية. اللي اتشارك مع العيلة بيفضل عندهم.", "امسح الحساب")))
    return "".join(out)


def family_page(f, members, key):
    people = "".join(f'<tr><td><a href="/admin?user={m["id"]}">{escape(m["name"])}</a></td><td><span class="ltr">{escape(m["username"])}</span></td>'
                     f'<td>{RELATIONS.get(m["relation"], "لسه")}</td><td>{ROLES[m["role"]]}</td></tr>' for m in members)
    return (f'<p><a href="/admin">كل العائلات</a></p><div class="top"><h1>{escape(f["name"])}</h1></div>'
            + box(key, "family", f["id"], f'<h2>البيانات</h2><label>اسم العيلة<input name="name" value="{escape(f["name"])}" maxlength="40" required></label>'
                                           '<button name="do" value="family_save">احفظ</button>')
            + f'<div class="card"><h2>الأفراد</h2><p class="soft">دوس على الاسم عشان تعدّله أو تمسحه.</p><div class="wide slim"><table>{people}</table></div></div>'
            + box(key, "family", f["id"], erase("family_remove", f["name"], f"بتتمسح العيلة وكل حساباتها ({len(members)}) ورسايلها وصورها. "
                                                 "النسخ الاحتياطية بتفضل فيها لحد 14 يوم.", "امسح العيلة كلها")))


def back(ticket, seconds):
    """الدخول والخروج بيرجّعوا لنفس العنوان، فتحديث الصفحة مايبعتش الباسورد تاني"""
    return 303, {**headers(), "Location": "/admin",
                 "Set-Cookie": f"{COOKIE}={ticket}; Max-Age={seconds}; Path=/admin; HttpOnly; Secure; SameSite=Strict"}, b""


def door(wrong):
    return (f'<h1>إدارة بيتنا للعائلات</h1><form method="post" action="/admin" class="card" style="margin-top:18px">'
            f'<label>باسورد الإدارة<input type="password" name="password" autocomplete="current-password" required autofocus></label>'
            f'<p class="wrong" role="alert">{escape(wrong)}</p><button>دخول</button></form>')


def size(n):
    return f"{round(n / 2**20, 1):g} ميجا"


def day(at):
    return short(dt.date.fromtimestamp(at))


def seen(iso):
    if not iso:
        return "لسه"
    n = (today() - dt.date.fromisoformat(iso)).days
    return "النهاردة" if n <= 0 else "امبارح" if n == 1 else f"من {days(n)}"


def board(app):
    with app.lock:
        families = app.q("SELECT * FROM families ORDER BY at DESC, rowid DESC")
        users = app.q("SELECT id,family,name,username,role,relation,at,seen,"
                      "EXISTS(SELECT 1 FROM sessions WHERE user=users.id AND push IS NOT NULL) push FROM users ORDER BY id")
    space = {f.stem: f.stat().st_size for f in (app.folder / "families").glob("*.db")}
    saved = copies(app.daily.out) if app.daily and app.daily.out.is_dir() else []
    used = (app.folder / "main.db").stat().st_size + sum(space.values()) + sum(p.stat().st_size for p in saved)
    week = (today() - dt.timedelta(6)).isoformat()
    fresh = sum(dt.date.fromtimestamp(f["at"]).isoformat() >= week for f in families)
    tiles = "".join(f'<div class="tile"><span>{label}</span><b>{n}</b></div>' for label, n in (
        ("العائلات", len(families)), ("عائلات جديدة آخر 7 أيام", fresh), ("الأفراد", len(users)),
        ("فتحوه النهاردة", sum(u["seen"] == today().isoformat() for u in users)),
        ("فتحوه آخر 7 أيام", sum((u["seen"] or "") >= week for u in users))))

    push = "لسه مش متركبة" if not app.push else app.push.trouble or "شغالة"
    rows = "".join(f"<tr><td>{a}</td><td>{b}</td></tr>" for a, b in (
        ("آخر نسخة احتياطية", day(saved[-1].stat().st_mtime) if saved else "لسه"),
        ("الإشعارات الفورية", escape(push)),
        ("عيلة جديدة", f'بكود التجربة: <span class="ltr">{escape(app.beta_code)}</span>' if app.beta_code else "مفتوحة للكل")))
    out = ['<div class="top"><h1>إدارة بيتنا للعائلات</h1><form method="post" action="/admin"><button name="do" value="out" class="quiet">خروج</button></form></div>'
           f'<div class="tiles">{tiles}</div>'
           f'<div class="card"><span>المساحة: {size(used)} من {size(DISK)}</span><div class="meter"><i style="width:{min(100, used * 100 / DISK):.1f}%"></i></div>'
           f"<table>{rows}</table></div>", "<h2>العائلات</h2>"]
    for f in families:
        mine = [u for u in users if u["family"] == f["id"]]
        last = max((u["seen"] or "" for u in mine), default="")
        people = "".join(
            f'<tr><td><a href="/admin?user={u["id"]}">{escape(u["name"])}</a></td><td><span class="ltr">{escape(u["username"])}</span></td><td>{RELATIONS.get(u["relation"], "لسه")}</td>'
            f'<td>{ROLES[u["role"]]}</td><td>{day(u["at"])}</td><td>{seen(u["seen"])}</td><td>{"أيوه" if u["push"] else "لأ"}</td></tr>' for u in mine)
        out.append(f'<details class="card"><summary><b>{escape(f["name"])}</b><span class="soft">الأفراد: {len(mine)}</span>'
                   f'<span class="soft">سجّلت {day(f["at"])}</span><span class="soft">آخر فتح: {seen(last)}</span>'
                   f'<span class="soft">{size(space.get(f["id"], 0))}</span></summary><div class="wide"><table>'
                   "<tr><th>الاسم</th><th>اسم المستخدم</th><th>مين في العيلة</th><th>دوره</th><th>سجّل يوم</th><th>آخر فتح</th><th>إشعارات فورية</th></tr>"
                   f'{people}</table></div><p class="soft">دوس على اسم الفرد عشان تعدّله أو تمسحه، أو <a href="/admin?family={f["id"]}">عدّل العيلة أو امسحها</a>.</p></details>')
    if not families:
        out.append('<p class="card">لسه مفيش عائلات سجلت.</p>')
    out.append('<p class="soft">رسايل العائلات وصورهم ومصاريفهم ومكان الأولاد مش بيظهروا هنا، وده اللي مكتوب للناس في <a href="/privacy">صفحة الخصوصية</a>.</p>')
    return "".join(out)
