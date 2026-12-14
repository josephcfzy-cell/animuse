#!/usr/bin/env python3
"""Animuse Review Desk. Explicit host operation only. No outbound traffic.
One workspace = one versioned shot; each bearer grants one role in that workspace.
This desk only listens on loopback. It is not an Internet deployment template.
"""
from __future__ import annotations

import argparse
import contextlib
import hashlib
import json
import math
import os
from pathlib import Path
import re
import secrets
import sqlite3
import stat
import threading
import time
import unicodedata
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

MIB = 1 << 20
MAX_SOURCE = 16 * MIB
MAX_CLIP = 32 * MIB
MAX_STORAGE = 512 * MIB
MAX_COMMENTS = 256
MAX_REVISIONS = 2048
ROLES = ("editor", "reviewer", "viewer")
NAME = re.compile(r"[a-z][a-z0-9_-]{0,31}")
TOKEN = re.compile(r"Bearer ([a-zA-Z0-9_-]{43})")
STATIC = {
    "/": ("index.html", "text/html; charset=utf-8"),
    "/app.js": ("app.js", "text/javascript; charset=utf-8"),
    "/desk.css": ("desk.css", "text/css; charset=utf-8"),
}
SCHEMA = """
CREATE TABLE IF NOT EXISTS members(
    space TEXT NOT NULL, actor TEXT NOT NULL, role TEXT NOT NULL,
    digest TEXT UNIQUE NOT NULL, expires INTEGER NOT NULL,
    PRIMARY KEY (space, actor)
);
CREATE TABLE IF NOT EXISTS versions(
    space TEXT NOT NULL, rev INTEGER NOT NULL, actor TEXT NOT NULL, created INTEGER NOT NULL,
    restored INTEGER, title TEXT NOT NULL, fps INTEGER NOT NULL, frames INTEGER NOT NULL,
    source BLOB NOT NULL, sha256 TEXT NOT NULL, clip BLOB NOT NULL, clip_hash TEXT,
    rate_den INTEGER NOT NULL DEFAULT 1,
    PRIMARY KEY(space,rev)
);
CREATE TABLE IF NOT EXISTS events(
    space TEXT NOT NULL, rev INTEGER NOT NULL, seq INTEGER NOT NULL,
    actor TEXT NOT NULL, created INTEGER NOT NULL, kind TEXT NOT NULL,
    frame INTEGER, message TEXT, ref INTEGER, PRIMARY KEY(space, rev, seq),
    FOREIGN KEY(space,rev) REFERENCES versions(space,rev)
);
"""


class Problem(Exception):
    def __init__(self, status: int, reason: str):
        self.status, self.reason = status, reason
        super().__init__(reason)


def require(condition, reason="无效请求", status=400):
    if not condition:
        raise Problem(status, reason)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def valid_text(value):
    require(type(value) is str)
    require(not any(unicodedata.category(c) in {"Cc", "Cs", "Zl", "Zp"} or
                    ord(c) in {0x061C, 0x200E, 0x200F} or 0x202A <= ord(c) <= 0x202E or
                    0x2066 <= ord(c) <= 0x2069 for c in value), "请使用单行文本，不能含控制字符")
    result = value.strip()
    require(1 <= len(result.encode("utf-8")) <= 512, "文字长度应为 1–512 字节")
    return result


def parse_object(data):
    def unique(items):
        obj = dict(items)
        require(len(obj) == len(items), "不允许重名字段")
        return obj

    def number(raw):
        value = float(raw)
        require(math.isfinite(value))
        return value

    try:
        result = json.loads(data.decode("utf-8"), object_pairs_hook=unique,
                            parse_constant=number, parse_float=number)
    except (ValueError, RecursionError, OverflowError):
        raise Problem(400, "请提供 UTF-8 JSON 对象") from None
    require(type(result) is dict)
    return result


