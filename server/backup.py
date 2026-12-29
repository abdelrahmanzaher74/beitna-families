"""نسخة احتياطية لكل العائلات في ملف واحد، والسيرفر شغال.

السيرفر بيعملها لوحده كل يوم لو اشتغل بـ --backups فولدر. وبالإيد:

python backup.py make    فولدر_البيانات  فولدر_النسخ      -> نسخة جديدة، وبيتأكد إنها بترجع سليمة
python backup.py restore ملف_النسخة.zip  فولدر_جديد       -> يرجّعها، وبعدها: server.py --data فولدر_جديد

بيفضل آخر 14 نسخة بالكتير، والأقدم بيتمسح: عيلة مسحت بياناتها بتختفي من النسخ كمان بعد 14 يوم.
النسخة فيها بيانات العائلات كلها، فمكانها لازم يبقى خاص زي السيرفر نفسه.
"""
import re
import shutil
import sqlite3
import sys
import tempfile
import threading
import time
import zipfile
from contextlib import closing
from pathlib import Path

KEEP = 14
ROOM = 200_000_000  # النسخ كلها ماتعديش ده، عشان الصور ماتملاش الاستضافة
DAY = 86400
NAME = re.compile(r"beitna-\d{8}-\d{6}\.zip")
INSIDE = re.compile(r"main\.db|families/[0-9a-f]{24}\.db")
TEMP = ".tmp-"


class BackupError(Exception):
    pass


def check(path):
    """ملف سليم وبيتفتح، وإلا بيطلع غلط"""
    with closing(sqlite3.connect(path)) as db:
        got = db.execute("PRAGMA integrity_check").fetchone()[0]
    if got != "ok":
        raise sqlite3.DatabaseError(got)


def snapshot(src, dst):
    """صورة ثابتة من الملف حتى لو حد بيكتب فيه دلوقتي"""
    with closing(sqlite3.connect(f"{src.resolve().as_uri()}?mode=ro", uri=True)) as a, closing(sqlite3.connect(dst)) as b:
        a.backup(b)
    check(dst)


def copies(out):
    return sorted(p for p in out.iterdir() if NAME.fullmatch(p.name))


def make(data, out, keep=KEEP, room=ROOM):
    """بترجع (الملف، المشاكل). ملف عيلة تالف مابيوقفش نسخ الباقي، بس بيمنع مسح النسخ القديمة."""
    data, out = Path(data), Path(out)
    if not (data / "main.db").is_file():
        raise BackupError(f"مفيش بيانات في {data}")
    out.mkdir(parents=True, exist_ok=True)
    out.chmod(0o700)
    # بقايا نسخة اتقطعت في النص (النور قطع): فيها بيانات عائلات، فماتفضلش
    for p in out.glob(TEMP + "*"):
        if time.time() - p.stat().st_mtime > DAY:
            shutil.rmtree(p, ignore_errors=True)
    target, bad = out / time.strftime("beitna-%Y%m%d-%H%M%S.zip"), []
    with tempfile.TemporaryDirectory(prefix=TEMP, dir=out) as tmp:
        half, copy = Path(tmp) / "new.zip", Path(tmp) / "copy.db"
        with zipfile.ZipFile(half, "w", zipfile.ZIP_DEFLATED) as z:
            # الحسابات الأول: عيلة اتسجلت في النص ملفها بييجي من غير حساب، ومابيضرش
            for src in (data / "main.db", *sorted((data / "families").glob("*.db"))):
                name = src.relative_to(data).as_posix()
                try:
                    snapshot(src, copy)
                    z.write(copy, name)
                except (sqlite3.Error, OSError) as e:
                    if src.exists():  # لو اختفى يبقى عيلة اتمسحت واحنا بننسخ
                        bad.append(f"{name}: {e}")
                copy.unlink(missing_ok=True)
        try:
            bad += restore(half, Path(tmp) / "try", dry=True)[1]
        except (BackupError, sqlite3.Error, OSError, zipfile.BadZipFile) as e:
            raise BackupError(f"النسخة مارجعتش سليمة، فمااتحفظتش: {e}")
        half.chmod(0o600)
        half.replace(target)
    if not bad:
        used = 0
        for i, p in enumerate(reversed(copies(out))):
            used += p.stat().st_size
            if i >= keep or (i >= 2 and used > room):  # آخر نسختين بيفضلوا مهما كان حجمهم
                p.unlink()
    return target, bad


def restore(file, folder, dry=False):
    """بترجع (عدد العائلات، المشاكل). مابتكتبش أبدًا فوق بيانات موجودة. dry: تجربة، كل ملف بيتمسح بعد ما يتأكد منه."""
    folder = Path(folder)
    if folder.exists() and any(folder.iterdir()):
        raise BackupError(f"{folder} فيه حاجات. اختار فولدر جديد")
    with zipfile.ZipFile(file) as z:
        names = z.namelist()
        if "main.db" not in names or not all(INSIDE.fullmatch(n) for n in names):
            raise BackupError("ده مش ملف نسخة احتياطية")
        (folder / "families").mkdir(parents=True, exist_ok=True)
        for n in names:
            (folder / n).write_bytes(z.read(n))
            check(folder / n)
            if n == "main.db":
                with closing(sqlite3.connect(folder / n)) as db:
                    ids = [r[0] for r in db.execute("SELECT id FROM families")]
            if dry:
                (folder / n).unlink()
    return len(ids), [f"عيلة {i} مالهاش ملف في النسخة" for i in ids if f"families/{i}.db" not in names]


class Daily:
    """بيتنادى مع كل طلب، ومرة في اليوم بس بيعمل نسخة. كده مش محتاجين مواعيد ثابتة، والاستضافة المجانية مفيهاش."""

    def __init__(self, data, out):
        self.data, self.out, self.next, self.lock = Path(data), Path(out), 0, threading.Lock()

    def __call__(self):
        if time.time() < self.next or not self.lock.acquire(blocking=False):
            return
        try:
            self.next = time.time() + 3600  # لو فشلت، نجرب تاني بعد ساعة مش مع كل طلب
            last = max((p.stat().st_mtime for p in copies(self.out)), default=0) if self.out.is_dir() else 0
            if time.time() - last >= DAY:
                for problem in make(self.data, self.out)[1]:
                    print("BACKUP PROBLEM", problem, flush=True)
        except Exception as e:  # النسخ عمره ما يوقّع السيرفر
            print("BACKUP FAILED", type(e).__name__, e, flush=True)
        finally:
            self.lock.release()


def main():
    if len(sys.argv) != 4 or sys.argv[1] not in ("make", "restore"):
        raise SystemExit(__doc__)
    try:
        if sys.argv[1] == "make":
            target, bad = make(sys.argv[2], sys.argv[3])
            print(f"اتعملت واترجعت للتجربة: {target} ({target.stat().st_size / 1e6:.1f} ميجا)")
        else:
            n, bad = restore(sys.argv[2], sys.argv[3])
            print(f"رجعت {n} عيلة في {sys.argv[3]}")
    except (BackupError, sqlite3.Error, OSError, zipfile.BadZipFile) as e:
        raise SystemExit(str(e))
    if bad:
        print("مشاكل:", *bad, sep="\n- ")
        raise SystemExit(1)


if __name__ == "__main__":
    main()
