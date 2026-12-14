"""No remote services, real accounts, or existing project files. Python 3.10+."""
from concurrent.futures import ThreadPoolExecutor
from contextlib import contextmanager
import hashlib
import http.client
import json
import os
from pathlib import Path
import sys
import tempfile
import threading
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Tools" / "ReviewDesk"))
import desk

proof = Path(sys.argv[1])
src1 = (proof / "cut1.animuse").read_bytes()
src2 = (proof / "cut2.animuse").read_bytes()
film = (proof / "fixture.mp4").read_bytes()


@contextmanager
def running(db):
    with desk.Desk(db) as service:
        assert service.server_address[0] == "127.0.0.1"
        worker = threading.Thread(target=service.serve_forever, kwargs={"poll_interval": .05})
        worker.start()
        try:
            yield service.server_port
        finally:
            service.shutdown()
            worker.join()


class Client:
    checks = 0

    def __init__(self, port, key):
        self.port, self.key = port, key

    def call(self, path, expected=200, data=None, headers=None, raw=False):
        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=5)
        args = {"Authorization": "Bearer " + self.key} if self.key else {}
        if isinstance(data, dict):
            data = json.dumps(data, ensure_ascii=False).encode("utf-8")
            args["Content-Type"] = "application/json"
        args.update(headers or {})
        try:
            conn.request("GET" if data is None else "POST", path, body=data, headers=args)
            response = conn.getresponse()
            body = response.read()
            assert response.getheader("Cache-Control") == "no-store"
            assert not response.getheader("Access-Control-Allow-Origin")
            assert not response.getheader("Set-Cookie")
            assert response.getheader("X-Content-Type-Options") == "nosniff"
            assert self.key is None or self.key.encode() not in body
            if expected is None:
                return response.status
            assert response.status == expected, (path, response.status, expected, body[:100])
            Client.checks += 1
            return body if raw else json.loads(body)
        finally:
            conn.close()

    def publish(self, rev, seq, src, clip=b"", status=201):
        return self.call("/api/publish", status, src + clip, {
            "Content-Type": "application/octet-stream", "X-Source-Length": str(len(src)),
            "X-Review-Rev": str(rev), "X-Review-Seq": str(seq)})

    def mutate(self, op, rev, seq, status=201, **extra):
        return self.call("/api/" + op, status, dict(rev=rev, seq=seq, **extra))

    def receipt(self, rev):
        data = self.call(f"/api/rev/{rev}/receipt", raw=True)
        (proof / f"review{rev}.json").write_bytes(data)
        return json.loads(data)


