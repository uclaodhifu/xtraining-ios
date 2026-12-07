#!/usr/bin/env bash
# 只给 INTERNAL 构建用：把只上 TF 的资源放进 XTraining/Internal/（不进 git）
set -euo pipefail
KB_SHA=6deb5339469403eb2482b8ed871e733877b27b56   # 大队长完整知识库 v6（971 切片）
mkdir -p XTraining/Internal
git cat-file -e "$KB_SHA" 2>/dev/null || git fetch --depth=1 origin "$KB_SHA"
git show "$KB_SHA:XTraining/Coach/coach-kb.json" > XTraining/Internal/coach-kb-internal.json
python3 - <<'PY'
import json
d = json.load(open("XTraining/Internal/coach-kb-internal.json"))
n = len(d["chunks"])
assert n == 971, f"内部知识库切片数不对: {n}"
print("内部知识库 OK:", d["version"], n, "切片")
PY
# 以后二队长：在这里继续放 coach2-kb-internal.json 等