def source_info(data, clip):
    """Bounded metadata inspection only. No rendering, unpacking, or path access."""
    require(0 < len(data) <= MAX_SOURCE and len(clip) <= MAX_CLIP, "文件超出限制", 413)
    p = parse_object(data)
    require(type(p.get("version")) is int and p["version"] in (1, 2) and
            all(type(p.get(k)) is list for k in ("layers", "bones", "assets")) and
            all(type(p.get(k)) in (float, int) and 0 < p[k] <= 2**31 - 1
                for k in ("canvasWidth", "canvasHeight")), "只接收单文件 .animuse v1 或 v2")
    fps, duration = p.get("fps"), p.get("duration")
    require(type(fps) is int and 1 <= fps <= 240 and
            type(duration) in (int, float) and 0 < duration <= 86400, "帧率或时长超出范围")
    require(not clip or (len(clip) >= 16 and clip[4:8] == b"ftyp"), "预览片须为 MP4")
    denom = p.get("frameRateDenominator")
    if p["version"] == 2:
        require(type(denom) is int and denom == 1001 and fps in (24, 30, 60), "无效分数帧率")
        frames = max(1, math.ceil((fps * 1000 / denom) * duration - 1e-6))
    else:
        require(denom is None, "整数工程不能带分数时钟")
        denom = 1
        # Swift Double.rounded() rounds positive half ties away from zero.
        value = fps * duration
        frames = max(1, math.floor(value) + int(value - math.floor(value) >= .5))
    return valid_text(p.get("name")), fps, frames, sha(data), sha(clip) if clip else None, denom


def private_store(root):
    """Create a *private* directory. Never chmod a pre-existing shared path."""
    root = Path(root)
    root.mkdir(mode=0o700, parents=True, exist_ok=True)
    st = root.lstat()
    require(stat.S_ISDIR(st.st_mode) and st.st_uid == os.getuid() and
            not st.st_mode & 0o077, "审片库应是当前用户独占的 0700 目录")
    db = root / "review.sqlite"
    fd = os.open(db, os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW, 0o600)
    try:
        st = os.fstat(fd)
        require(stat.S_ISREG(st.st_mode) and st.st_uid == os.getuid() and
                not st.st_mode & 0o077 and st.st_nlink == 1, "审片库存储不安全")
    finally:
        os.close(fd)
    with contextlib.closing(sqlite3.connect(db)) as conn:
        conn.executescript(SCHEMA)
        with conn:
            conn.execute("BEGIN IMMEDIATE")
            columns = {row[1] for row in conn.execute("PRAGMA table_info(versions)")}
            if "rate_den" not in columns:
                conn.execute("ALTER TABLE versions ADD COLUMN rate_den INTEGER NOT NULL DEFAULT 1")
    return db


@contextlib.contextmanager
def transaction(db, write=False):
    with contextlib.closing(sqlite3.connect(db, timeout=4)) as c:
        c.row_factory = sqlite3.Row
        c.execute("PRAGMA foreign_keys = ON")
        with c:
            c.execute("BEGIN IMMEDIATE" if write else "BEGIN")
            yield c


def change_member(db, space, actor, role=None, hours=12):
    require(NAME.fullmatch(space) and NAME.fullmatch(actor), "标识请用小写字母开头，限 32 个小写字母、数字、_ 或 -")
    with transaction(db, True) as c:
        if role is None:
            c.execute("DELETE FROM members WHERE space=? AND actor=?", (space, actor))
            return None
        require(role in ROLES and type(hours) is int and 1 <= hours <= 168, "成员角色或有效期无效")
        key = secrets.token_urlsafe(32)
        # A reissue immediately revokes all previous keys for this principal.
        c.execute("INSERT OR REPLACE INTO members VALUES (?,?,?,?,?)",
                  (space, actor, role, sha(key.encode()), int(time.time()) + hours * 3600))
        return key


def actor_for(c, header):
    match = TOKEN.fullmatch(header)
    require(match, "请使用有效的临时访问码", 401)
    member = c.execute("SELECT space,actor,role,expires FROM members WHERE digest=? AND expires>?",
                       (sha(match[1].encode()), int(time.time()))).fetchone()
    require(member, "访问码无效或已到期", 401)
    return dict(member)


