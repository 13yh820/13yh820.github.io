"""Roblox API の使い方を静的にチェックする(Studio を開かずに、名前の間違いを見つける)。

使い方:
  1. Roblox API の型定義を取得する(luau-lsp プロジェクトが公開しているもの)
     curl -sSL -o globalTypes.d.luau https://raw.githubusercontent.com/JohnnyMorganz/luau-lsp/main/scripts/globalTypes.d.luau
  2. python3 tools/check_api.py globalTypes.d.luau src

チェックする内容:
  - Enum.X.Y が存在するか
  - GetService("X") / Instance.new("X") のクラスが存在するか
  - :Method( と .Event:Connect( の名前が API に存在するか
  - PascalCase のプロパティ代入(.Size = など)が API に存在するか
自分で定義した名前(車ID・コースIDなど)は除外するが、データのキーが混ざることがあるので結果は目で確認する。
"""
import collections
import glob
import re
import sys

IGNORED_METHODS = {"Connect", "Once", "Wait", "GetControls", "format", "gsub", "find", "match", "rep", "reverse", "lower", "upper", "sub", "byte"}


def load_definitions(path):
    defs = open(path, encoding="utf-8").read()
    enums = collections.defaultdict(set)
    for m in re.finditer(r"declare extern type Enum(\w+)_INTERNAL extends Enum with\n(.*?)\nend", defs, re.S):
        for item in re.finditer(r"^\s+(\w+)\s*:\s*Enum" + m.group(1) + r"\b", m.group(2), re.M):
            enums[m.group(1)].add(item.group(1))
    classes = set(re.findall(r"declare extern type (\w+)", defs)) | set(re.findall(r"declare class (\w+)", defs))
    members = set()
    for m in re.finditer(r"declare (?:extern type|class) \w+[^\n]*with\n(.*?)\nend", defs, re.S):
        for mm in re.finditer(r"^\s+(?:function\s+)?(\w+)\s*[:(]", m.group(1), re.M):
            members.add(mm.group(1))
    return enums, classes, members


def main():
    enums, classes, members = load_definitions(sys.argv[1])
    files = glob.glob(sys.argv[2] + "/**/*.luau", recursive=True)
    sources = {f: open(f, encoding="utf-8").read() for f in files}
    own = set()
    for s in sources.values():
        own |= set(re.findall(r"function\s+\w+[.:](\w+)\s*\(", s))
        own |= set(re.findall(r"\b(\w+)\s*=\s*function", s))
        own |= set(re.findall(r"^\w+\.(\w+)\s*=", s, re.M))
        own |= set(re.findall(r"export type (\w+)", s))
        # テーブルのキーとして定義した大文字の名前(データのキー)
        own |= set(re.findall(r"^\s*([A-Z]\w*)\s*=\s*\{", s, re.M))
    problems = set()
    for f, s in sources.items():
        short = f.split("src/")[-1]
        for i, line in enumerate(s.split("\n"), 1):
            code = re.sub(r'"[^"]*"', '""', line.split("--")[0])
            raw = line.split("--")[0]
            for a, b in re.findall(r"\bEnum\.(\w+)\.(\w+)", code):
                if a not in enums:
                    problems.add(f"{short}:{i} Enum.{a} がない")
                elif b not in enums[a]:
                    problems.add(f"{short}:{i} Enum.{a}.{b} がない")
            for name in re.findall(r'GetService\("(\w+)"\)', raw) + re.findall(r'Instance\.new\("(\w+)"\)', raw):
                if name not in classes:
                    problems.add(f"{short}:{i} クラス {name} がない")
            for ev in re.findall(r"\.(\w+):(?:Connect|Once|Wait)\(", code):
                if ev not in members and ev not in own:
                    problems.add(f"{short}:{i} イベント {ev} がない")
            for meth in re.findall(r":(\w+)\s*\(", code):
                if meth not in members and meth not in own and meth not in IGNORED_METHODS:
                    problems.add(f"{short}:{i} メソッド {meth} がない")
            for prop in re.findall(r"\.([A-Z]\w*)\s*=(?!=)", code):
                if prop not in members and prop not in own:
                    problems.add(f"{short}:{i} プロパティ {prop} がない")
    print(f"定義: Enum {len(enums)} / クラス {len(classes)} / メンバー {len(members)}")
    print("\n".join(sorted(problems)) if problems else "問題なし")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
