"""سيرفر النسخة العامة: كذا عيلة، كل واحدة لوحدها.

python server.py          -> على الجهاز ده بس (للتجربة)
wsgi(...)                 -> للاستضافة
"""
import argparse
import gzip
import json
import mimetypes
import os
import socket
import threading
import time
import webbrowser
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qsl

import admin
from accounts import App, digest
from backup import Daily
from common import API, ApiError, unknown
from pages import page

HERE = Path(__file__).resolve().parent
MAX_BODY = 600_000  # صورة 350 ألف بعد ما تتحول لنص


def reply(code, out, accept=""):
    """(رقم الرد، الهيدرز، المحتوى). الكلام العربي بيتضغط لخُمس حجمه، وده فرق كبير على باقة الموبايل."""
    body = json.dumps(out, ensure_ascii=False).encode()
    headers = {"Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store", "X-Content-Type-Options": "nosniff"}
    if len(body) > 800 and "gzip" in accept:
        body = gzip.compress(body, 5)
        headers["Content-Encoding"] = "gzip"
    return code, headers, body


def static(web, path):
    if web:
        f = (web / path.lstrip("/")).resolve()
        if path == "/" or not f.is_file():
            f = web / "index.html"
        if f.resolve().is_relative_to(web) and f.is_file():
            return 200, {"Content-Type": mimetypes.guess_type(f.name)[0] or "application/octet-stream", "Cache-Control": "no-cache"}, f.read_bytes()
    return reply(404, {"error": "مش موجود"})


def broken(where, e):
    """نوع الغلط ومكانه بس. كلام العيلة مايتكتبش في اللوج"""
    tb = e.__traceback__
    while tb.tb_next:
        tb = tb.tb_next
    print("ERROR", where, type(e).__name__, f"{Path(tb.tb_frame.f_code.co_filename).name}:{tb.tb_lineno}", flush=True)
    return 500, {"error": "حصلت مشكلة في السيرفر"}


def respond(app, web, method, target, headers, raw=b"", ip="?"):
    path, _, query = target.partition("?")
    if path == "/admin":
        try:
            return admin.page(app, method, headers, raw, ip, query) or static(web, path)
        except Exception as e:
            return reply(*broken("admin", e))
    if method == "GET" and not path.startswith("/api/"):
        try:
            return page(app, path) or static(web, path)
        except Exception as e:
            return reply(*broken("page", e))  # العنوان نفسه ممكن يكون فيه كود كتاب العيلة
    if app.daily:
        app.daily()
    token = (headers.get("Authorization") or "").removeprefix("Bearer ")
    name = path.removeprefix("/api/")
    try:
        if method == "GET":
            if name == "info":
                out = {"app": "beitna-families", "api": API, "beta": bool(app.beta_code)}
            else:
                with app.lock:
                    out = app.get(token, name, dict(parse_qsl(query)))
                if isinstance(out, bytes):
                    # الصورة مابتتغيرش، فالموبايل يحتفظ بيها
                    return 200, {"Content-Type": "image/jpeg", "Cache-Control": "private, max-age=31536000, immutable",
                                 "X-Content-Type-Options": "nosniff"}, out
        elif method == "POST":
            try:
                d = json.loads(raw or b"{}")
            except (ValueError, RecursionError):
                d = None
            if not isinstance(d, dict):
                raise ApiError("بيانات مش مفهومة")
            if b"\\ud" in raw.lower():
                # إيموجي اتقطع من نصه في الموبايل: من غير التنضيف ده مايتحفظش ومايتبعتش
                d = json.loads(json.dumps(d, ensure_ascii=False).encode("utf-8", "ignore"))
            d.pop("_token", None)
            if name in app.PUBLIC:
                out = getattr(app, name)(d, ip)
            else:
                out = app.act(token, name, {**d, "_token": digest(token)} if name in ("logout", "push_token") else d)
        else:
            raise unknown()
        code = 200
    except ApiError as e:
        code, out = e.code, {"error": str(e)}
    except Exception as e:
        code, out = broken(path, e)
    return reply(code, out, headers.get("Accept-Encoding") or "")


def after(app):
    """شغل بيستنى لحد ما الرد يوصل، عشان اللي داس على الزرار مايستناش Google"""
    try:
        app.wake_up()
    except Exception as e:
        broken("push", e)


