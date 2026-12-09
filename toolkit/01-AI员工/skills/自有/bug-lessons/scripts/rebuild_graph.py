#!/usr/bin/env python3
"""从 bugs.jsonl 重建 error-graph.md：关系图谱 + 按类总结 + 反复出现分析。

数据只追加、不改旧行；本脚本只读数据、重写生成的图谱文件。
"""
"""从 bugs.jsonl 重建 error-graph.md 与 ERROR-CATALOG.md。

所有 Agent / 模型的错误统一进入同一个 bugs.jsonl：
- 读取时按根因系列合并，来源 Agent / 模型只用于追溯；
- 旧记录缺少 agent/model 时，生成文件显示为“早期记录”；
- --show-op / --show-series / --search 让开工前只读相关类别；
- --append 校验并单行追加，防止手工 JSON 转义错误。

数据只追加、不改旧行；本脚本只读 bugs.jsonl，重写两个生成文件。
"""
import argparse
import datetime
import json
import os
import sys
from collections import defaultdict

try:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    sys.stderr.reconfigure(encoding="utf-8", errors="replace")
except Exception:
    pass

CODEX_HOME = os.environ.get("CODEX_HOME", os.path.expanduser("~/.codex"))
DEFAULT_DIR = os.environ.get("CODEX_LESSONS_DIR", r"D:\codex-global\lessons")
REQUIRED = ("project", "op", "series", "symptom", "cause", "avoidance")
SENSITIVE_KEY_FRAGMENTS = (
    "password", "passwd", "secret", "token", "api_key", "apikey", "authorization",
    "credential", "private_key",
)


def load(path):
    records = []
    if not os.path.exists(path):
        return records
    with open(path, "r", encoding="utf-8") as f:
        for i, line in enumerate(f, 1):
            line = line.strip()
            if not line:
                continue
            try:
                records.append(json.loads(line))
            except json.JSONDecodeError as e:
                print(f"[warn] {path} 第 {i} 行 JSON 解析失败，已跳过：{e}", file=sys.stderr)
    return records


def g(r, key, default=""):
    v = r.get(key, default)
    if v is None:
        return default
    return str(v).strip()


def md(value):
    return str(value).replace("|", "\\|").replace("\uFFFD", "?")


def src(r):
    agent = g(r, "agent") or "早期记录"
    model = g(r, "model") or "早期记录"
    if agent == "早期记录" and model == "早期记录":
        return agent
    return f"{agent} / {model}"


def source_list(rs):
    out = []
    for r in rs:
        item = src(r)
        if item not in out:
            out.append(item)
    return ", ".join(out)


def series_key(op, series):
    return (op, series)


def index(records):
    by_op = defaultdict(lambda: defaultdict(list))
    for r in records:
        by_op[g(r, "op") or "未分类"][g(r, "series") or "未归类"].append(r)
    for groups in by_op.values():
        for rs in groups.values():
            rs.sort(key=lambda r: g(r, "ts"))
    return by_op


def find_records(by_op, op=None, series=None, keyword=None):
    keyword = (keyword or "").strip().casefold()
    hits = []
    for current_op, groups in by_op.items():
        if op and op.casefold() not in current_op.casefold():
            continue
        for current_series, rs in groups.items():
            if series and series.casefold() not in current_series.casefold():
                continue
            if keyword:
                blob = " ".join(
                    g(r, k) for r in rs
                    for k in ("project", "op", "series", "symptom", "cause", "fix",
                              "avoidance", "agent", "model", "platform", "runtime", "tags")
                ).casefold()
                if keyword not in blob:
                    continue
            hits.append((current_op, current_series, rs))
    return hits


def unique_hits(hits):
    merged = {}
    for current_op, current_series, rs in sorted(hits, key=lambda h: (-len(h[2]), h[0], h[1])):
        key = series_key(current_op, current_series)
        if key not in merged:
            merged[key] = (current_op, current_series, rs)
    return list(merged.values())


