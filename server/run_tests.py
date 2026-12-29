"""بيشغّل كل كلاس اختبار في برنامج لوحده وكلهم مع بعض، فالنتيجة تطلع أسرع.

python run_tests.py            -> كل الاختبارات
python run_tests.py accounts   -> ملف واحد
"""
import concurrent.futures
import os
import re
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent


def run(name):
    t = time.time()
    p = subprocess.run([sys.executable, "-X", "utf8", "-W", "ignore", "-m", "unittest", name], cwd=HERE,
                       capture_output=True, text=True, encoding="utf-8", errors="replace")
    n = re.search(r"Ran (\d+) test", p.stderr)
    return name, p.returncode, int(n[1]) if n else 0, time.time() - t, p.stdout + p.stderr


def main():
    want = sys.argv[1:]
    names = []
    for f in sorted(HERE.glob("test_*.py")):
        if not want or f.stem.removeprefix("test_") in want:
            names += [f"{f.stem}.{c}" for c in re.findall(r"^class (\w*Test)\(", f.read_text(encoding="utf-8"), re.M)]
    total = bad = 0
    with concurrent.futures.ThreadPoolExecutor(min(4, os.cpu_count() or 2)) as ex:
        for name, code, n, secs, out in ex.map(run, names):
            total += n
            bad += code != 0 or n == 0
            print(f"{'ok  ' if code == 0 and n else 'FAIL'} {name}: {n} tests, {secs:.1f}s")
            if code or not n:
                print(out)
    print(f"{total} tests, {'ALL OK' if not bad else str(bad) + ' groups failed'}")
    sys.exit(bool(bad))


if __name__ == "__main__":
    main()