class Body(list):
    """رد الاستضافة. close بتتنادى بعد ما الرد كله يتبعت (PEP 3333)، والاستضافة المجانية مفيهاش threads"""

    def __init__(self, body, app=None):
        super().__init__([body])
        self.app = app

    def close(self):
        if self.app:
            after(self.app)


TOO_BIG = reply(413, {"error": "الطلب كبير"})


def handler(app, web):
    class H(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"
        timeout = 60

        def log_message(self, *a):
            pass

        def send(self, code, headers, body):
            self.send_response(code)
            for k, v in headers.items():
                self.send_header(k, v)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self):
            self.send(*respond(app, web, "GET", self.path, self.headers, ip=self.client_address[0]))
            after(app)

        def do_POST(self):
            size = self.headers.get("Content-Length") or "0"
            if not size.isdigit() or int(size) > MAX_BODY:
                self.close_connection = True
                return self.send(*TOO_BIG)
            self.send(*respond(app, web, "POST", self.path, self.headers, self.rfile.read(int(size)), self.client_address[0]))
            after(app)

    return H


def wsgi(make_app, backups=None, zone="Africa/Cairo"):
    # سيرفرات النت بتوقيت جرينتش. من غير السطرين دول اليوم بيبدأ عند العيلة الساعة 2 أو 3 بالليل
    if hasattr(time, "tzset"):  # مش موجودة على ويندوز، وهناك الوقت أصلًا وقت الجهاز
        os.environ["TZ"] = zone
        time.tzset()
    box, lock = [], threading.Lock()

    def application(env, start):
        with lock:
            if not box:
                box.append(make_app())
                box[0].daily = backups and Daily(box[0].folder, backups)
        size = env.get("CONTENT_LENGTH") or "0"
        if not size.isdigit() or int(size) > MAX_BODY:
            code, headers, body = TOO_BIG
        else:
            target = env.get("PATH_INFO", "/") + "?" + env.get("QUERY_STRING", "")
            ip = env.get("HTTP_X_REAL_IP") or env.get("REMOTE_ADDR") or "?"
            asked = {"Authorization": env.get("HTTP_AUTHORIZATION"), "Accept-Encoding": env.get("HTTP_ACCEPT_ENCODING"), "Cookie": env.get("HTTP_COOKIE")}
            code, headers, body = respond(box[0], None, env["REQUEST_METHOD"], target, asked,
                                          env["wsgi.input"].read(int(size)) if int(size) else b"", ip)
        start(f"{code} {HTTPStatus(code).phrase}", [*headers.items(), ("Content-Length", str(len(body)))])
        return Body(body, box[0])

    return application


class Server(ThreadingHTTPServer):
    allow_reuse_address = os.name != "nt"  # على ويندوز دي بتسمح لسيرفرين على نفس البورت، والطلبات بتتوزع عليهم عشوائي


def lan_addresses():
    try:
        return sorted({i[4][0] for i in socket.getaddrinfo(socket.gethostname(), None, socket.AF_INET)} - {"127.0.0.1"})
    except OSError:
        return []


def main(args=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=8770)
    ap.add_argument("--lan", action="store_true", help="يفتح لأي جهاز على نفس الواي فاي")
    ap.add_argument("--data", default=str(HERE / "data"))
    ap.add_argument("--web", default=str(HERE / "web"))
    ap.add_argument("--beta-code")
    ap.add_argument("--backups", help="فولدر النسخة الاحتياطية اليومية")
    ap.add_argument("--open", action="store_true", help="يفتح المتصفح لوحده")
    a = ap.parse_args(args)
    app = App(a.data, a.beta_code)
    app.daily = a.backups and Daily(a.data, a.backups)
    try:
        srv = Server(("0.0.0.0" if a.lan else "127.0.0.1", a.port), handler(app, Path(a.web).resolve()))
    except OSError:
        raise SystemExit(f"Port {a.port} is already in use. Close the other server window and try again.")
    port = srv.server_address[1]  # --port 0 بيختار بورت فاضي
    print(f"Families server: http://127.0.0.1:{port}", flush=True)
    if a.lan:
        for ip in lan_addresses():
            print(f"From a phone on the same Wi-Fi: http://{ip}:{port}", flush=True)
    if a.open:
        webbrowser.open(f"http://127.0.0.1:{port}")
    srv.serve_forever()


if __name__ == "__main__":
    main()