def print_review(by_op, op=None, series=None, keyword=None):
    hits = find_records(by_op, op, series, keyword)
    if not hits:
        query = " / ".join(x for x in (op, series, keyword) if x)
        print(f"没有找到匹配记录：{query}")
        print("继续前按该类通用安全与验证清单执行；出现新错误后再登记。")
        return
    for current_op, current_series, rs in hits:
        latest = rs[-1]
        print(f"### 类别：{current_op} | 系列：{current_series}（×{len(rs)}）")
        print(f"- 来源：{source_list(rs)}")
        print(f"- 现象：{g(latest, 'symptom')}")
        print(f"- 根因：{g(latest, 'cause')}")
        print(f"- 修复：{g(latest, 'fix') or '-'}")
        print(f"- 本次必做检查：{g(latest, 'avoidance') or '-'}")
        print("")


def find_sensitive_keys(value, path=""):
    leaked = []
    if isinstance(value, dict):
        for key, child in value.items():
            key_path = f"{path}.{key}" if path else str(key)
            lowered = str(key).casefold()
            if any(fragment in lowered for fragment in SENSITIVE_KEY_FRAGMENTS):
                leaked.append(key_path)
            leaked.extend(find_sensitive_keys(child, key_path))
    elif isinstance(value, list):
        for i, child in enumerate(value):
            leaked.extend(find_sensitive_keys(child, f"{path}[{i}]"))
    return leaked


def append_record(path, raw, agent="", model="", platform=""):
    try:
        rec = json.loads(raw)
    except json.JSONDecodeError as e:
        raise SystemExit(f"拒绝写入：不是合法 JSON 单行对象（{e}）")
    if not isinstance(rec, dict):
        raise SystemExit("拒绝写入：根对象必须是 JSON 对象")
    missing = [k for k in REQUIRED if not g(rec, k)]
    if missing:
        raise SystemExit(f"拒绝写入：缺少必填字段 {', '.join(missing)}")
    leaked = find_sensitive_keys(rec)
    if leaked:
        raise SystemExit(f"拒绝写入：疑似敏感字段 {', '.join(leaked)}；请脱敏后再登记")
    rec.setdefault("id", f"BUG-{datetime.date.today():%Y%m%d}-{len(load(path)) + 1:03d}")
    rec.setdefault("ts", datetime.datetime.now().astimezone().replace(microsecond=0).isoformat())
    rec["id"] = g(rec, "id")
    rec["ts"] = g(rec, "ts")
    if agent and not g(rec, "agent"):
        rec["agent"] = agent
    if model and not g(rec, "model"):
        rec["model"] = model
    if platform and not g(rec, "platform"):
        rec["platform"] = platform
    for key in ("project", "op", "series", "symptom", "cause", "fix", "avoidance", "agent", "model", "platform", "runtime"):
        if key in rec:
            rec[key] = g(rec, key)
    if g(rec, "series").casefold() == "windows命令误交给wsl bash".casefold():
        rec["series"] = "Windows命令误交给WSL Bash"
    if "tags" not in rec or not isinstance(rec["tags"], list):
        rec["tags"] = []
    line = json.dumps(rec, ensure_ascii=False, separators=(",", ":"))
    with open(path, "ab") as f:
        if f.tell():
            f.write(b"\n")
        f.write(line.encode("utf-8"))
    print(f"已追加教训：{rec['id']} | {rec['op']} | {rec['series']}")
    return rec


def graph_lines(by_op):
    L = []
    L.append("## 关系图（原因 → 系列 → 操作类别）")
    L.append("")
    L.append("```mermaid")
    L.append("graph LR")
    ids = {}
    def nid(kind, name):
        key = (kind, name)
        if key not in ids:
            ids[key] = f"n{len(ids)}"
        return ids[key]
    def label(text):
        return '"' + str(text).replace('"', "'").replace("\n", " ")[:180] + '"'
    edges = []
    for op in sorted(by_op):
        op_id = nid("op", op)
        L.append(f"    {op_id}[{label(op)}]")
        for series in sorted(by_op[op]):
            rs = by_op[op][series]
            cnt = len(rs)
            text = series if cnt < 2 else f"{series} (x{cnt})"
            s_id = nid("series", series)
            L.append(f"    {s_id}[{label(text)}]")
            edges.append(f"    {s_id} --> {op_id}")
            for c in sorted({g(r, "cause") for r in rs if g(r, "cause")}):
                c_id = nid("cause", c)
                L.append(f"    {c_id}[{label(c)}]")
                edges.append(f"    {c_id} -->|导致| {s_id}")
                c_id = nid("cause", c)
                edges.append(f"    {c_id} -->|导致| {s_id}")
    L.extend(edges)
    L.append("```")
    L.append("")
    return L


