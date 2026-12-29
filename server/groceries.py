"""يفهم جملة زي: جبت 2 كيلو طماطم ب 40 وفرختين ولبن"""
import functools
import re

_DIGITS = str.maketrans("٠١٢٣٤٥٦٧٨٩٫", "0123456789.")

FREEZER = "فراخ فرخه لحمه لحم مفروم كبده سمك جمبري سجق برجر بانيه بسله ملوخيه باميه ايس كريم".split()
FRIDGE = ("طماطم خيار بطاطس بصل ثوم جزر فلفل كوسه بتنجان خس جرجير كرنب قرنبيط سبانخ ليمون "
          "لبن زبادي جبنه بيض زبده قشطه لانشون عصير تفاح موز برتقال عنب فراوله مانجو بطيخ جوافه يوسفي "
          "كزبره بقدونس شبت نعناع").split()
PANTRY = ("رز مكرونه عدس فول فاصوليا لوبيا دقيق سكر ملح شاي قهوه زيت سمنه صلصه تونه عيش "
          "شعريه بهارات كمون خل عسل مربي طحينه بسكويت").split()
KNOWN = set(FREEZER + FRIDGE + PANTRY)

UNITS = {"كيلو": "كيلو", "كجم": "كيلو", "ك": "كيلو", "جرام": "جرام", "جم": "جرام", "لتر": "لتر",
         "علبه": "علبة", "علب": "علبة", "كيس": "كيس", "اكياس": "كيس", "كرتونه": "كرتونة",
         "ازازه": "إزازة", "ازايز": "إزازة", "زجاجه": "إزازة", "طبق": "طبق", "ربطه": "ربطة",
         "رغيف": "رغيف", "ارغفه": "رغيف", "باكو": "باكو", "حبه": "حبة", "حبات": "حبة"}
NUMBERS = {"نص": .5, "نصف": .5, "ربع": .25, "واحد": 1, "واحده": 1, "اتنين": 2, "تلاته": 3, "تلات": 3,
           "اربعه": 4, "اربع": 4, "خمسه": 5, "خمس": 5, "سته": 6, "ست": 6, "سبعه": 7, "سبع": 7,
           "تمانيه": 8, "تمن": 8, "تسعه": 9, "تسع": 9, "عشره": 10, "عشر": 10}
# كلمات المثنى: الكلمة -> (الاسم أو الوحدة، هل هي وحدة)
DUALS = {"فرختين": ("فراخ", False), "كيلوين": ("كيلو", True), "علبتين": ("علبة", True),
         "كيسين": ("كيس", True), "لترين": ("لتر", True), "طبقين": ("طبق", True),
         "ازازتين": ("إزازة", True), "كرتونتين": ("كرتونة", True), "باكوين": ("باكو", True),
         "رغيفين": ("رغيف", True), "ربطتين": ("ربطة", True)}
VERBS = {"جبت", "اشتريت", "جبنا", "اشترينا", "انا", "النهارده", "كمان", "معايا", "عندي", "عندنا"}
CURRENCY = {"جنيه", "ج", "جنيهات"}


def norm(s):
    s = str(s).translate(_DIGITS)
    s = re.sub(r"[\u064b-\u0652\u0640]", "", s)
    s = re.sub("[أإآ]", "ا", s).replace("ة", "ه").replace("ى", "ي")
    return re.sub(r"\s+", " ", s).strip().lower()


@functools.lru_cache(8192)
def key(name):
    """مفتاح المقارنة: 'الفرخة' و'فراخ' حاجة واحدة"""
    words = []
    for w in norm(name).split():
        if w.startswith("ال") and len(w) > 4:
            w = w[2:]
        words.append({"فرخه": "فراخ", "لحم": "لحمه", "ارز": "رز", "طماطمايه": "طماطم",
                      "بيضه": "بيض", "بصله": "بصل"}.get(w, w))
    return " ".join(words)


def place_for(name):
    words = key(name).split()
    for place, names in (("freezer", FREEZER), ("fridge", FRIDGE), ("pantry", PANTRY)):
        # أول كلمة معروفة هي الأهم: "صلصة طماطم" خزين
        if words and words[0] in names:
            return place
    for place, names in (("freezer", FREEZER), ("fridge", FRIDGE), ("pantry", PANTRY)):
        if any(w in names for w in words):
            return place
    return "pantry"


def _starts_item(word):
    w = norm(word)
    return bool(re.match(r"\d", w)) or key(w) in KNOWN or w in UNITS or w in NUMBERS or w in DUALS


def _chunks(text):
    for part in re.split(r"[،,؛;\n+]+", text):
        cur = []
        for w in part.split():
            if w == "و":
                if cur:
                    yield cur
                cur = []
            elif len(w) > 1 and w[0] == "و" and _starts_item(w[1:]):
                # "نص وربع كيلو" نادرة؛ الواو قبل صنف أو رقم بداية صنف جديد
                if cur:
                    yield cur
                cur = [w[1:]]
            else:
                cur.append(w)
        if cur:
            yield cur


def parse(text):
    out = []
    for words in _chunks(str(text).translate(_DIGITS)):
        qty, unit, price, name = None, None, 0.0, []
        i = 0
        while i < len(words):
            w, n = words[i], norm(words[i])
            nxt = norm(words[i + 1]) if i + 1 < len(words) else ""
            m = re.fullmatch(r"ب(\d+(?:\.\d+)?)(?:جنيه|ج)?", n)
            num = re.fullmatch(r"(\d+(?:\.\d+)?)(\D*)", n)
            if m:
                price = float(m[1])
            elif n in ("ب", "بـ") and re.fullmatch(r"\d+(\.\d+)?", nxt):
                price = float(nxt)
                i += 1
            elif n in CURRENCY or (n in VERBS and not name):
                pass
            elif num and qty is None and num[2] in ("", *UNITS):
                qty = float(num[1])
                unit = UNITS.get(num[2], unit)
            elif n in NUMBERS and qty is None:
                qty = NUMBERS[n]
            elif n in DUALS and qty is None:
                qty = 2
                word, is_unit = DUALS[n]
                if is_unit:
                    unit = word
                else:
                    name.append(word)
            elif n in UNITS and unit is None:
                unit = UNITS[n]
            else:
                name.append(w)
            i += 1
        if name:
            nm = " ".join(name)
            out.append({"name": nm, "qty": qty or 1, "unit": unit or "حبة",
                        "place": place_for(nm), "price": price})
    return out
