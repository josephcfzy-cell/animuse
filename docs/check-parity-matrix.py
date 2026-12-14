#!/usr/bin/env python3
"""Lint the local Moho comparison. No network or project modifications.
    python3 docs/check-parity-matrix.py
    python3 docs/check-parity-matrix.py --csv > parity.csv
    python3 docs/check-parity-matrix.py --require-implementation
"""
import argparse
from collections import Counter
import csv
from pathlib import Path
import re
import sys

HERE = Path(__file__).resolve().parent
MATRIX = HERE / "MOHO-PARITY.md"
FIXTURES = HERE / "MOHO-ACCEPTANCE.md"
GROUPS = {"D": 21, "R": 24, "L": 24, "T": 22, "C": 12,
          "S": 10, "O": 18, "W": 12, "A": 11}
STATES = ("已有", "局部", "缺项", "待验")
CSV_HEADER = ["编号", "制作行为", "状态", "入口", "实现与边界", "证据路径", "验收"]


def require(ok, what):
    if not ok:
        raise SystemExit("对标文档错误：" + what)


def check_links(path, data):
    for url in re.findall(r"\]\(([^)]+)\)", data):
        if url.startswith("https://"):
            continue
        target = (path.parent / url.split("#")[0]).resolve()
        require(HERE.parent in target.parents and target.is_file(),
                f"{path.name} 引用文件不存在或超出项目：{url}")


def read_rows():
    matrix = MATRIX.read_text(encoding="utf-8")
    fixtures = FIXTURES.read_text(encoding="utf-8")
    check_links(MATRIX, matrix)
    check_links(FIXTURES, fixtures)
    for key in ("manual.lostmarble.com/app/page/1H5nBqcWSrymo6DKTYfMTUXem1N3nKTXE",
                "moho.lostmarble.com/blogs/news/moho-14-5-showtime-",
                "moho.lostmarble.com/pages/download"):
        require("https://" + key in matrix, "遗漏基准出处：" + key)
    cases = [f"{i:02}" for i in range(1, 18)]
    anchors = re.findall(r'^<a id="f(\d+)"></a>\n\n## F\1 · ', fixtures, re.M)
    require(anchors == cases, "F01–F17 必须按序各出现一次，并保持锚点与标题一致。")
    rows = []
    for line in matrix.splitlines():
        if not line.startswith("|") or line.startswith(("| ID ", "| --- ")):
            continue
        fields = [s.strip() for s in line.strip("|").split("|")]
        require(len(fields) == 7 and all(fields), "列数或空白单元格：" + line)
        ident, name, state, entry, scope, code, case = fields
        require(state in STATES and re.fullmatch(r"(?:[手聊镜引核]+|无)", entry),
                ident + " 状态或入口无效")
        require((state == "缺项") == (entry == "无"), ident + " 缺项与入口不一致")
        source = re.fullmatch(r"\[[^\]]+\]\(\.\./(Animuse/[^)]+\.swift)\)", code)
        fixture = re.fullmatch(r"\[F(\d+)\]\(MOHO-ACCEPTANCE\.md#f\1\)", case)
        require(source and fixture and fixture[1] in cases, ident + " 证据或验收编号无效")
        rows.append([ident, name, state, entry, scope, source[1], "F" + fixture[1]])
    wanted = [f"{kind}{n:02}" for kind, total in GROUPS.items() for n in range(1, total + 1)]
    require([r[0] for r in rows] == wanted, "编号遗漏、重复或乱序；新增行为后更新 GROUPS。")
    require({r[6] for r in rows} == {"F" + c for c in cases}, "存在未被引用的验收场景。")
    return rows


def direct_ai_gate(rows, stream):
    # A storyboard-only or editor-only path does not establish general AI access.
    # The marker is only documentary; it is never sufficient evidence of success.
    outstanding = [r[0] for r in rows if not r[0].startswith("A") and "聊" not in r[3]]
    if outstanding:
        print(f"尚无通用对话入口记载（{len(outstanding)}）：{', '.join(outstanding)}", file=stream)
        return 1
    print("全表均记载了对话入口；仍须做可发现性、可调用性和真实模型端到端验收。", file=stream)
    return 0


def changes_against(rows, path, stream):
    with path.open(encoding="utf-8-sig", newline="") as file:
        reader = csv.reader(file)
        require(next(reader, None) == CSV_HEADER, "基准 CSV 列定义不一致。")
        old = list(reader)
    require(all(len(r) == 7 and all(r) and r[2] in STATES and
                re.fullmatch(r"(?:[手聊镜引核]+|无)", r[3]) for r in old),
            "基准 CSV 含错误字段。")
    require([r[0] for r in old] == [r[0] for r in rows],
            "基准与当前分组必须同序且编号完全一致；不可用改分组掩盖差异。")
    for before, after in zip(old, rows):
        if before[2:4] == after[2:4]:
            continue
        require(before[4] != after[4], after[0] + " 状态/入口有变化但未更新行为证据。")
        print(f"{after[0]}：{before[2]}/{before[3]} → {after[2]}/{after[3]} · {after[1]}", file=stream)
    counts = tuple(Counter(r[2] for r in data if not r[0].startswith("A")) for data in (old, rows))
    print("制作行为：" + "；".join(f"{s} {counts[0][s]} → {counts[1][s]}" for s in STATES), file=stream)
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--csv", action="store_true", help="导出 CSV 到标准输出")
    mode.add_argument("--require-implementation", action="store_true",
                      help="未实现、局部或待验的 Moho 工作流使检查失败；即使通过也不是兼容认证")
    mode.add_argument("--require-ai-entry", action="store_true",
                      help="制作功能未记载直接对话入口时失败；不等于真实模型验证")
    mode.add_argument("--compare", type=Path, metavar="BASELINE_CSV",
                      help="对比同一组编号的旧版 CSV，拒绝以换组或改标签代替新证据")
    args = parser.parse_args()
    rows = read_rows()
    if args.require_ai_entry:
        return direct_ai_gate(rows, sys.stdout)
    if args.compare:
        try:
            return changes_against(rows, args.compare, sys.stdout)
        except (OSError, UnicodeError, csv.Error):
            raise SystemExit("基准 CSV 无法读取。") from None
    if args.require_implementation:
        unresolved = [r for r in rows if not r[0].startswith("A") and r[2] != "已有"]
        if unresolved:
            print("未达到 Moho Pro 的已实现范围；阻断如下：", file=sys.stderr)
            for state in STATES[1:]:
                ids = [r[0] for r in unresolved if r[2] == state]
                if ids:
                    print(f"  {state}（{len(ids)}）：{', '.join(ids)}", file=sys.stderr)
            return 1
        print("当前分组表均标明已实现。仍须单独核验 Moho 样本、iOS 真机、AI 调用和最终输出。")
        return 0
    if args.csv:
        writer = csv.writer(sys.stdout, lineterminator="\n")
        writer.writerow(CSV_HEADER)
        writer.writerows(rows)
    else:
        print(f"文档结构通过：{len(rows)} 项核对，17 组验收。未运行应用或验证外部网站。")
        for label, ai in [("制作行为", False), ("Animuse AI", True)]:
            counts = Counter(row[2] for row in rows if row[0].startswith("A") == ai)
            print(label + "：" + "；".join(f"{s} {counts[s]}" for s in STATES))


if __name__ == "__main__":
    sys.exit(main())