def history(c, space):
    rows = [dict(row) for row in c.execute("""
        SELECT rev,actor,created,restored,title,fps,frames,sha256,rate_den,clip_hash AS clipHash,
               (SELECT COUNT(*) FROM events e WHERE e.space=v.space AND e.rev=v.rev) AS seq,
               coalesce((SELECT kind FROM events e WHERE e.space=v.space AND e.rev=v.rev
                         AND e.kind IN ('approve','changes') ORDER BY seq DESC LIMIT 1), 'pending') AS status
        FROM versions v WHERE space=? ORDER BY rev DESC""", (space,))]
    for row in rows:
        denom = row.pop("rate_den")
        if denom == 1001:
            row.update(rateNumerator=row["fps"] * 1000, rateDenominator=denom)
    return rows


def record(c, space, rev):
    versions = history(c, space)
    entry = next((r for r in versions if r["rev"] == rev), None)
    require(entry, "版本不存在", 404)
    events = [dict(row) for row in c.execute("""
        SELECT seq,actor,created,kind,frame,message,ref FROM events
        WHERE space=? AND rev=? ORDER BY seq""", (space, rev))]
    return dict(format="animuse.review.v2" if "rateDenominator" in entry else "animuse.review.v1",
                space=space, events=events, **entry)


def unresolved(events):
    return {e["seq"] for e in events if e["kind"] == "comment"} - \
           {e["ref"] for e in events if e["kind"] == "resolve"}


def edit(c, member, op, data, files=None):
    space, role, actor = (member[k] for k in ("space", "role", "actor"))
    allowed = {"publish": ("editor",), "restore": ("editor",), "decision": ("reviewer",),
               "comment": ("editor", "reviewer"), "resolve": ("editor", "reviewer")}
    require(role in allowed[op], "此角色无权操作", 403)
    extra = {"publish": set(), "restore": {"source"}, "decision": {"choice"},
             "comment": {"frame", "text"}, "resolve": {"ref"}}
    require(data.keys() == {"rev", "seq"} | extra[op])
    rev, seq = data["rev"], data["seq"]
    require(type(rev) is int and type(seq) is int)
    rows = history(c, space)
    head = rows[0] if rows else {"rev": 0, "seq": 0}
    require((rev, seq) == (head["rev"], head["seq"]), "已出现新版本或审片事件，请刷新确认", 409)
    now = int(time.time())
    if op in ("publish", "restore"):
        require(rev < MAX_REVISIONS, "版本数达上限", 413)
        restored = data.get("source")
        if op == "restore":
            require(type(restored) is int and 1 <= restored < rev)
            src, clip = c.execute("SELECT source,clip FROM versions WHERE space=? AND rev=?",
                                  (space, restored)).fetchone()
            info = source_info(src, clip)
        else:
            src, clip, info = files
        used = c.execute("SELECT coalesce(sum(length(source)+length(clip)),0) FROM versions").fetchone()[0]
        require(used + len(src) + len(clip) <= MAX_STORAGE, "审片库已达 512 MiB，请另建目录", 413)
        title, fps, frames, fingerprint, video, denom = info
        c.execute("""INSERT INTO versions
                   (space,rev,actor,created,restored,title,fps,frames,source,sha256,clip,clip_hash,rate_den)
                   VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)""",
                  (space, rev + 1, actor, now, restored, title, fps, frames, src, fingerprint, clip, video, denom))
        return {"rev": rev + 1, "seq": 0}
    require(rev > 0, "请先提交首版", 409)
    require(head["status"] == "pending", "此版已定稿或退修，须提交新版本", 409)
    events = record(c, space, rev)["events"]
    open_comments = unresolved(events)
    kind, frame, message, ref = op, None, None, None
    if op == "comment":
        frame, message = data["frame"], valid_text(data["text"])
        require(type(frame) is int and 0 <= frame < head["frames"], "帧号超出范围")
        require(sum(e["kind"] == "comment" for e in events) < MAX_COMMENTS, "意见数已满，请提交新版本", 413)
    elif op == "resolve":
        ref = data["ref"]
        require(type(ref) is int and ref in open_comments, "意见不存在或已解决", 409)
        target = next(e for e in events if e["seq"] == ref)
        require(target["actor"] == actor, "只有原评论人可以关闭意见", 403)
    else:
        kind = data["choice"]
        require(kind in ("approve", "changes"))
        require(actor != head["actor"], "不可审核自己提交的版本", 403)
        require(kind != "approve" or not open_comments, "仍有未关闭意见，不能通过", 409)
        require(kind != "changes" or open_comments, "请先添加具体退修意见", 409)
    c.execute("INSERT INTO events VALUES (?,?,?,?,?,?,?,?,?)",
              (space, rev, seq + 1, actor, now, kind, frame, message, ref))
    return {"rev": rev, "seq": seq + 1}


