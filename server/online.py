"""النسخة اللي على الاستضافة (PythonAnywhere). الخطوات في docs/HOSTING.md

python online.py pack families-online.zip   -> على اللابتوب: ملف الرفع
python3 online.py setup                     -> على الاستضافة: مرة واحدة، ولو اتشغل تاني مابيمسحش حاجة
python3 online.py password                  -> على الاستضافة: باسورد إدارة جديد
"""
import getpass
import json
import sys
import tempfile
import zipfile
from pathlib import Path

from accounts import App, new_code
from admin import set_password
from common import ApiError
from push import Push
from server import respond, wsgi

HERE = Path(__file__).resolve().parent
HOME = HERE.parent
DATA, BACKUPS = HOME / "families-data", HOME / "families-backups"
BETA, KEY = "beta-code.txt", "firebase-key.json"
NOT_NEEDED = {"demo.py", "run_tests.py"}
WSGI = """import sys
sys.path.insert(0, {here!r})
from online import application
"""


def make():
    beta, key = DATA / BETA, DATA / KEY
    app = App(DATA, beta.read_text().strip() if beta.is_file() else None)
    if key.is_file():
        try:
            app.push = Push(key)
        except Exception as e:  # الموقع يشتغل من غيرها، والموبايلات بتسأل كل ربع ساعة
            print("PUSH OFF", type(e).__name__, flush=True)
    return app


application = wsgi(make, BACKUPS)  # make بتشتغل مع أول طلب بس


def pack(target):
    files = [f for f in sorted((*HERE.glob("*.py"), *HERE.glob("*.html"))) if f.name not in NOT_NEEDED and not f.name.startswith("test_")]
    with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED) as z:
        for f in files:
            z.write(f, f"families/{f.name}")
    print(f"{target}: {len(files)} files")


def try_it():
    """عيلة وهمية في فولدر مؤقت: لو نسخة Python هنا ناقصها حاجة نعرف دلوقتي، مش أول عيلة تدخل"""
    with tempfile.TemporaryDirectory() as tmp:
        app = App(tmp)
        try:
            who = {"family": "x", "name": "x", "username": "try", "password": "just a try", "relation": "mom"}
            token = json.loads(respond(app, None, "POST", "/api/signup", {}, json.dumps(who).encode())[2])["token"]
            assert respond(app, None, "GET", "/api/state", {"Authorization": f"Bearer {token}"})[0] == 200
        finally:
            app.close()


def choose_password(app, ask):
    while True:
        pw = ask("Choose a password for the /admin page (12+ characters, it stays hidden while you type): ")
        if pw != ask("Type it again: "):
            print("The two passwords are different. Try again.")
            continue
        try:
            return set_password(app, pw)
        except ApiError:
            print("Too short: 12 characters or more.")


def password(ask=getpass.getpass):
    if not (DATA / "main.db").is_file():
        sys.exit("Run setup first.")
    app = App(DATA)
    choose_password(app, ask)
    app.close()
    print("Done. Press Reload in the Web tab, so anyone signed in to /admin has to sign in again.")


def setup(www=Path("/var/www"), ask=getpass.getpass):
    sites = sorted(www.glob("*_wsgi.py"))
    if len(sites) != 1:
        sys.exit("Create the web app first (Web tab > Add a new web app > Manual configuration), then run this again.")
    try_it()
    DATA.mkdir(mode=0o700, exist_ok=True)
    beta, key = DATA / BETA, DATA / KEY
    fresh = not (DATA / "main.db").exists()
    if fresh and not beta.exists():  # لو اتشال بعدين عن قصد عشان التسجيل يتفتح للكل، مايرجعش لوحده
        beta.write_text(new_code(3))
    for sent in sorted(HOME.glob("*firebase-adminsdk*.json"), key=lambda f: f.stat().st_mtime):
        sent.replace(key)
        key.chmod(0o600)
    app = App(DATA)
    try:
        if not app.q("SELECT 1 FROM admin"):
            choose_password(app, ask)
    finally:
        app.close()
    sites[0].write_text(WSGI.format(here=str(HERE)))
    print("\nInvite code for new families:", beta.read_text().strip() if beta.exists() else "none, sign-up is open to everyone")
    if key.is_file():
        try:
            Push(key).login()
            print("Instant notifications: ready")
        except Exception as e:
            print("Instant notifications: NOT working:", type(e).__name__, e)
    else:
        print("Instant notifications: no Firebase key yet")
    print("\nNow press Reload in the Web tab.")


if __name__ == "__main__":
    if sys.argv[1:2] == ["pack"] and len(sys.argv) == 3:
        pack(sys.argv[2])
    elif sys.argv[1:] in (["setup"], ["password"]):
        globals()[sys.argv[1]]()
    else:
        sys.exit(__doc__)
