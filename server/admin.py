"""صفحة الإدارة: مين سجّل، وإمتى، وآخر يوم فتح فيه التطبيق، وحالة السيرفر.

مابتعرضش رسايل العائلات ولا صورهم ولا مصاريفهم ولا مكان حد. ده مكتوب للناس في privacy.html، فأي إضافة هنا تتكتب هناك الأول.
من غير باسورد إدارة (setup_online.py بيسأل عليه) الصفحة مش موجودة أصلًا.
"""
import datetime as dt
import hmac
import secrets
import time
from html import escape
from urllib.parse import parse_qs

from accounts import digest, hash_pw
from backup import copies
from common import ApiError, days, short, today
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
.wide th { text-align: right; color: #51615b; font-weight: 400; font-size: 14px; }
.wide th, .wide td { padding: 7px 0 7px 14px; border-top: 1px solid #E3E9F0; }
.wide td, .wide td:last-child { text-align: right; font-weight: 400; color: inherit; }
.ltr { direction: ltr; unicode-bidi: isolate; white-space: nowrap; }
input { font: inherit; width: 100%; box-sizing: border-box; padding: 10px 14px; border: 1px solid #9fb0a9; border-radius: 12px; margin: 6px 0 14px; }
.quiet { color: #1F5C49; background: #DCE9E3; }
.wrong { color: #A3262A; font-weight: 700; }
</style>"""


def set_password(app, pw):
    if len(pw) < 12:
        raise ApiError("باسورد الإدارة 12 حرف على الأقل")
    salt = secrets.token_hex(16)
    with app.lock, app.db:
        app.x("DELETE FROM admin")
        app.x("INSERT INTO admin VALUES(?,?)", salt, hash_pw(pw, salt))
    app.admins.clear()


def page(app, method, asked, raw, ip):
    """(رقم الرد، الهيدرز، المحتوى)، أو None لو الصفحة مش متشغّلة"""
    with app.lock:
        key = app.q("SELECT * FROM admin")
    if not key:
        return None
    now, code, wrong = time.time(), 200, ""
    ticket = next((c.split("=", 1)[1] for c in (asked.get("Cookie") or "").split("; ") if c.startswith(COOKIE + "=")), "")
    if method == "POST":
        form = {k: v[0] for k, v in parse_qs(raw.decode("utf-8", "replace")).items()}
        if form.get("do") == "out":
            app.admins.pop(digest(ticket), None)
            return back("", 0)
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
    body = board(app) if not wrong and app.admins.get(digest(ticket), 0) > now else door(wrong)
    return code, headers(form="'self'"), shell("إدارة بيتنا للعائلات", STYLE + body).encode()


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
            f'<tr><td>{escape(u["name"])}</td><td><span class="ltr">{escape(u["username"])}</span></td><td>{RELATIONS.get(u["relation"], "لسه")}</td>'
            f'<td>{ROLES[u["role"]]}</td><td>{day(u["at"])}</td><td>{seen(u["seen"])}</td><td>{"أيوه" if u["push"] else "لأ"}</td></tr>' for u in mine)
        out.append(f'<details class="card"><summary><b>{escape(f["name"])}</b><span class="soft">الأفراد: {len(mine)}</span>'
                   f'<span class="soft">سجّلت {day(f["at"])}</span><span class="soft">آخر فتح: {seen(last)}</span>'
                   f'<span class="soft">{size(space.get(f["id"], 0))}</span></summary><div class="wide"><table>'
                   "<tr><th>الاسم</th><th>اسم المستخدم</th><th>مين في العيلة</th><th>دوره</th><th>سجّل يوم</th><th>آخر فتح</th><th>إشعارات فورية</th></tr>"
                   f"{people}</table></div></details>")
    if not families:
        out.append('<p class="card">لسه مفيش عائلات سجلت.</p>')
    out.append('<p class="soft">رسايل العائلات وصورهم ومصاريفهم ومكان الأولاد مش بيظهروا هنا، وده اللي مكتوب للناس في <a href="/privacy">صفحة الخصوصية</a>.</p>')
    return "".join(out)
