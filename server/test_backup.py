"""النسخة الاحتياطية اللي مااتجربش ترجع مش نسخة احتياطية."""
import base64
import os
import sqlite3
import time
import unittest
import zipfile
from pathlib import Path
from unittest import mock
from wsgiref.util import setup_testing_defaults

import accounts
import backup
import server
from test_accounts import Base
from test_bond import jpeg


class BackupTest(Base):
    real_disk = True  # من غير تعديل طريقة فتح الملفات، عشان نجرب النسخ زي ما هيحصل بجد

    def setUp(self):
        super().setUp()
        self.home = Path(self.dir.name)
        self.out = self.home / "backups"

    def make(self, name="beitna-20270101-000000.zip", **k):
        with mock.patch("backup.time.strftime", return_value=name):
            return backup.make(self.home, self.out, **k)

    def test_everything_comes_back(self):
        tokens = [self.signup(n)["token"] for n in ("omar", "sara")]
        self.call("memory_add", {"text": "البحر", "photo": base64.b64encode(jpeg()).decode()}, tokens[0])
        self.call("post", {"kind": "message", "text": "سر سارة"}, tokens[1])
        before = [self.state(t) for t in tokens]
        file, bad = self.make()  # والسيرفر فاتح الملفات
        self.assertEqual(bad, [])
        self.call("family_delete", {"confirm": "correct horse"}, tokens[0])  # الكارثة
        self.assertEqual(backup.restore(file, self.home / "new"), (2, []))
        self.app.close()
        self.app = accounts.App(self.home / "new")
        self.addCleanup(self.app.close)
        self.assertEqual([self.state(t) for t in tokens], before)
        self.assertEqual(self.app.data(self.app.q("SELECT family f FROM users WHERE username='omar'")[0]["f"]).photo(1), jpeg())

    def test_copy_while_someone_writes(self):
        t = self.signup("omar")["token"]
        self.state(t)
        fam = next(iter(self.app.open.values()))
        with fam.db:
            fam.x("INSERT INTO shopping(name) VALUES('لسه ماخلصتش')")  # كتابة مفتوحة وسطها نسخ
            file, bad = self.make()
        self.assertEqual(bad, [])
        backup.restore(file, self.home / "new")
        copy = next((self.home / "new/families").glob("*.db"))
        db = sqlite3.connect(copy)
        self.addCleanup(db.close)
        self.assertEqual(db.execute("SELECT COUNT(*) FROM shopping").fetchone()[0], 0)

    def test_never_overwrites(self):
        self.signup("omar")
        file, _ = self.make()
        with self.assertRaises(backup.BackupError):
            backup.restore(file, self.home)

    def test_strange_files_refused(self):
        for i, names in enumerate((["../evil.db", "main.db"], ["main.db", "families/../../x.db"], ["other.txt"], ["main.db", "families/ABC.db"])):
            file = self.home / f"bad{i}.zip"
            with zipfile.ZipFile(file, "w") as z:
                for n in names:
                    z.writestr(n, b"")
            with self.assertRaises(backup.BackupError):
                backup.restore(file, self.home / f"out{i}")
            self.assertFalse((self.home / f"out{i}").exists())

    def test_keeps_last_ones_only(self):
        self.signup("omar")
        self.out.mkdir()
        (self.out / "حاجة تانية.txt").write_text("x", "utf-8")
        for i in range(1, 6):
            self.make(f"beitna-2027010{i}-000000.zip", keep=3)
        self.assertEqual(sorted(p.name for p in self.out.glob("*.zip")), [f"beitna-2027010{i}-000000.zip" for i in (3, 4, 5)])
        self.assertTrue((self.out / "حاجة تانية.txt").exists())
        # المساحة خلصت: الأقدم بيتمسح، وآخر نسختين بيفضلوا مهما كان حجمهم
        self.make("beitna-20270106-000000.zip", room=1)
        self.assertEqual([p.name[13:15] for p in backup.copies(self.out)], ["05", "06"])

    def test_cut_in_the_middle_leaves_nothing(self):
        self.signup("omar")
        self.out.mkdir()
        old, new = self.out / ".tmp-old", self.out / ".tmp-running"
        for p in (old, new):
            p.mkdir()
            (p / "copy.db").write_text("بيانات عيلة", "utf-8")
        os.utime(old, (time.time() - 2 * backup.DAY,) * 2)
        self.make()
        self.assertEqual((old.exists(), new.exists()), (False, True))  # التانية ممكن تكون شغالة دلوقتي
        with mock.patch("backup.restore", side_effect=sqlite3.DatabaseError("x")), self.assertRaises(backup.BackupError):
            self.make("beitna-20270102-000000.zip")
        self.assertEqual(sorted(p.name for p in self.out.iterdir()), [".tmp-running", "beitna-20270101-000000.zip"])

    def test_once_a_day_with_the_requests(self):
        token = self.signup("omar")["token"]
        app = server.wsgi(lambda: self.app, backups=self.out)

        def ask():
            env = {}
            setup_testing_defaults(env)
            env.update(PATH_INFO="/api/state", HTTP_AUTHORIZATION="Bearer " + token)
            got = []
            app(env, lambda status, headers: got.append(status[:3]))
            self.assertEqual(got, ["200"])
            return len(backup.copies(self.out))

        self.assertEqual((ask(), ask()), (1, 1))
        backup.copies(self.out)[0].rename(self.out / "beitna-20200101-000000.zip")
        now = time.time()
        for hours, total in ((2, 1), (25, 2), (26, 2)):
            with mock.patch("backup.time.time", return_value=now + hours * 3600):
                self.assertEqual(ask(), total, hours)
            for p in backup.copies(self.out)[1:]:
                os.utime(p, (now + 25 * 3600,) * 2)
        with mock.patch("backup.make", side_effect=OSError("الهارد مليان")), mock.patch("backup.time.time", return_value=now + 90 * 3600):
            self.assertEqual(ask(), 2)  # الطلب بيكمل عادي

    def test_broken_family_is_reported_and_old_copies_stay(self):
        for n in ("omar", "sara"):
            self.state(self.signup(n)["token"])
        self.make("beitna-20270101-000000.zip")
        self.app.close()
        broken = sorted((self.home / "families").glob("*.db"))[0]
        broken.write_bytes(b"x" * 5000)
        file, bad = self.make("beitna-20270102-000000.zip", keep=1)
        self.assertIn(broken.name, bad[0])
        self.assertEqual(len(list(self.out.glob("*.zip"))), 2)
        self.assertEqual(backup.restore(file, self.home / "new")[0], 2)
        self.assertEqual(len(list((self.home / "new/families").glob("*.db"))), 1)
        self.app = accounts.App(self.home)
        self.addCleanup(self.app.close)


if __name__ == "__main__":
    unittest.main()
