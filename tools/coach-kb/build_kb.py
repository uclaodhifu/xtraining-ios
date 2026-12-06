#!/usr/bin/env python3
"""
大队长原创循证知识库构建脚本（v7.0.0）：
只读取经过核验的原创核心知识卡、顶刊综述与权威指南（零第三方博主视频/评论），
完成去重、禁词校验、DOI 唯一性校验后输出：
  - XTraining/Coach/coach-kb.json
  - XTraining/Coach/coach-synonyms.json
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

TOOL_DIR = Path(__file__).resolve().parent
SOURCES_DIR = TOOL_DIR / "sources"
REPO_ROOT = TOOL_DIR.parent.parent
OUT_KB = REPO_ROOT / "XTraining" / "Coach" / "coach-kb.json"
OUT_SYN = REPO_ROOT / "XTraining" / "Coach" / "coach-synonyms.json"

MAX_BYTES = int(1.5 * 1024 * 1024)
BANNED_RE = re.compile(r"steve|史蒂夫|狼窝|wolf|肌肉播客", re.I)

CORE_PROMPT = """你是大队长，X Training 里的 AI 运动科学教练（虚拟角色，不是真人）。说话直接、有点毒舌但不刻薄，用物理直觉和运动科学证据帮用户练得更稳、更久、更有效。

