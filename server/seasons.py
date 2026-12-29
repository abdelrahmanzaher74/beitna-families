"""المناسبات اللي تاريخها بيتحرك كل سنة، محسوبة من غير نت ولا جداول.

الهجري بالحساب، فممكن يفرق يوم عن الرؤية. التطبيق بيكتب جنبه «تقريبًا».
"""
import datetime as dt


def hijri(year, month, day):
    """التاريخ الميلادي ليوم هجري (التقويم الحسابي)"""
    n = (11 * year + 3) // 30 + 354 * year + 30 * month - (month - 1) // 2 + day + 1948440 - 385
    return dt.date.fromordinal(n - 1721425)


def easter(year):
    """عيد القيامة الشرقي"""
    d = (19 * (year % 19) + 15) % 30
    e = (2 * (year % 4) + 4 * (year % 7) - d + 34) % 7
    n = d + e + 114
    return dt.date(year, n // 31, n % 31 + 1) + dt.timedelta(13)  # من اليولياني للميلادي، لحد 2099


# الكود: (الاسم، الإيموجي، تاريخه، كلام التذكير)
_h = lambda month, day: lambda y: [hijri(h, month, day) for h in range((y - 622) * 33 // 32 - 1, (y - 622) * 33 // 32 + 3)]
SEASONS = {
    "ramadan": ("أول رمضان", "🌙", _h(9, 1), "مين هيعزم مين؟ اعملوا لمّة من دلوقتي"),
    "fitr": ("عيد الفطر", "🎉", _h(10, 1), "هتعيّدوا على مين الأول؟"),
    "adha": ("عيد الأضحى", "🐑", _h(12, 10), "رتّبوا الفطار سوا"),
    "mawlid": ("المولد النبوي", "🍬", _h(3, 12), "مين هيجيب الحلاوة؟"),
    "christmas": ("عيد الميلاد المجيد", "🎄", lambda y: [dt.date(y, 1, 7)], "رتّبوا اليوم سوا"),
    "easter": ("عيد القيامة", "✝️", lambda y: [easter(y)], "رتّبوا اليوم سوا"),
    "mother": ("عيد الأم", "💐", lambda y: [dt.date(y, 3, 21)], "فكّروا في حاجة تفرّحها"),
    "spring": ("شم النسيم", "🌷", lambda y: [easter(y) + dt.timedelta(1)], "هتخرجوا فين؟"),
}
MOVING = {"ramadan", "fitr", "adha", "mawlid"}


def season_date(code, start):
    """أول مرة تيجي من يوم start وطالع"""
    return min(d for y in (start.year, start.year + 1) for d in SEASONS[code][2](y) if d >= start)


def ramadan_day(day):
    """رقم اليوم في رمضان، أو صفر"""
    first = season_date("ramadan", day - dt.timedelta(29))
    n = (day - first).days + 1
    return n if 1 <= n <= 30 and day < season_date("fitr", first) else 0
