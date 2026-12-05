#!/usr/bin/env python3
"""
大队长知识库 v6.0 一键构建脚本：
读取 tools/coach-kb/sources/ 下的全部素材 -> 三层去重 -> 严格校验 -> 生成：
  - XTraining/Coach/coach-kb.json (v6.0.0, <= 1.5 MB)
  - XTraining/Coach/coach-synonyms.json
并输出 13 个薄弱主题覆盖统计表与去重数字。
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
CITATION_RULE_LINE = "\n6. 引用权威指南或论文时，只能使用参考材料中给出的真实出处，严禁编造论文名、作者或数据。"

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

WEAK_TOPICS: list[tuple[str, int, tuple[str, ...]]] = [
    ("中老年训练 / 骨密度", 6, ("中老年", "老年", "骨密度", "骨质疏松", "肌少症", "年纪大", "高龄", "绝经")),
    ("女性训练 / 月经周期 / 孕产后", 6, ("女性", "女生", "月经", "经期", "孕期", "产后", "绝经", "生理期")),
    ("有氧与力量的干扰效应（同期训练）", 5, ("干扰效应", "同期训练", "影响增肌", "有氧干扰", "干扰")),
    ("增肌减脂同时（身体重组）", 5, ("身体重组", "增肌减脂", "边减脂边增肌", "同时增肌减脂", "瘦体重")),
    ("酒精对恢复", 3, ("酒精", "喝酒", "饮酒", "宿醉")),
    ("前臂 / 握力", 4, ("前臂", "握力", "小臂", "助力带", "抓握")),
    ("小腿", 4, ("小腿", "提踵", "腓肠肌", "比目鱼肌")),
    ("有氧（心肺、Zone 2、步数）", 6, ("有氧", "心肺", "zone 2", "zone2", "步数", "跑步", "骑车", "who")),
    ("补剂（肌酸、咖啡因、乳清、维 D）", 6, ("肌酸", "咖啡因", "乳清", "维d", "维生素d", "补剂", "氮泵", "蛋白粉")),
    ("动作幅度 / 拉长位（ROM）", 4, ("拉长位", "动作幅度", "全行程", "局部程", "rom", "拉伸位", "半程")),
    ("RIR / 力竭 / RPE", 4, ("rir", "力竭", "rpe", "余力", "保留次数")),
    ("新手入门 / 第一份计划", 6, ("新手", "入门", "第一周", "第一份计划", "初学者", "小白", "acsm")),
    ("停训多久掉肌肉 / 恢复训练", 4, ("停训", "掉肌肉", "恢复训练", "肌肉记忆", "断练", "减载")),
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
    ("握力", ("握力", "抓握", "助力带", "versa gripps")),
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
    ("酸痛", ("酸痛", "doms", "肌浆肥大")),
    ("减脂", ("减脂", "减肥", "体脂", "热量缺口", "饮食", "碳水")),
    ("增肌", ("增肌", "肌肥大", "机械张力", "渐进超负荷")),
    ("无痛训练", ("无痛", "关节", "痛", "肌腱", "护肩", "护腰")),
]

AD_BLOCK_KW = ("脚踝扣", "联名", "严选", "补货", "改期", "歇业", "售馨", "训练营回归", "免费周末", "车牌T", "笔记本已用上", "订购私")


def norm_for_jaccard(text: str) -> set[str]:
    s = re.sub(r"[\s\W_]+", "", (text or "").lower())
    zh = "".join(re.findall(r"[\u4e00-\u9fff]+", s))
    if len(zh) < 2:
        return set(re.findall(r"[a-z0-9]{2,}", s))
    return {zh[i : i + 2] for i in range(len(zh) - 1)}


def jaccard(a: set[str], b: set[str]) -> float:
    if not a or not b:
        return 0.0
    inter = len(a & b)
    if inter == 0:
        return 0.0
    return inter / (len(a) + len(b) - inter)


def clean_title_text(raw: str) -> str:
    t = re.sub(r"#\S+|@\S+", "", raw or "").strip()
    t = t.replace("Steve 教练", "大队长").replace("Steve教练", "大队长")
    t = re.sub(r"\s+", " ", t).strip()
    return t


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


def split_by_sentences(text: str, min_len: int = 150, max_len: int = 480, max_chunks: int = 3) -> list[str]:
    """按句子边界切片（每片 150-500 字），均匀抽样避免单视频占太多体积。"""
    cleaned = re.sub(r"\s+", " ", (text or "")).strip()
    if len(cleaned) < 60:
        return []
    if len(cleaned) <= max_len:
        return [cleaned]

    sents = [s.strip() for s in re.split(r"(?<=[。！？!?\.])\s*|\n+", cleaned) if s.strip()]
    if len(sents) <= 1:
        # Fallback to comma split if ASR lacked sentence punctuation
        sents = [s.strip() for s in re.split(r"(?<=[，,])", cleaned) if s.strip()]

    pieces: list[str] = []
    buf = ""
    for s in sents:
        if len(s) > max_len:
            if buf:
                pieces.append(buf.strip())
                buf = ""
            for i in range(0, len(s), max_len):
                part = s[i : i + max_len].strip()
                if part:
                    pieces.append(part)
            continue
        if len(buf) + len(s) <= max_len:
            buf = (buf + s).strip()
        else:
            if len(buf) >= min_len or not pieces:
                pieces.append(buf.strip())
            else:
                pieces[-1] = (pieces[-1] + buf)[:600].strip()
            buf = s
    if buf.strip():
        if len(buf) < min_len and pieces and len(pieces[-1]) + len(buf) <= 580:
            pieces[-1] = (pieces[-1] + buf).strip()
        else:
            pieces.append(buf.strip())

    pieces = [p[:600].strip() for p in pieces if len(p.strip()) >= 60]
    if len(pieces) <= max_chunks:
        return pieces
    # Evenly sample across the video (start, middle, end)
    idxs = sorted({round(i * (len(pieces) - 1) / (max_chunks - 1)) for i in range(max_chunks)})
    return [pieces[i] for i in idxs]


def count_topic_matches(chunks: list[dict]) -> dict[str, int]:
    counts: dict[str, int] = {}
    for name, _, kws in WEAK_TOPICS:
        c = 0
        for ch in chunks:
            blob = (ch.get("title", "") + " " + ch.get("text", "") + " " + " ".join(ch.get("tags") or [])).lower()
            if any(k in blob for k in kws):
                c += 1
        counts[name] = c
    return counts


def extract_doi(url: str) -> str:
    m = re.search(r"doi\.org/(.+)$", (url or "").strip().lower())
    return m.group(1).strip() if m else ""


def validate_all(chunks: list[dict], core_prompt: str, serialized_bytes: int) -> None:
    errors: list[str] = []
    if len(core_prompt) >= 2000:
        errors.append(f"corePrompt 长度 {len(core_prompt)} >= 2000")
    if len(chunks) < 900:
        errors.append(f"总切片数 {len(chunks)} < 900")
    if serialized_bytes > MAX_BYTES:
        errors.append(f"JSON 总体积 {serialized_bytes / 1024:.1f} KB 超过 1.5 MB 上限")

    seen_ids: set[str] = set()
    seen_doi_prefix: dict[str, str] = {}
    img_re = re.compile(r"!\[.*?\]\(|\.(png|jpg|jpeg|webp|gif)\b", re.I)

    for ch in chunks:
        cid = ch.get("id", "")
        ctype = ch.get("type", "")
        title = ch.get("title", "")
        text = ch.get("text", "")
        if cid in seen_ids:
            errors.append(f"重复 id: {cid}")
        seen_ids.add(cid)
        if not (20 <= len(text) <= 650):
            errors.append(f"{cid}: text 长度 {len(text)} 不在 20–650 字范围内")
        if "Steve 教练" in title or "Steve教练" in title:
            errors.append(f"{cid}: title 含禁用词 'Steve 教练' ({title})")
        if img_re.search(text):
            errors.append(f"{cid}: 含疑似图片外链")
        if ctype in ("paper", "guide"):
            src = ch.get("source") or {}
            url = src.get("url") or ""
            if not url.startswith("https://"):
                errors.append(f"{cid}: paper/guide 缺少合法 https source.url")
            if not src.get("citation"):
                errors.append(f"{cid}: paper/guide 缺少 source.citation")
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
    parser = argparse.ArgumentParser(description="构建大队长知识库 v6.0 与同义词表")
    parser.add_argument("--dry-run", action="store_true", help="只做校验与统计，不写入输出文件")
    args = parser.parse_args()

    v5_path = SOURCES_DIR / "v5_base.json"
    legacy_src_path = SOURCES_DIR / "legacy_papers_sources.json"
    papers_v6_path = SOURCES_DIR / "papers_v6.json"
    if not v5_path.exists():
        raise SystemExit(f"缺少基线文件 {v5_path}")

    v5_data = json.loads(v5_path.read_text(encoding="utf-8"))
    legacy_sources = json.loads(legacy_src_path.read_text(encoding="utf-8")) if legacy_src_path.exists() else {}
    papers_v6 = (json.loads(papers_v6_path.read_text(encoding="utf-8")) or {}).get("items", []) if papers_v6_path.exists() else []

    base_prompt = (v5_data.get("corePrompt") or "").strip()
    core_prompt = base_prompt if "严禁编造论文名" in base_prompt else (base_prompt + CITATION_RULE_LINE)

    # 1. Start with existing v5 chunks (enriching legacy papers with verified DOI & all chunks with tags)
    chunks: list[dict] = []
    seen_ids: set[str] = set()
    existing_video_work_ids: set[str] = set()
    accepted_bigrams: list[set[str]] = []
    seen_doi_prefix: dict[str, str] = {}

    dedup_stats = {"id_dup": 0, "work_id_dup": 0, "jaccard_dup": 0, "doi_dup": 0, "too_short_or_ad": 0}

    for ch in v5_data.get("chunks") or []:
        cid = ch["id"]
        ctype = ch["type"]
        title = clean_title_text(ch["title"])
        text = (ch["text"] or "").strip()[:650]
        if len(text) < 20:
            continue
        item: dict = {"id": cid, "type": ctype, "title": title, "text": text}
        if ch.get("source"):
            item["source"] = ch["source"]
        if ctype == "paper" and cid in legacy_sources:
            item["source"] = legacy_sources[cid]["source"]
            item["tags"] = infer_tags(title, text, legacy_sources[cid].get("tags"))
        else:
            tags = infer_tags(title, text, ch.get("tags"))
            if tags:
                item["tags"] = tags

        if ctype == "video":
            parts = cid.split("_")
            if len(parts) >= 2:
                existing_video_work_ids.add(parts[1])
        if ctype in ("paper", "guide"):
            doi = extract_doi((item.get("source") or {}).get("url") or "")
            if doi:
                seen_doi_prefix[doi] = re.sub(r"_\d+$", "", cid)

        seen_ids.add(cid)
        accepted_bigrams.append(norm_for_jaccard(text))
        chunks.append(item)

    v5_topic_counts = count_topic_matches(chunks)

    def try_add(item: dict) -> bool:
        cid = item["id"]
        if cid in seen_ids:
            dedup_stats["id_dup"] += 1
            return False
        text = (item.get("text") or "").strip()
        if len(text) < 20 or len(text) > 650:
            dedup_stats["too_short_or_ad"] += 1
            return False
        if item["type"] in ("paper", "guide"):
            doi = extract_doi((item.get("source") or {}).get("url") or "")
            prefix = re.sub(r"_\d+$", "", cid)
            if doi:
                prev = seen_doi_prefix.get(doi)
                if prev and prev != prefix:
                    dedup_stats["doi_dup"] += 1
                    return False
                seen_doi_prefix[doi] = prefix
        bg = norm_for_jaccard(text)
        for prev_bg in accepted_bigrams:
            if jaccard(bg, prev_bg) >= 0.8:
                dedup_stats["jaccard_dup"] += 1
                return False
        seen_ids.add(cid)
        accepted_bigrams.append(bg)
        chunks.append(item)
        return True

    # 2. Add verified v6 papers & guides
    added_papers = 0
    added_guides = 0
    for p in papers_v6:
        item = {
            "id": p["id"],
            "type": p["type"],
            "title": clean_title_text(p["title"]),
            "text": p["text"].strip(),
            "tags": infer_tags(p["title"], p["text"], p.get("tags")),
            "source": p["source"],
        }
        if try_add(item):
            if item["type"] == "guide":
                added_guides += 1
            else:
                added_papers += 1

    # 3. Add new Douyin videos (first freshly transcribed v6 videos, then 2025+ missed videos)
    new_video_works: set[str] = set()
    added_video_chunks = 0
    for vfile, max_chunks_per_vid in (
        (SOURCES_DIR / "douyin_videos_v6.jsonl", 3),
        (SOURCES_DIR / "douyin_videos_2025_missed.jsonl", 2),
    ):
        if not vfile.exists():
            continue
        for ln in vfile.read_text(encoding="utf-8").splitlines():
            if not ln.strip():
                continue
            rec = json.loads(ln)
            aid = str(rec.get("aweme_id") or "")
            if not aid:
                continue
            if aid in existing_video_work_ids or aid in new_video_works:
                dedup_stats["work_id_dup"] += 1
                continue
            raw_desc = rec.get("desc") or ""
            if any(k in raw_desc for k in AD_BLOCK_KW):
                dedup_stats["too_short_or_ad"] += 1
                continue
            title_core = clean_title_text(raw_desc)[:30] or aid
            body = (rec.get("text") or "").strip()
            if len(body) < 120:
                dedup_stats["too_short_or_ad"] += 1
                continue
            slices = split_by_sentences(body, min_len=150, max_len=460, max_chunks=max_chunks_per_vid)
            added_this = 0
            for idx, snip in enumerate(slices):
                suffix = f"（{idx + 1}）" if len(slices) > 1 and idx > 0 else ""
                item = {
                    "id": f"v_{aid}_{idx}",
                    "type": "video",
                    "title": f"原视频 · {title_core}{suffix}",
                    "text": snip,
                    "tags": infer_tags(title_core, snip),
                    "source": {
                        "kind": "douyin",
                        "url": f"https://www.douyin.com/video/{aid}",
                        "date": rec.get("create_date") or "",
                    },
                }
                if try_add(item):
                    added_this += 1
                    added_video_chunks += 1
            if added_this > 0:
                new_video_works.add(aid)

    # 4. Add new creator comment replies
    added_comments = 0
    for cfile in (
        SOURCES_DIR / "douyin_comments_v6.jsonl",
        SOURCES_DIR / "douyin_comments_v6_extra.jsonl",
    ):
        if not cfile.exists():
            continue
        for ln in cfile.read_text(encoding="utf-8").splitlines():
            if not ln.strip():
                continue
            rec = json.loads(ln)
            cid = str(rec.get("cid") or "")
            atext = (rec.get("author_text") or "").strip()
            ptext = (rec.get("parent_text") or "").strip()
            if not cid or len(atext) < 6:
                continue
            if any(k in atext for k in ("橱窗", "私信", "训练营", "名额", "补货", "链接")):
                dedup_stats["too_short_or_ad"] += 1
                continue
            vtitle = clean_title_text(rec.get("video_title") or "")[:28]
            text = f"网友问：{ptext[:100]}\n大队长回：{atext}" if ptext else f"大队长自评：{atext}"
            text = text[:460]
            if len(text) < 20:
                dedup_stats["too_short_or_ad"] += 1
                continue
            item = {
                "id": f"c_{cid}",
                "type": "comment",
                "title": f"评论原话 · {vtitle}" if vtitle else "评论原话 · 大队长答疑",
                "text": text,
                "tags": infer_tags(vtitle, text),
            }
            if rec.get("aweme_id"):
                item["source"] = {
                    "kind": "douyin",
                    "url": f"https://www.douyin.com/video/{rec['aweme_id']}",
                    "date": rec.get("video_date") or "",
                }
            if try_add(item):
                added_comments += 1

    type_counts = {}
    for ch in chunks:
        type_counts[ch["type"]] = type_counts.get(ch["type"], 0) + 1

    bundle = {
        "version": "6.0.0",
        "stats": {
            "coreCards": type_counts.get("core", 0),
            "videos": len(existing_video_work_ids) + len(new_video_works),
            "newVideos": len(new_video_works),
            "videoChunks": type_counts.get("video", 0),
            "newVideoChunks": added_video_chunks,
            "comments": type_counts.get("comment", 0),
            "newComments": added_comments,
            "papers": type_counts.get("paper", 0),
            "guides": type_counts.get("guide", 0),
            "newPapersAndGuides": added_papers + added_guides,
            "chunks": len(chunks),
            "corePromptChars": len(core_prompt),
        },
        "corePrompt": core_prompt,
        "chunks": chunks,
    }

    serialized = json.dumps(bundle, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    validate_all(chunks, core_prompt, len(serialized))

    # Print weak topic coverage table
    v6_topic_counts = count_topic_matches(chunks)
    print("\n=== 13 个薄弱主题覆盖统计表 ===")
    print(f"{'主题':<32s} | {'v5':>4s} | {'新增':>4s} | {'v6':>4s} | {'目标新增':>6s} | 状态")
    print("-" * 74)
    all_met = True
    for name, target_add, _ in WEAK_TOPICS:
        old_n = v5_topic_counts[name]
        new_n = v6_topic_counts[name]
        delta = new_n - old_n
        ok = delta >= target_add
        if not ok:
            all_met = False
        print(f"{name:<30s} | {old_n:4d} | +{delta:3d} | {new_n:4d} | >={target_add:4d} | {'PASS' if ok else 'MISS'}")

    print("\n=== 去重统计 ===")
    print(json.dumps(dedup_stats, ensure_ascii=False))
    print("\n=== v6.0.0 知识包统计 ===")
    print(json.dumps(bundle["stats"], ensure_ascii=False, indent=2))
    print(f"JSON 体积: {len(serialized) / 1024:.1f} KB (上限 {MAX_BYTES / 1024:.0f} KB)")

    if not all_met:
        print("WARNING: 有薄弱主题未达到目标新增数！", file=sys.stderr)
        sys.exit(2)

    if not args.dry_run:
        OUT_KB.write_text(serialized.decode("utf-8"), encoding="utf-8")
        syn_payload = {"version": "6.0.0", "groups": SYNONYM_GROUPS}
        OUT_SYN.write_text(json.dumps(syn_payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        print(f"\n已写入:\n  - {OUT_KB}\n  - {OUT_SYN}")


if __name__ == "__main__":
    main()