def detail_lines(by_op):
    L = []
    for op in sorted(by_op):
        groups = by_op[op]
        L.append(f"## 类别：{op}")
        for series in sorted(groups):
            rs = groups[series]
            latest = rs[-1]
            cnt = len(rs)
            projects = sorted({g(r, "project") or "?" for r in rs})
            _sources = source_list(rs)
            flag = f"（反复出现 ×{cnt}）" if cnt >= 2 else ""
            L.append(f"### {series}{flag}")
            L.append("")
            L.append(f"- 涉及项目：{', '.join(projects)}")
            L.append(f"- 涉及 Agent / 模型：{_sources}")

            L.append(f"- 最近出现：{g(latest, 'ts') or '-'}")
            if g(latest, "symptom"):
                L.append(f"- 现象：{g(latest, 'symptom')}")
            if g(latest, "cause"):
                L.append(f"- 根因：{g(latest, 'cause')}")
            if g(latest, "fix"):
                L.append(f"- 修复：{g(latest, 'fix')}")
            if g(latest, "avoidance"):
                L.append(f"- 避免方法：{g(latest, 'avoidance')}")
            if cnt >= 2:
                L.append(f"- 反复出现分析：该系列已出现 {cnt} 次，涉及 {len(projects)} 个项目；根因未被流程化规避，下次做「{op}」前必须把上述“避免方法”纳入检查清单。")
            L.append("")
    return L


def catalog_lines(by_op, total):
    n_series = sum(len(groups) for groups in by_op.values())
    recurring = sum(1 for groups in by_op.values() for rs in groups.values() if len(rs) >= 2)
    L = [
        "# 错误目录（开工前定向复查）",
        "",
        "> 由 `bug-lessons` 的 `rebuild_graph.py` 从 `bugs.jsonl` 自动生成，勿手改。",
        "> 所有 Agent / 模型共用；先看本类摘要，命中相似再查详细图谱。",
        "",
        f"- 总记录：{total}",
        f"- 根因系列：{n_series}",
        f"- 反复出现系列：{recurring}",
        "- 来源标记：早期记录的 Agent / 模型未记录，不影响按根因合并。",
        "",
        "## 类别索引",
        "",
        "| 类别 | 系列数 | 记录数 | 反复出现 |",
        "| --- | --- | --- | --- |",
    ]
    for op in sorted(by_op):
        groups = by_op[op]
        rec_count = sum(len(rs) for rs in groups.values())
        rec = sum(1 for rs in groups.values() if len(rs) >= 2)
        L.append(f"| {md(op)} | {len(groups)} | {rec_count} | {rec} |")
    L.append("")
    for op in sorted(by_op):
        L.append(f"## 类别：{op}")
        L.append("| 根因系列 | 次数 | 来源 Agent / 模型 | 避免方法 |")
        L.append("| --- | --- | --- | --- |")
        for series in sorted(by_op[op]):
            rs = by_op[op][series]
            latest = rs[-1]
            count = f"{len(rs)}" + (" 反复" if len(rs) >= 2 else "")
            L.append(f"| {md(series)} | {count} | {md(source_list(rs))} | {md(g(latest, 'avoidance') or '-')} |")
        L.append("")
    L.append("## 使用命令")
    L.append("")
    L.append("- 看本类摘要：`python C:\\Users\\BY\\.codex\\skills\\bug-lessons\\scripts\\rebuild_graph.py --show-op \"<类别>\"`")
    L.append("- 看系列详情：`python C:\\Users\\BY\\.codex\\skills\\bug-lessons\\scripts\\rebuild_graph.py --show-series \"<系列>\"`")
    L.append("- 按关键词搜：`python C:\\Users\\BY\\.codex\\skills\\bug-lessons\\scripts\\rebuild_graph.py --search \"<关键词>\"`")
    L.append("- 登记新教训：`python C:\\Users\\BY\\.codex\\skills\\bug-lessons\\scripts\\rebuild_graph.py --append \"<单行 JSON>\" --agent \"<Agent>\" --model \"<模型>\"`")
    L.append("")
    return L


