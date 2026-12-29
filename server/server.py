"""سيرفر النسخة العامة: كذا عيلة، كل واحدة لوحدها.

python server.py          -> على الجهاز ده بس (للتجربة)
wsgi(...)                 -> للاستضافة
"""
import argparse
import json
import mimetypes
import threading
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

from accounts import App, digest
from common import ApiError

HERE = Path(__file__).resolve().parent
JSON = "application/json; charset=utf-8"
MAX_BODY = 200_000


def respond(app, web, method, target, headers, raw=b"", ip="?"):
    path, _, query = target.partition("?")
    token = (headers.get("Authorization") or "").removeprefix("Bearer ")
    if method == "GET" and not path.startswith("/api/"):
        if web:
            f = (web / path.lstrip("/")).resolve()
            if path == "/" or not f.is_file():
                f = web / "index.html"
            if f.resolve().is_relative_to(web) and f.is_file():
                return 200, mimetypes.guess_type(f.name)[0] or "application/octet-stream", f.read_bytes()
        return 404, JSON, json.dumps({"error": "مش موجود"}, ensure_ascii=False).encode()
    name = path.removeprefix("/api/")
    try:
        if method == "GET" and name in ("state", "notifications"):
            with app.lock:
                u = app.user(token)
                if name == "state":
                    code, out = 200, app.state(u)
                else:
                    after = query.removeprefix("after=")
                    code, out = 200, app.notifications(u, int(after) if after.isdigit() else 0)
        elif method == "GET" and name == "info":
            code, out = 200, {"app": "beitna-families", "beta": bool(app.beta_code)}
        elif method == "POST":
            try:
                d = json.loads(raw or b"{}")
            except ValueError:
                d = None
            if not isinstance(d, dict):
                raise ApiError("بيانات مش مفهومة")
            d.pop("_token", None)
            if name in app.PUBLIC:
                code, out = 200, getattr(app, name)(d, ip)
            else:
                if name == "logout":
                    d = {"_token": digest(token)}
                code, out = 200, app.act(token, name, d)
        else:
            raise ApiError("طلب مش معروف", 404)
    except ApiError as e:
        code, out = e.code, {"error": str(e)}
    except Exception as e:
        print("ERROR", path, repr(e), flush=True)
        code, out = 500, {"error": "حصلت مشكلة في السيرفر"}
    return code, JSON, json.dumps(out, ensure_ascii=False).encode()


TOO_BIG = (413, JSON, '{"error": "الطلب كبير"}'.encode())


def handler(app, web):
    class H(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"

        def log_message(self, *a):
            pass

        def reply(self, code, ctype, body):
            self.send_response(code)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self):
            self.reply(*respond(app, web, "GET", self.path, self.headers, ip=self.client_address[0]))

        def do_POST(self):
            n = int(self.headers.get("Content-Length") or 0)
            if n > MAX_BODY:
                self.close_connection = True
                return self.reply(*TOO_BIG)
            self.reply(*respond(app, web, "POST", self.path, self.headers, self.rfile.read(n), self.client_address[0]))

    return H


def wsgi(make_app):
    box, lock = [], threading.Lock()

    def application(env, start):
        with lock:
            if not box:
                box.append(make_app())
        n = int(env.get("CONTENT_LENGTH") or 0)
        if n > MAX_BODY:
            code, ctype, body = TOO_BIG
        else:
            target = env.get("PATH_INFO", "/") + "?" + env.get("QUERY_STRING", "")
            ip = env.get("HTTP_X_REAL_IP") or env.get("REMOTE_ADDR") or "?"
            code, ctype, body = respond(box[0], None, env["REQUEST_METHOD"], target, {"Authorization": env.get("HTTP_AUTHORIZATION")},
                                        env["wsgi.input"].read(n) if n else b"", ip)
        start(f"{code} {HTTPStatus(code).phrase}", [("Content-Type", ctype), ("Content-Length", str(len(body))), ("Cache-Control", "no-store")])
        return [body]

    return application


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=8770)
    ap.add_argument("--data", default=str(HERE / "data"))
    ap.add_argument("--web", default=str(HERE / "web"))
    ap.add_argument("--beta-code")
    a = ap.parse_args()
    srv = ThreadingHTTPServer(("127.0.0.1", a.port), handler(App(a.data, a.beta_code), Path(a.web).resolve()))
    print(f"Families server: http://127.0.0.1:{a.port}", flush=True)
    srv.serve_forever()


if __name__ == "__main__":
    main()