class Desk(ThreadingHTTPServer):
    daemon_threads = True
    allow_reuse_address = False

    def __init__(self, db, port=0):
        self.db = db
        self.slots = threading.BoundedSemaphore(6)
        super().__init__(("127.0.0.1", port), Handler)

    def process_request(self, request, client_address):
        request.settimeout(8)
        if client_address[0] != "127.0.0.1" or not self.slots.acquire(blocking=False):
            self.shutdown_request(request)
            return
        try:
            super().process_request(request, client_address)
        except Exception:
            self.slots.release()
            raise

    def process_request_thread(self, request, client_address):
        try:
            super().process_request_thread(request, client_address)
        finally:
            self.slots.release()


class Handler(BaseHTTPRequestHandler):
    server_version = "AnimuseReviewDesk"
    sys_version = ""

    def log_message(self, *args):
        # Never log access tokens, query strings, or project metadata.
        pass

    def send_error(self, code, *args, **kwargs):
        self.reply(code, {"error": "请求未被接受"})

    def reply(self, status, content, mime="application/json; charset=utf-8", attachment=None):
        if isinstance(content, dict):
            content = json.dumps(content, separators=(",", ":")).encode("ascii")
        self.close_connection = True
        self.send_response(status)
        self.send_header("Content-Type", mime)
        self.send_header("Content-Length", str(len(content)))
        self.send_header("Connection", "close")
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("X-Frame-Options", "DENY")
        self.send_header("Cross-Origin-Resource-Policy", "same-origin")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("Content-Security-Policy",
                         "default-src 'none'; script-src 'self'; style-src 'self'; connect-src 'self'; "
                         "media-src blob:; base-uri 'none'; form-action 'none'; frame-ancestors 'none'")
        if attachment:
            self.send_header("Content-Disposition", 'attachment; filename="' + attachment + '"')
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(content)

    def field(self, name):
        fields = self.headers.get_all(name, [])
        require(len(fields) <= 1)
        return fields[0] if fields else ""

    def number(self, name):
        value = self.field(name)
        require(re.fullmatch(r"[0-9]{1,9}", value))
        return int(value)

    def serve(self):
        host = f"127.0.0.1:{self.server.server_port}"
        require(self.field("Host") == host and self.field("Origin") in ("", "http://" + host)
                and self.field("Sec-Fetch-Site") in ("", "none", "same-origin"), "仅允许本机同源访问", 403)
        require(not self.headers.get_all("Transfer-Encoding") and not self.headers.get_all("Content-Encoding"))
        if self.command == "GET" and self.path in STATIC:
            filename, mime = STATIC[self.path]
            return self.reply(200, Path(__file__).with_name(filename).read_bytes(), mime)
        auth = self.field("Authorization")
        with transaction(self.server.db) as conn:
            user = actor_for(conn, auth)
            if self.command == "GET":
                result = self.read_api(conn, user)
        if self.command == "GET":
            return self.reply(200, *result)
        match = re.fullmatch(r"/api/(publish|restore|comment|resolve|decision)", self.path)
        require(match, "未知操作", 404)
        op = match[1]
        size = self.number("Content-Length")
        files = None
        if op == "publish":
            require(user["role"] == "editor", "只有编辑可提交新版本", 403)
            require(self.field("Content-Type") == "application/octet-stream", "需要二进制工程", 415)
            split = self.number("X-Source-Length")
            require(0 < split <= MAX_SOURCE and 0 <= size - split <= MAX_CLIP, "文件超出限制", 413)
            data = {"rev": self.number("X-Review-Rev"), "seq": self.number("X-Review-Seq")}
            src, clip = self.receive(split), self.receive(size - split)
            files = (src, clip, source_info(src, clip))
        else:
            require(0 < size <= 4096, "请求体过大", 413)
            require(self.field("Content-Type") == "application/json", "需要 JSON", 415)
            data = parse_object(self.receive(size))
        with transaction(self.server.db, write=True) as conn:
            # A credential may have been revoked/expired during upload.
            result = edit(conn, actor_for(conn, auth), op, data, files)
        self.reply(201, result)

    def receive(self, count):
        data = self.rfile.read(count)
        require(len(data) == count, "接收不完整")
        return data

    def read_api(self, c, user):
        space = user["space"]
        if self.path == "/api/info":
            return (dict(versions=history(c, space), **user),)
        match = re.fullmatch(r"/api/rev/([1-9][0-9]{0,4})(?:/(file|film|receipt))?", self.path)
        require(match, "资源不存在", 404)
        rev, artifact = int(match[1]), match[2]
        result = record(c, space, rev)
        if not artifact:
            return (result,)
        if artifact == "receipt":
            return result, "application/json", f"review-v{rev}.json"
        source, clip = c.execute("SELECT source,clip FROM versions WHERE space=? AND rev=?", (space, rev)).fetchone()
        if artifact == "file":
            require(sha(source) == result["sha256"], "工程指纹不符", 409)
            return source, "application/octet-stream", f"review-v{rev}.animuse"
        require(clip, "本版本没有预览片", 404)
        require(sha(clip) == result["clipHash"], "预览片指纹不符", 409)
        return clip, "video/mp4", f"review-v{rev}.mp4"

    def do_GET(self):
        try:
            self.serve()
        except Problem as error:
            self.reply(error.status, {"error": error.reason})
        except (OSError, sqlite3.Error):
            self.reply(503, {"error": "存储或连接不可用，请刷新核对后再重试"})

    do_POST = do_GET


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path.home() / ".animuse-review")
    sub = parser.add_subparsers(dest="action", required=True)
    serve = sub.add_parser("serve", help="启动本机审片台（仅 127.0.0.1）")
    serve.add_argument("--port", type=int, default=0)
    for action in ("grant", "revoke"):
        command = sub.add_parser(action)
        command.add_argument("space")
        command.add_argument("actor")
        if action == "grant":
            command.add_argument("role", choices=ROLES)
            command.add_argument("--hours", type=int, default=12)
            command.add_argument("--out", type=Path, required=True, help="新建 0600 临时访问码文件；不要放入代码库")
    args = parser.parse_args()
    os.umask(0o077)
    try:
        package = Path(__file__).resolve().parent
        repo = package.parent.parent if package.parent.name == "Tools" else package
        require(not args.root.resolve().is_relative_to(repo), "审片库不能写入源码目录")
        db = private_store(args.root)
        if args.action == "grant":
            require(not args.out.resolve().is_relative_to(repo), "访问码不能写入源码目录")
            require(NAME.fullmatch(args.space) and NAME.fullmatch(args.actor) and 1 <= args.hours <= 168,
                    "请检查库名、成员标识及有效期（1–168 小时）")
            fd = os.open(args.out, os.O_CREAT | os.O_WRONLY | os.O_EXCL | os.O_NOFOLLOW, 0o600)
            with os.fdopen(fd, "w", encoding="utf-8") as out:
                out.write(change_member(db, args.space, args.actor, args.role, args.hours) + "\n")
            print("访问码已写入私人文件。到期或撤销后失效，旧码已作废。")
        elif args.action == "revoke":
            change_member(db, args.space, args.actor)
            print("成员访问权限已撤销。")
        else:
            require(0 <= args.port <= 65535)
            with Desk(db, args.port) as desk:
                print(f"http://127.0.0.1:{desk.server_port}/  •  Ctrl+C 停止", flush=True)
                try:
                    desk.serve_forever()
                except KeyboardInterrupt:
                    pass
    except (OSError, sqlite3.Error, Problem) as error:
        parser.error(str(error))


if __name__ == "__main__":
    main()