def exercise(db):
    def grant(name, role, space="cut"):
        return desk.change_member(db, space, name, role)
    edit_key = grant("alice", "editor")
    review_key = grant("bob", "reviewer")
    other_key = grant("carol", "reviewer")
    view_key = grant("dave", "viewer")
    outsider_key = grant("alice", "editor", "elsewhere")
    with running(db) as port:
        edit, review, other, view, outsider, anon = [Client(port, key) for key in
            (edit_key, review_key, other_key, view_key, outsider_key, None)]
        assert b"Animuse" in anon.call("/", raw=True)
        assert b"Bearer" in anon.call("/app.js", raw=True)
        assert len(anon.call("/desk.css", raw=True)) > 1000
        anon.call("/api/info", 401)
        anon.call("/api/rev/1/file", 401)
        view.call("/api/info", 403, headers={"Origin":"https://else.invalid"})
        view.call("/api/info", 403, headers={"Host":"other.invalid"})
        view.call("/api/info", 403, headers={"Sec-Fetch-Site":"cross-site"})
        view.call("/api/info?actor=alice", 404)
        view.call("/../desk.py", 404)
        assert edit.call("/api/info")["versions"] == []
        assert review.call("/api/info")["role"] == "reviewer"
        view.publish(0, 0, src1, status=403)
        review.publish(0, 0, src1, status=403)
        edit.publish(0, 0, b'{}', status=400)
        edit.publish(0, 0, b'{"x":1,"x":2}', status=400)
        edit.publish(0, 0, b'{"x":1e309}', status=400)
        edit.publish(0, 0, src1, b"not a clip", status=400)
        edit.call("/api/publish", 413, b"{}", {"Content-Type":"application/octet-stream",
                  "X-Source-Length": "16777217", "X-Review-Rev":"0", "X-Review-Seq":"0"})
        assert edit.publish(0, 0, src1, film) == {"rev":1, "seq":0}
        edit.publish(0, 0, src1, status=409)
        assert view.call("/api/rev/1/file", raw=True) == src1
        assert review.call("/api/rev/1/film", raw=True) == film
        nested = (proof / "nested.animuse").read_bytes()
        obj = json.loads(nested)
        pairs = obj["layerComps"][0]["visibility"]
        assert len(pairs) == 26
        obj["layerComps"][0]["visibility"] = sum([pairs[i:i+2] for i in range(24,-1,-2)], [])
        (proof / "nested-reordered.animuse").write_text(json.dumps(obj), encoding='utf-8')
        separate = Client(port, grant("artist", "editor", "maps"))
        separate.publish(0, 0, nested)
        separate.mutate("comment", 1, 0, frame=1, text="层次")
        (proof / "nested.json").write_bytes(separate.call("/api/rev/1/receipt",raw=True))
        precise = (proof / "rational.animuse").read_bytes()
        publisher = Client(port, grant("maker", "editor", "clock"))
        reviewer = Client(port, grant("viewer", "reviewer", "clock"))
        assert publisher.publish(0, 0, precise) == {"rev":1, "seq":0}
        reviewer.mutate("comment", 1, 0, 400, frame=1001, text="超出")
        reviewer.mutate("comment", 1, 0, frame=1000, text="精确帧")
        receipt = reviewer.call("/api/rev/1/receipt", raw=True)
        report = json.loads(receipt)
        assert report["format"] == "animuse.review.v2" and report["frames"] == 1001
        assert report["rateNumerator"] == 24000 and report["rateDenominator"] == 1001
        (proof / "rational.json").write_bytes(receipt)
        assert reviewer.call("/api/rev/1/file", raw=True) == precise
        assert json.loads(separate.call("/api/rev/1/receipt",raw=True))["format"] == "animuse.review.v1"
        print("PASS HTTP exact clock: rational v2 and legacy v1 remain distinct, inclusive max frame preserved.")

        assert outsider.call("/api/info")["versions"] == []
        outsider.call("/api/rev/1", 404)
        outsider.call("/api/rev/1/film", 404)
        outsider.call("/api/rev/1/file", 404)
        view.mutate("comment", 1, 0, 403, frame=0, text="no")
        view.mutate("decision", 1, 0, 403, choice="approve")
        edit.mutate("decision", 1, 0, 403, choice="approve")
        review.mutate("decision", 1, 0, 409, choice="changes")
        review.mutate("comment", 1, 0, 400, frame=12, text="x", actor="alice")
        for invalid in (-1, 48, 1.5, True):
            review.mutate("comment", 1, 0, 400, frame=invalid, text="no")
        for value in ("", " ", "\n", "a\u202eb", "a" * 513):
            review.mutate("comment", 1, 0, 400, frame=1, text=value)
        review.mutate("comment", 1, 0, frame=47, text="亮度")
        review.mutate("decision", 1, 0, 409, choice="approve")
        edit.mutate("resolve", 1, 1, 403, ref=1)
        other.mutate("resolve", 1, 1, 403, ref=1)
        review.mutate("decision", 1, 1, 409, choice="approve")
        review.mutate("resolve", 1, 1, ref=1)
        review.mutate("resolve", 1, 2, 409, ref=1)
        review.mutate("comment", 1, 2, frame=12, text="右脚着地时滑动")
        review.mutate("decision", 1, 3, choice="changes")
        review.mutate("comment", 1, 4, 409, frame=1, text="forbidden")
        report = view.receipt(1)
        assert report["status"] == "changes" and report["seq"] == 4
        assert report["sha256"] == hashlib.sha256(src1).hexdigest()
        assert report["clipHash"] == hashlib.sha256(film).hexdigest()
        edit.publish(1, 3, src2, status=409)
        edit.publish(1, 4, src2)
        review.call("/api/rev/2/film", 404)
        review.mutate("decision", 1, 4, 409, choice="approve")
        # Reissuing as a reviewer cannot turn an author into an independent signer.
        alice_review = Client(port, grant("alice", "reviewer"))
        edit.call("/api/info", 401)
        alice_review.mutate("decision", 2, 0, 403, choice="approve")
        edit = Client(port, grant("alice", "editor"))
        review.mutate("decision", 2, 0, choice="approve")
        assert view.receipt(2)["status"] == "approve"
        edit.mutate("restore", 2, 1, source=1)
        restored = view.call("/api/rev/3/file", raw=True)
        assert restored == src1 and view.call("/api/rev/3/film", raw=True) == film
        (proof / "restored.animuse").write_bytes(restored)
        restore_report = view.receipt(3)
        assert restore_report["restored"] == 1 and not restore_report["events"] and restore_report["status"] == "pending"
        assert review.call("/api/rev/1") == report
        assert review.call("/api/rev/2/file", raw=True) == src2
        # Two real sockets race using the same stale sequence. Exactly one wins.
        barrier = threading.Barrier(2)
        def vote(client):
            barrier.wait(timeout=3)
            return client.mutate("comment", 3, 0, None, frame=3, text="1")
        with ThreadPoolExecutor(max_workers=2) as pool:
            assert sorted(pool.map(vote, [review, other])) == [201,409]
        assert review.call("/api/rev/3")["seq"] == 1
        desk.change_member(db, "cut", "dave")
        view.call("/api/info", 401)
        with patch.object(desk.time, "time", return_value=desk.time.time() + 48*3600):
            review.call("/api/info", 401)
        assert view_key.encode() not in db.read_bytes()
    with running(db) as port:
        review = Client(port, review_key)
        assert len(review.call("/api/info")["versions"]) == 3
        assert review.call("/api/rev/1") == report
        assert review.call("/api/rev/3")["seq"] == 1
        assert review.call("/api/rev/3/file", raw=True) == src1
        print(f"PASS HTTP: {Client.checks} checked responses + concurrent race (201/409); 3 roles, 3 workspaces, 3 persisted versions, restart")


