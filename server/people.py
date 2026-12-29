"""مين مين في العيلة: ماما، بابا، ولد، بنت... ده غير صاحب العيلة والمسؤول.

الصفة بتحدد حاجتين: شاشة كل واحد، ومين يشوف مكان الأولاد ويرد على طلباتهم (ماما وبابا بس).
وبتخلّي الكلام مظبوط: «ليلى خرجت» و«يوسف خرج».
"""
from common import ApiError, choice

RELATIONS = {"mom": "ماما", "dad": "بابا", "son": "ابن", "daughter": "بنت", "grandpa": "جدو", "grandma": "تيتة", "man": "قريب", "woman": "قريبة"}
PARENTS, KIDS, WOMEN = {"mom", "dad"}, {"son", "daughter"}, {"mom", "daughter", "grandma", "woman"}


def relation(d):
    """اختيارية: العيلة ممكن تحددها بعدين"""
    return choice(d, "relation", RELATIONS) if d.get("relation") else None


def say(m, he, she, any=None):
    """any: للي صفته لسه ماتحددتش، جملة تنفع للاتنين"""
    return she if m["relation"] in WOMEN else he if m["relation"] or any is None else any


class People:
    def parents(self, members):
        return [m for m in members if m["relation"] in PARENTS]

    def need_parent(self, u):
        if u["relation"] not in PARENTS:
            raise ApiError("ده لماما وبابا بس", 403)

    def need_kid(self, u, members):
        if u["relation"] not in KIDS:
            raise ApiError("ده للأولاد بس", 403)
        if not self.parents(members):
            raise ApiError("لسه مفيش ماما أو بابا في العيلة على التطبيق")

    def kid(self, members, uid):
        m = next((m for m in members if m["id"] == uid and m["relation"] in KIDS), None)
        if not m:
            raise ApiError("اختار حد من الأولاد", 404)
        return m
