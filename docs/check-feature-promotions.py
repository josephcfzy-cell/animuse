#!/usr/bin/env python3
"""Check the recorded acceptance evidence for newly credited production groups.

This verifies the evidence inventory and hashes, not the semantics of the tests
or parity with desktop Moho. It never executes scripts found in a proof bundle.
"""
import argparse
import csv
import hashlib
import json
from pathlib import Path, PurePosixPath
import re
import sys

HEADER = ["编号", "制作行为", "状态", "入口", "实现与边界", "证据路径", "验收"]
STATES = {"已有", "局部", "缺项", "待验"}
PHASES = {"edit", "reopen", "output"}
AI_ENVIRONMENTS = {"host_offline", "host_mock_provider", "device_offline", "device_actual_provider"}


def inventory(path):
    with path.open(newline="", encoding="utf-8-sig") as stream:
        reader = csv.reader(stream)
        if next(reader, []) != HEADER:
            raise ValueError("对标 CSV 列不一致")
        rows = {}
        for row in reader:
            if (len(row) != len(HEADER) or not re.fullmatch(r"[ADLRTCSOW][0-9]{2}", row[0])
                    or row[2] not in STATES or row[0] in rows):
                raise ValueError("不识别的对标行或重复编号")
            rows[row[0]] = row
        return rows


def check(before, after, directory, manifest, require_ai=False):
    if list(before) != list(after):
        raise ValueError("必须沿用同一批编号和次序")
    promoted = {
        ident for ident in before
        if not ident.startswith("A") and before[ident][2] != "已有" and after[ident][2] == "已有"
    }
    if manifest.keys() != {"version", "promotions"} or manifest["version"] not in (1, 2):
        raise ValueError("票据版本不支持")
    v2 = manifest["version"] == 2
    if require_ai and not v2:
        raise ValueError("本轮需要 v2 票据和实际 AI 执行证据")
    seen = set()
    directory = directory.resolve(strict=True)
    for item in manifest["promotions"]:
        ident = item["id"]
        if ident not in promoted or ident in seen:
            raise ValueError("升级记录重复或未升级：" + ident)
        needs_ai = v2 and "聊" in after[ident][3]
        if require_ai and not needs_ai:
            raise ValueError("本轮升级组必须保留并证明可执行的对话入口：" + ident)
        phases = PHASES | ({"ai"} if needs_ai else set())
        if set(item["proof"]) != phases:
            raise ValueError("升级记录重复、未升级或缺编辑／重开／输出证据：" + ident)
        if needs_ai:
            if item.get("ai_environment") not in AI_ENVIRONMENTS:
                raise ValueError("必须分别标识本机、模拟协议或真机实测：" + ident)
            source_lines = {r["line"].strip() for phase in PHASES for r in item["proof"][phase]}
            if not any(r["line"].strip() not in source_lines for r in item["proof"]["ai"]):
                raise ValueError("AI 操作需另有执行结果，不得复制原生检查结论：" + ident)
        seen.add(ident)
        if before[ident][4] == after[ident][4] or len(item["limit"].strip()) < 12:
            raise ValueError("升级记录缺新行为或仍未验证的范围：" + ident)
        for entries in item["proof"].values():
            if not entries:
                raise ValueError("证据栏为空：" + ident)
            for record in entries:
                raw = record["path"]
                relative = PurePosixPath(raw)
                if (relative.is_absolute() or ".." in relative.parts or not relative.parts
                        or relative.as_posix() != raw or "\\" in raw):
                    raise ValueError("非法相对证据路径：" + ident)
                path = directory
                for component in relative.parts:
                    path = path / component
                    if path.is_symlink():
                        raise ValueError("证据路径不能穿过符号链接：" + ident)
                if not path.is_file() or path.stat().st_size > 2_000_000:
                    raise ValueError("缺少有界的文本证据：" + ident)
                data = path.read_bytes()
                if hashlib.sha256(data).hexdigest() != record["sha256"]:
                    raise ValueError("证据哈希不匹配：" + ident)
                expected = record["line"]
                if not isinstance(expected, str) or len(expected) < 12 or expected not in data.decode("utf-8").splitlines():
                    raise ValueError("缺少记录中的实际结果行：" + ident)
    if seen != promoted:
        raise ValueError("以下已升级但没有验收记录：" + ", ".join(sorted(promoted - seen)))
    return sorted(seen)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("baseline", type=Path)
    parser.add_argument("candidate", type=Path)
    parser.add_argument("proof_directory", type=Path)
    parser.add_argument("receipt", type=Path)
    parser.add_argument("--require-ai", action="store_true", help="要求已标记对话的升级组提供实际动作回执")
    args = parser.parse_args()
    try:
        result = check(inventory(args.baseline), inventory(args.candidate), args.proof_directory,
                       json.loads(args.receipt.read_text(encoding="utf-8")), args.require_ai)
    except (OSError, ValueError, TypeError, KeyError, AttributeError) as error:
        print(f"未通过：{error}", file=sys.stderr)
        return 1
    print("证据清单通过。新升级组：" + (", ".join(result) or "无") + "。不代表完整 Moho 或真机验收。")
    return 0


if __name__ == "__main__":
    sys.exit(main())
