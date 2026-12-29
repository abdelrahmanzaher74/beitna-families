"""أدوات مشتركة: الأخطاء والوقت والتحقق من المدخلات."""
import calendar
import datetime as dt

DAY = 86400

# رقم الاتفاق بين التطبيق والسيرفر. زوّده هنا وفي serverNeeds في store.dart مع كل طلب أو بيان جديد التطبيق محتاجه،
# عشان لو السيرفر أقدم من التطبيق، التطبيق يقول كده بدل ما الزراير ترفض من غير سبب مفهوم
API = 3


class ApiError(Exception):
    def __init__(self, msg, code=400):
        super().__init__(msg)
        self.code = code


def unknown():
    """طلب مش عندنا. لو التطبيق أحدث من السيرفر بيكتب هو السبب، فالكلام ده لتطبيق أقدم من السيرفر"""
    return ApiError("نسخة التطبيق عندك قديمة. نزّل آخر نسخة وجرّب تاني", 404)


# ---------- الوقت: كله بيعدي من now() عشان الاختبارات تقدر تتحكم فيه ----------
def now():
    return dt.datetime.now()


def today():
    return now().date()


def ts():
    return int(now().timestamp())


def midnight(d):
    return int(dt.datetime.combine(d, dt.time()).timestamp())


def short(d):
    return f"{d.day}/{d.month}/{d.year}"


def clock(t):
    d = dt.datetime.fromtimestamp(t)
    return f"{d.hour % 12 or 12}:{d.minute:02d} {'ص' if d.hour < 12 else 'م'}"


def days(n):
    """«يومين»، «3 أيام»، «11 يوم»"""
    return {1: "يوم", 2: "يومين"}.get(n) or f"{n} {'أيام' if n <= 10 else 'يوم'}"


def week_start(d):
    """الأسبوع بيبدأ السبت"""
    return d - dt.timedelta((d.weekday() - 5) % 7)


def day_in(year, month, day):
    """31 في شهر 30 يوم يبقى آخر يوم، و29 فبراير كذلك"""
    return dt.date(year, month, min(day, calendar.monthrange(year, month)[1]))


def advance(due, every, anchor=None):
    """الميعاد اللي بعده. 30 يعني نفس اليوم من الشهر الجاي، و365 نفس اليوم من السنة الجاية.

    anchor هو اليوم الأصلي: اشتراك يوم 31 يرجع 31 بعد فبراير، مش يفضل 28.
    """
    if every == 30:
        return day_in(due.year + due.month // 12, due.month % 12 + 1, anchor or due.day)
    if every == 365:
        return day_in(due.year + 1, due.month, anchor or due.day)
    return due + dt.timedelta(every)


# ---------- المدخلات ----------
def text(d, k, limit=300, required=True):
    v = str(d.get(k) or "").strip()[:limit]
    if required and not v:
        raise ApiError("فيه خانة فاضية")
    return v


def number(d, k, zero=False):
    try:
        v = float(d.get(k))
    except (TypeError, ValueError, OverflowError):
        raise ApiError("اكتب رقم صحيح")
    if not (0 <= v < 1e8) or (v == 0 and not zero):
        raise ApiError("اكتب رقم صحيح")
    return v


def integer(d, k, low=-2**53, high=2**53):
    try:
        v = int(d.get(k))
    except (TypeError, ValueError, OverflowError):
        raise ApiError("طلب مش صحيح")
    if not low <= v <= high:
        raise ApiError("رقم برا الحدود")
    return v


def date(s):
    try:
        v = dt.date.fromisoformat(str(s))
    except ValueError:
        raise ApiError("التاريخ مش صحيح")
    if not 1900 <= v.year <= 2100:
        raise ApiError("التاريخ مش صحيح")
    return v.isoformat()


def choice(d, k, options):
    v = d.get(k)
    if not isinstance(v, str) or v not in options:
        raise ApiError("اختيار مش معروف")
    return v
