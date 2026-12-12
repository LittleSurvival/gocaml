"""Reproduce the per-package fixture index from matched test reports."""
import argparse
from collections import defaultdict
import json
from pathlib import Path

from stdlib_survey import ROOT, TARGET, VERSION

INDEX = Path("docs/stdlib/PACKAGES.md")


def render(survey, examples):
    if (survey["compiler_sha256"] != examples["compiler"]
            or survey["library_sha256"] != examples["sdk"]
            or survey["target"] != examples["target"] or survey["target"] != TARGET
            or survey["go_version"] != examples["version"] or examples["version"] != VERSION):
        raise ValueError("reports must describe the same compiler, SDK and Go target")
    joint = survey["summary"]["link_imports"]
    if joint["status"] != "passed" or joint["executed"] != ["go", "-O0", "-O2"]:
        raise ValueError("missing joint import execution")
    official = defaultdict(list)
    for case in examples["cases"]:
        if not case["passed"]:
            raise ValueError(f'failed example {case["name"]}')
        url = f'https://github.com/golang/go/blob/{VERSION}/{case["source"]}#L{case["line"]}'
        official[case["package"]].append(f'[{case["name"]}]({url})')
    rows = [
        "# 標準庫逐套件驗證",
        "",
        f"以 {VERSION} Linux amd64、CGO_ENABLED=0 為基準。下列 {joint['count']} 個公開套件均通過單獨匯入檢查及聯合執行。",
        "連結指向通過 Go、gocaml -O0 及 -O2 對照的個別案例。最後一欄是套件本身全部 GoFiles 的靜態檢查。",
        "空白處代表該類沒有案例。完整判定方式見 [驗證說明](TESTING.md)。",
        "",
        "| 套件 | 呼叫案例 | 常量 | Go 官方範例 | 原始碼 --check |",
        "| --- | --- | --- | --- | --- |",
    ]
    for name, info in sorted(survey["packages"].items()):
        if info["group"] != "public":
            continue
        if info["blank_import"]["status"] != "accepted":
            raise ValueError(f"import failed for {name}")

        def links(kind):
            files = info.get(kind, {})
            if any(status != "passed" for status in files.values()):
                raise ValueError(f"failed {kind} for {name}")
            return "、".join(f"[{Path(f).stem}](../../tests/stdlib/{f})" for f in sorted(files))

        calls, constants = links("calls"), links("constants")
        if not calls:
            if name not in ("runtime/race", "time/tzdata"):
                raise ValueError(f"missing coverage for {name}")
            calls = "僅匯入"
        state = {"accepted": "通過", "rejected": "拒絕"}[info["source"]["status"]]
        rows.append(f'| {name} | {calls} | {constants} | {"、".join(official[name])} | {state} |')
    return "\n".join(rows) + "\n"


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--build-dir", type=Path, default=ROOT / "_build")
    parser.add_argument("--output", type=Path, help="write a new index instead of comparing")
    args = parser.parse_args()
    body = render(*(json.loads((args.build_dir / f"stdlib-{name}.json").read_text(encoding="utf8"))
                    for name in ("survey", "examples")))
    if args.output:
        args.output.write_text(body, encoding="utf8")
    elif body != (ROOT / INDEX).read_text(encoding="utf8"):
        raise SystemExit("stale package index, review reports before regenerating")
    else:
        print(f"Package coverage matches {INDEX.as_posix()}")