def browser(db, executable):
    from playwright.sync_api import sync_playwright, expect
    with running(db) as port, sync_playwright() as runner:
        origin = f"http://127.0.0.1:{port}"
        chromium = runner.chromium.launch(executable_path=executable, headless=True,
                                          args=["--disable-background-networking"])
        errors, foreign = [], []
        def session(actor, role):
            context = chromium.new_context(viewport={"width":1280, "height":930}, locale="zh-CN")
            def local_only(route):
                if route.request.url.startswith((origin + "/", "blob:" + origin + "/")):
                    return route.continue_()
                foreign.append(route.request.url)
                route.abort()
            context.route("**/*", local_only)
            page = context.new_page()
            page.set_default_timeout(7000)
            page.on("pageerror", lambda error: errors.append(str(error)))
            page.on("dialog", lambda dialog: dialog.accept())
            page.goto(origin)
            page.fill("#key", desk.change_member(db, "browser", actor, role))
            page.click("#enter")
            expect(page.locator("#room")).to_be_visible()
            assert page.input_value("#key") == ""
            return page
        try:
            editor = session("maker", "editor")
            editor.click("summary")
            editor.set_input_files("#source", proof / "cut1.animuse")
            editor.set_input_files("#clip", proof / "fixture.mp4")
            editor.click("#publish")
            expect(editor.locator("#status")).to_contain_text("v1")
            reviewer = session("director", "reviewer")
            reviewer.click("#play")
            expect(reviewer.locator("video")).to_be_visible()
            reviewer.fill("#frame", "12")
            reviewer.fill("#text", "右脚着地时滑动")
            reviewer.click("#comment")
            expect(reviewer.locator("#count")).to_contain_text("1 待处理")
            reviewer.click(".note button:first-child")
            expect(reviewer.locator("#frame")).to_have_value("12")
            expect(reviewer.locator("#approve")).to_be_disabled()
            reviewer.wait_for_function("""() => {
                const v = document.querySelector('video');
                return v.readyState >= 3 && !v.seeking && Math.abs(v.currentTime - 0.5) < 0.001;
            }""")
            reviewer.click("#locate")
            expect(reviewer.locator("#frame")).to_have_value("12")
            reviewer.screenshot(path=proof / "screen.png", full_page=True)
            reviewer.click("#changes")
            expect(reviewer.locator("#status")).to_contain_text("已退修")
            editor.click("#refresh")
            expect(editor.locator("#status")).to_contain_text("已退修")
            editor.set_input_files("#source", proof / "cut2.animuse")
            editor.click("#publish")
            expect(editor.locator("#status")).to_contain_text("v2")
            reviewer.click("#refresh")
            reviewer.click("#approve")
            expect(reviewer.locator("#status")).to_contain_text("已通过")
            viewer = session("watcher", "viewer")
            expect(viewer.locator("#commentBox")).to_be_hidden()
            expect(viewer.locator("#upload")).to_be_hidden()
            viewer.select_option("#version", "1")
            expect(viewer.locator("#status")).to_contain_text("已退修")
            with viewer.expect_download() as result:
                viewer.click("#receipt")
            received = json.loads(result.value.path().read_bytes())
            assert received["events"][0]["message"] == "右脚着地时滑动"
            assert not foreign and not errors, (foreign,errors)
            print("PASS Chromium: 3 isolated sessions, actual MP4 decode/seek, frame comment → changes → resubmit → approval → historical receipt download")
        finally:
            chromium.close()


if __name__ == "__main__":
    import sqlite3
    with tempfile.TemporaryDirectory() as root:
        legacy = Path(root) / "review.sqlite"
        legacy.touch(mode=0o600)
        with sqlite3.connect(legacy) as conn:
            conn.executescript(desk.SCHEMA.replace("    rate_den INTEGER NOT NULL DEFAULT 1,\n", ""))
            conn.execute("INSERT INTO versions VALUES (?,?,?,?,?,?,?,?,?,?,?,?)",
                ("legacy", 1, "owner", 0, None, "Legacy", 24, 48, src1,
                 hashlib.sha256(src1).hexdigest(), b"", None))
        database = desk.private_store(root)
        with desk.transaction(database) as conn:
            assert desk.record(conn, "legacy", 1)["format"] == "animuse.review.v1"
            assert conn.execute("SELECT rate_den FROM versions WHERE space='legacy'").fetchone()[0] == 1
        exercise(database)
        if os.environ.get("REVIEW_BROWSER"):
            browser(database, os.environ["REVIEW_BROWSER"])
        else:
            print("SKIP browser: use REVIEW_BROWSER=/path/to/chromium with Python Playwright installed")
