"""الصفحات اللي بتتفتح في المتصفح: الخصوصية، مسح الحساب، وكتاب العيلة.

كتاب العيلة: سنة كاملة في صفحة واحدة تتقري سوا أو تتطبع. المتصفح مابيبعتش رمز الدخول، فاللينك نفسه
فيه كود سري بيشتغل ساعة، وبيفتح الكتاب وصوره بس.
"""
import datetime as dt
import secrets
from html import escape
from pathlib import Path

from common import ApiError, today

HERE = Path(__file__).resolve().parent
FILES = {"/privacy": "privacy.html", "/delete": "delete.html"}
MONTHS = ("يناير", "فبراير", "مارس", "أبريل", "مايو", "يونيو", "يوليو", "أغسطس", "سبتمبر", "أكتوبر", "نوفمبر", "ديسمبر")
COUNTS = {
    "meals": "أكلنا سوا", "plans": "لمّات وخروجات", "calls": "مكالمات لقرايبنا", "quiet": "قعدات من غير موبايلات",
    "answers": "أيام جاوبنا فيها السؤال سوا", "challenge": "تحديات عملناها",
}

STYLE = """
body { margin: 0; background: #EEF2F7; color: #1E2B4A; font: 17px/1.8 "Segoe UI", Tahoma, Roboto, sans-serif; }
main { max-width: 680px; margin: 0 auto; padding: 24px 20px 64px; }
h1 { color: #1F5C49; font-size: 32px; line-height: 1.4; margin: 0; }
h2 { color: #1F5C49; font-size: 23px; margin: 44px 0 10px; break-after: avoid; }
.cover { text-align: center; padding: 40px 0 24px; border-bottom: 3px solid #1F5C49; }
.cover p { margin: 4px 0; color: #51615b; }
.year { font-size: 46px; font-weight: 800; line-height: 1.3; }
.card { background: #fff; border-radius: 18px; padding: 16px; margin: 0 0 14px; break-inside: avoid; }
.card img { display: block; max-width: 100%; max-height: 620px; margin: 0 auto 10px; border-radius: 12px; }
.card p { margin: 0; white-space: pre-line; overflow-wrap: anywhere; }
.warm { background: #FFF1CF; }
.by { color: #51615b; font-size: 14px; }
.q { font-weight: 700; }
table { width: 100%; border-collapse: collapse; }
td { padding: 4px 0; } td:last-child { text-align: left; font-weight: 800; color: #1F5C49; }
button { font: inherit; font-weight: 700; color: #fff; background: #1F5C49; border: 0; border-radius: 24px; padding: 10px 28px; cursor: pointer; }
@page { margin: 14mm; }
@media print { body { background: #fff; font-size: 14px; } main { padding: 0; } .screen { display: none; }
  .card { border: 1px solid #ccd6d2; } .card img { max-height: 110mm; } }
"""

SCRIPT = """
document.getElementById('print').onclick = async function () {
  this.disabled = true;
  this.textContent = 'بنجهّز الصور...';
  await Promise.all([...document.images].map(i => { i.loading = 'eager'; return i.decode().catch(() => {}); }));
  this.disabled = false;
  this.textContent = 'اطبع أو احفظ PDF';
  print();
};
"""


def headers(script="'none'", more="", kind="text/html; charset=utf-8", cache="no-store", form="'none'"):
    return {"Content-Type": kind, "Cache-Control": cache, "X-Content-Type-Options": "nosniff", "Referrer-Policy": "no-referrer",
            "X-Robots-Tag": "noindex",
            "Content-Security-Policy": f"default-src 'none'; style-src 'unsafe-inline'; script-src {script}; {more}"
                                       f"base-uri 'none'; form-action {form}; frame-ancestors 'none'"}


def page(app, path):
    """(رقم الرد، الهيدرز، المحتوى)، أو None لو العنوان ده مش صفحة من هنا"""
    if path in FILES and (HERE / FILES[path]).is_file():
        h = headers("'unsafe-inline'", "connect-src 'self'; ") if path == "/delete" else headers()
        if path == "/privacy":
            del h["X-Robots-Tag"]
        return 200, h, (HERE / FILES[path]).read_bytes()
    if not path.startswith("/book/"):
        return None
    code, _, photo = path.removeprefix("/book/").partition("/")
    try:
        with app.lock:
            fam, family, members, year = app.book(code)
            if photo:
                number = photo.removesuffix(".jpg")
                if not number.isascii() or not number.isdigit() or len(number) > 15:
                    raise ApiError("الصورة مش موجودة", 404)
                return 200, headers(kind="image/jpeg", cache="private, max-age=3600"), fam.photo(int(number))
            nonce = secrets.token_urlsafe(12)
            return 200, headers(f"'nonce-{nonce}'", "img-src 'self'; "), book(fam, family, members, year, code, nonce).encode()
    except ApiError as e:
        return e.code, headers(), shell("كتاب العيلة", f'<div class="cover"><h1>📖</h1><p>{escape(str(e))}</p></div>').encode()