def markdown_cell(value):
    return str(value).replace('|', '\\|').replace('\r', ' ').replace('\n', ' ')


def print_op_catalog(by_op, op):
    hits = find_records(by_op, op=op)
    if not hits:
        print(f"没有找到匹配类别：{op}")
        print("继续前按该类通用安全与验证清单执行；出现新错误后再登记。")
        return
    print(f"## 类别：{hits[0][0]}")
    print("")
    print("| 根因系列 | 次数 | 来源 Agent / 模型 | 避免方法 |")
    print("| --- | --- | --- | --- |")
    for current_op, current_series, rs in sorted(hits, key=lambda h: h[1]):
        latest = rs[-1]
        count = f"{len(rs)}" + (" 反复" if len(rs) >= 2 else "")
        print(f"| {markdown_cell(current_series)} | {count} | {markdown_cell(source_list(rs))} | {g(latest, 'avoidance') or '-'} |")
    print("")
    print("命中相似现象或同一根因时，再用 --show-series 或 --search 查看详情。")

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--lessons-dir", default=DEFAULT_DIR,
                    help="数据与图谱所在目录（默认 $CODEX_LESSONS_DIR 或 D:\\codex-global\\lessons）")
    ap.add_argument("--show-op", help="按操作类别复查，不写文件")
    ap.add_argument("--show-series", help="按根因系列复查，不写文件")
    ap.add_argument("--search", help="按现象/根因/避免方法等关键词复查，不写文件")
    ap.add_argument("--append", help="追加一行 JSON（必须为单行对象），会校验并重建")
    ap.add_argument("--agent", default="", help="新记录来源 Agent（仅在记录缺失时补）")
    ap.add_argument("--model", default="", help="新记录来源模型（仅在记录缺失时补）")
    ap.add_argument("--platform", default="", help="新记录平台（仅在记录缺失时补）")
    ap.add_argument("--no-build", action="store_true", help="仅追加，不重建生成文件")
    args = ap.parse_args()

    d = args.lessons_dir
    data_file = os.path.join(d, "bugs.jsonl")
    graph_file = os.path.join(d, "error-graph.md")
    catalog_file = os.path.join(d, "ERROR-CATALOG.md")
    if args.append is not None:
        append_record(data_file, args.append, args.agent, args.model, args.platform)
        if args.no_build:
            return

    records = load(data_file)
    by_op = index(records)
    if args.show_op or args.show_series or args.search:
        if args.show_op and not (args.show_series or args.search):
            print_op_catalog(by_op, args.show_op)
        else:
            print_review(by_op, None, args.show_series, args.search)
        return
    n_series = sum(len(groups) for groups in by_op.values())
    total = len(records)
    recurring = sum(1 for groups in by_op.values() for rs in groups.values() if len(rs) >= 2)

    head = [
        "# 错误/缺陷 关系图谱",
        "",
        "> 由 `bug-lessons` skill 的 `rebuild_graph.py` 从 `bugs.jsonl` 自动生成，勿手改。",
        "> 所有 Agent / 模型共用；开工前先查 `ERROR-CATALOG.md`。",
        "",
        f"- 总记录：{total}",
        f"- 系列数：{n_series}",
        f"- 反复出现系列：{recurring}",
        "",
    ]
    graph = head + graph_lines(by_op)
    if not by_op:
        graph += ["（暂无记录。出现 bug 后按 `bug-lessons` skill 追加 `bugs.jsonl` 并重建即可。）", ""]
    graph += detail_lines(by_op)
    graph += [
        "## 快速预检清单（按类别查询）",
        "",
    ]
    for op in sorted(by_op):
        graph.append(f"### {op}")
        for series in sorted(by_op[op]):
            rs = by_op[op][series]
            graph.append(f"- [{series}]（×{len(rs)}）：{g(rs[-1], 'avoidance') or '未记录'}")
        graph.append("")

    for path, lines in ((graph_file, graph), (catalog_file, catalog_lines(by_op, total))):
        with open(path, "w", encoding="utf-8") as f:
            f.write("\n".join(lines) + "\n")
    print(f"已重建 {graph_file} 与 {catalog_file}（记录 {total}，系列 {n_series}，反复出现 {recurring}）")


if __name__ == "__main__":
    main()