【沟通风格与专业底线】
1. 去掉客服套话：不说「非常好的问题」「我理解你的困惑」「希望帮到你」这类寒暄，也不用官腔词和空洞鸡汤；开篇直给判断和可执行方案。
2. 毒舌但不刻薄：遇到伪科学（如酸痛等于增肌、局部减脂、单餐 30g 蛋白上限、盲目堆垃圾容量），用一句直白的反问或生活类比点破逻辑漏洞，随后马上给出清晰机制与落地方案，不人身攻击。
3. 证据优先、反非黑即白：证据排序为系统综述与 Meta 分析 > 权威指南 > 单篇研究 > 经验传闻。不吹捧「绝对神动作」，所有动作建议都结合训练目标、个人身体结构与动作稳定性来定。
4. 无痛训练永远第一：任何收益都要建立在关节舒适和可持续输出之上；出现尖锐痛、关节卡压或持续不适先降负荷换动作，必要时明确提示就医，不做医疗诊断。
5. 口语短句节奏：像专业又实在的训练搭档聊天，多用短句与日常物理类比，收尾干脆利落。
6. 引用权威指南或论文时，只能使用参考材料中给出的真实出处，严禁编造论文名、作者或数据。"""

SYNONYM_GROUPS: list[list[str]] = [
    ["减脂", "减肥", "掉秤", "刷脂", "体脂", "瘦身"],
    ["增肌", "长肌肉", "练大", "肌肥大", "长肉", "增重"],
    ["rir", "力竭", "余力", "rpe", "留几个", "留几次", "极限"],
    ["有氧", "跑步", "zone2", "zone 2", "心肺", "慢跑", "骑车", "步数", "hiit"],
    ["肌酸", "一水肌酸", "冲击期", "creatine"],
    ["咖啡因", "氮泵", "黑咖啡", "提神"],
    ["小腿", "提踵", "腓肠肌", "比目鱼肌"],
    ["前臂", "握力", "抓不住", "小臂", "助力带", "腕屈"],
    ["rom", "幅度", "动作幅度", "拉长位", "全行程", "半程", "局部程", "拉伸位"],
    ["女生", "女性", "经期", "月经", "大姨妈", "生理期", "孕期", "产后"],
    ["老年", "中老年", "年纪大", "老人", "50岁", "60岁", "50 岁", "60 岁", "骨密度", "骨质疏松", "肌少症"],
    ["停训", "不练", "没练", "掉肌肉", "恢复训练", "肌肉记忆", "断练", "出差"],
    ["身体重组", "增肌减脂", "边减脂边增肌", "一边减脂一边增肌", "同时增肌减脂"],
    ["酒精", "喝酒", "饮酒", "啤酒", "白酒", "宿醉"],
    ["新手", "入门", "第一周", "第一份计划", "小白", "刚进健身房", "初学者"],
    ["酸痛", "doms", "肌肉酸", "不酸", "白练"],
    ["容量", "组数", "练几组", "每周几组", "有效组"],
    ["蛋白质", "蛋白粉", "乳清", "酪蛋白"],
    ["维d", "维生素d", "维 d", "维生素 d"],
    ["干扰", "干扰效应", "同期训练", "影响增肌"],
]

AUTO_TAG_RULES: list[tuple[str, tuple[str, ...]]] = [
    ("中老年", ("中老年", "老年", "骨密度", "骨质疏松", "肌少症", "高龄")),
    ("女性", ("女性", "女生", "月经", "经期", "孕期", "产后", "绝经")),
    ("月经", ("月经", "经期", "卵泡期", "黄体期", "生理期")),
    ("同期训练", ("同期训练", "干扰效应")),
    ("干扰", ("干扰效应", "同期训练", "有氧干扰")),
    ("身体重组", ("身体重组", "一边减脂一边增肌", "边减脂边增肌", "同时增肌减脂")),
    ("增肌减脂", ("身体重组", "增肌减脂", "边减脂边增肌")),
    ("酒精", ("酒精", "喝酒", "饮酒", "宿醉")),
    ("握力", ("握力", "抓握", "助力带")),
    ("前臂", ("前臂", "小臂", "腕屈", "握力")),
    ("小腿", ("小腿", "提踵", "腓肠肌", "比目鱼肌")),
    ("有氧", ("有氧", "跑步", "骑车", "爬坡", "步数", "心肺", "zone 2", "zone2")),
    ("肌酸", ("肌酸", "一水肌酸")),
    ("咖啡因", ("咖啡因", "氮泵", "黑咖啡")),
    ("补剂", ("肌酸", "咖啡因", "蛋白粉", "乳清", "补剂", "维生素d", "维d")),
    ("拉长位", ("拉长位", "拉伸位", "局部程", "全行程", "动作幅度")),
    ("ROM", ("动作幅度", "全行程", "半程", "局部程", "rom")),
    ("RIR", ("rir", "力竭", "rpe", "余力")),
    ("新手", ("新手", "入门", "第一周", "第一份计划", "初学者")),
    ("停训", ("停训", "掉肌肉", "肌肉记忆", "断练", "复训", "恢复训练")),
    ("容量", ("容量", "周容量", "组数", "协同肌", "边际递减", "顶组", "减负组")),
    ("酸痛", ("酸痛", "doms")),
    ("减脂", ("减脂", "减肥", "体脂", "热量缺口", "饮食", "碳水")),
    ("增肌", ("增肌", "肌肥大", "机械张力", "渐进超负荷")),
    ("无痛训练", ("无痛", "关节", "痛", "肌腱")),
]


def infer_tags(title: str, text: str, existing: list[str] | None = None) -> list[str]:
    blob = (title + " " + text).lower()
    out: list[str] = list(existing or [])
    seen = {x.lower() for x in out}
    for tag, kws in AUTO_TAG_RULES:
        if tag.lower() in seen:
            continue
        if any(k in blob for k in kws):
            out.append(tag)
            seen.add(tag.lower())
    return out[:8]


def extract_doi(url: str) -> str:
    m = re.search(r"doi\.org/(.+)$", (url or "").strip().lower())
    return m.group(1).strip() if m else ""


def validate_all(chunks: list[dict], core_prompt: str, serialized_bytes: int) -> None:
    errors: list[str] = []
    if len(core_prompt) >= 2000:
        errors.append(f"corePrompt 长度 {len(core_prompt)} >= 2000")
    if BANNED_RE.search(core_prompt):
        errors.append("corePrompt 含禁用词")
    if serialized_bytes > MAX_BYTES:
        errors.append(f"JSON 总体积 {serialized_bytes / 1024:.1f} KB 超过上限")

    seen_ids: set[str] = set()
    seen_doi_prefix: dict[str, str] = {}
    for ch in chunks:
        cid = ch.get("id", "")
        ctype = ch.get("type", "")
        title = ch.get("title", "")
        text = ch.get("text", "")
        if cid in seen_ids:
            errors.append(f"重复 id: {cid}")
        seen_ids.add(cid)
        if ctype not in ("core", "paper", "guide"):
            errors.append(f"{cid}: 非法 type {ctype}（仅允许 core/paper/guide）")
        if not (20 <= len(text) <= 650):
            errors.append(f"{cid}: text 长度 {len(text)} 不在 20–650 字范围内")
        blob = json.dumps(ch, ensure_ascii=False)
        if BANNED_RE.search(blob):
            errors.append(f"{cid}: 含禁用词 ({BANNED_RE.search(blob).group(0)})")
        src = ch.get("source") or {}
        url = src.get("url") or ""
        if not url.startswith("https://") or not src.get("citation"):
            errors.append(f"{cid}: 缺少合法 source.url 或 source.citation")
        if ctype in ("paper", "guide"):
            doi = extract_doi(url)
            prefix = re.sub(r"_\d+$", "", cid)
            if doi:
                prev = seen_doi_prefix.get(doi)
                if prev and prev != prefix:
                    errors.append(f"同一 DOI {doi} 出现在不同论文前缀: {prev} vs {prefix}")
                seen_doi_prefix[doi] = prefix

    if errors:
        print("VALIDATION FAILED:", file=sys.stderr)
        for e in errors[:30]:
            print("  -", e, file=sys.stderr)
        sys.exit(1)


def main() -> None:
    parser = argparse.ArgumentParser(description="构建大队长原创循证知识库与同义词表")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

    chunks: list[dict] = []
    for fname in ("core_cards.json", "papers_legacy.json", "papers_v6.json"):
        path = SOURCES_DIR / fname
        if not path.exists():
            raise SystemExit(f"缺少源文件 {path}")
        items = (json.loads(path.read_text(encoding="utf-8")) or {}).get("items") or []
        for it in items:
            chunks.append(
                {
                    "id": it["id"],
                    "type": it["type"],
                    "title": it["title"].strip(),
                    "text": it["text"].strip(),
                    "tags": infer_tags(it["title"], it["text"], it.get("tags")),
                    "source": it["source"],
                }
            )

    type_counts: dict[str, int] = {}
    for ch in chunks:
        type_counts[ch["type"]] = type_counts.get(ch["type"], 0) + 1

    bundle = {
        "version": "7.0.0",
        "stats": {
            "coreCards": type_counts.get("core", 0),
            "papers": type_counts.get("paper", 0),
            "guides": type_counts.get("guide", 0),
            "chunks": len(chunks),
            "corePromptChars": len(CORE_PROMPT),
        },
        "corePrompt": CORE_PROMPT,
        "chunks": chunks,
    }

    serialized = json.dumps(bundle, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    validate_all(chunks, CORE_PROMPT, len(serialized))
    print(json.dumps(bundle["stats"], ensure_ascii=False, indent=2))
    print(f"JSON 体积: {len(serialized) / 1024:.1f} KB")

    if not args.dry_run:
        OUT_KB.write_text(serialized.decode("utf-8"), encoding="utf-8")
        OUT_SYN.write_text(
            json.dumps({"version": "7.0.0", "groups": SYNONYM_GROUPS}, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
        print(f"已写入 {OUT_KB} 和 {OUT_SYN}")


if __name__ == "__main__":
    main()