def shell(title, body):
    return (f'<!DOCTYPE html><html lang="ar" dir="rtl"><head><meta charset="UTF-8">'
            f'<meta name="viewport" content="width=device-width, initial-scale=1"><title>{escape(title)}</title>'
            f"<style>{STYLE}</style></head><body><main>{body}</main></body></html>")


def book(fam, family, members, year, code, nonce):
    """كل كلام العيلة بيعدي على escape قبل ما يدخل الصفحة"""
    who = {m["id"]: escape(m["name"]) for m in members}
    name = lambda uid: who.get(uid, "عضو سابق")
    a, b = f"{year}-01-01", f"{year + 1}-01-01"

    def day(iso):
        d = dt.date.fromisoformat(iso)
        return f"{d.day} {MONTHS[d.month - 1]}"

    out = [f'<div class="cover"><p>كتاب</p><h1>{escape(family)}</h1><div class="year">{year}</div>'
           f"<p>{'، '.join(who.values())}</p>"
           '<p class="screen"><button id="print">اطبع أو احفظ PDF</button></p></div>']

    did = {k: sum(d.year == year for d in days) for k, days in fam.together(dt.date(year, 1, 1), members).items()}
    rows = "".join(f"<tr><td>{label}</td><td>{did[k]}</td></tr>" for k, label in COUNTS.items() if did[k])
    if rows:
        out.append(f'<h2>السنة بالأرقام</h2><div class="card"><table>{rows}</table></div>')

    month = None
    for m in fam.q("SELECT * FROM memories WHERE day>=? AND day<? ORDER BY day, id", a, b):
        if m["day"][5:7] != month:
            month = m["day"][5:7]
            out.append(f"<h2>{MONTHS[int(month) - 1]}</h2>")
        img = f'<img loading="lazy" src="/book/{code}/{m["id"]}.jpg" alt="صورة من {name(m["by"])}">' if m["photo"] else ""
        words = f"<p>{escape(m['text'])}</p>" if m["text"] else ""
        out.append(f'<div class="card">{img}{words}<div class="by">{name(m["by"])}، {day(m["day"])}</div></div>')

    said = fam.q("SELECT * FROM (SELECT * FROM thanks WHERE date(at,'unixepoch','localtime')>=? AND date(at,'unixepoch','localtime')<?"
                 " ORDER BY id DESC LIMIT 60) ORDER BY id", a, b)
    if said:
        out.append("<h2>كلام حلو اتقال</h2>")
        out += [f'<div class="card warm"><p>«{escape(t["text"])}»</p><div class="by">{name(t["sender"])} لـ{name(t["target"])}</div></div>' for t in said]

    # يوم النهاردة لأ: إجاباته لسه مقفولة على اللي ماجاوبش
    asked = fam.q("SELECT * FROM (SELECT q.*, (SELECT COUNT(*) FROM answers WHERE day=q.day) n FROM questions q WHERE day>=? AND day<? AND day<?)"
                  " WHERE n>1 ORDER BY n DESC, day DESC LIMIT 20", a, b, today().isoformat())
    if asked:
        out.append("<h2>من أسئلة السنة</h2>")
        for q in sorted(asked, key=lambda q: q["day"]):
            answers = "".join(f'<p><span class="by">{name(x["user"])}:</span> {escape(x["text"])}</p>'
                              for x in fam.q("SELECT user,text FROM answers WHERE day=? ORDER BY at", q["day"]))
            out.append(f'<div class="card"><p class="q">{escape(q["text"])}</p>{answers}</div>')

    letters = fam.q("SELECT * FROM capsules WHERE open_on>=? AND open_on<? AND open_on<=? ORDER BY open_on", a, b, today().isoformat())
    if letters:
        out.append("<h2>رسايل من الماضي اتفتحت</h2>")
        out += [f'<div class="card warm"><p>{escape(c["text"])}</p><div class="by">{name(c["by"])}، اتفتحت {day(c["open_on"])}</div></div>' for c in letters]

    if len(out) == 1:
        out.append('<p class="cover">السنة دي لسه مفيهاش حاجة. ضيفوا ذكرى وارجعوا للكتاب.</p>')
    out.append(f'<script nonce="{nonce}">{SCRIPT}</script>')
    return shell(f"كتاب {family} {year}", "".join(out))
