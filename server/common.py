"""أدوات مشتركة: الأخطاء والتحقق من المدخلات."""
import datetime as dt


class ApiError(Exception):
    def __init__(self, msg, code=400):
        super().__init__(msg)
        self.code = code


def text(d, k, limit=300, required=True):
    v = str(d.get(k) or "").strip()[:limit]
    if required and not v:
        raise ApiError("فيه خانة فاضية")
    return v


def number(d, k, zero=False):
    try:
        v = float(d.get(k))
    except (TypeError, ValueError):
        raise ApiError("اكتب رقم صحيح")
    if not (0 <= v < 1e8) or (v == 0 and not zero):
        raise ApiError("اكتب رقم صحيح")
    return v


def integer(d, k):
    try:
        v = int(d.get(k))
    except (TypeError, ValueError, OverflowError):
        raise ApiError("طلب مش صحيح")
    if abs(v) > 2**53:
        raise ApiError("طلب مش صحيح")
    return v


def date(s):
    try:
        return dt.date.fromisoformat(str(s)).isoformat()
    except ValueError:
        raise ApiError("التاريخ مش صحيح")
