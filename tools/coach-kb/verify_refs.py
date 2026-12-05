#!/usr/bin/env python3
"""
核验所有 paper / guide 条目的真实出处（Crossref DOI 或 PubMed PMID）。
任何一条核验失败、或存在不同论文共用同一 DOI 的情况，均以非零状态码退出。
"""

from __future__ import annotations

import argparse
import json
import re
import sys
import time
import unicodedata
import urllib.parse
import urllib.request
from pathlib import Path

DEFAULT_SOURCES = [
    Path(__file__).resolve().parent / "sources" / "papers_v6.json",
    Path(__file__).resolve().parent / "sources" / "legacy_papers_sources.json",
]


def norm_text(s: str) -> str:
    s = (s or "").replace("ø", "o").replace("Ø", "o").replace("ß", "ss")
    s = unicodedata.normalize("NFKD", s)
    s = "".join(ch for ch in s if not unicodedata.combining(ch))
    return re.sub(r"[^a-z0-9]+", " ", s.lower()).strip()


def fetch_crossref(doi: str) -> dict:
    url = "https://api.crossref.org/works/" + urllib.parse.quote(doi, safe="")
    req = urllib.request.Request(
        url,
        headers={"User-Agent": "XTrainingCoachKB/6.0 (mailto:dev@xtraining.app)"},
    )
    with urllib.request.urlopen(req, timeout=20) as resp:
        if resp.status != 200:
            raise RuntimeError(f"HTTP {resp.status}")
        return (json.loads(resp.read().decode("utf-8")) or {}).get("message") or {}


def fetch_pubmed(pmid: str) -> dict:
    url = f"https://eutils.ncbi.nlm.nih.gov/entrez/eutils/esummary.fcgi?db=pubmed&id={pmid}&retmode=json"
    req = urllib.request.Request(url, headers={"User-Agent": "XTrainingCoachKB/6.0"})
    with urllib.request.urlopen(req, timeout=20) as resp:
        data = json.loads(resp.read().decode("utf-8"))
    rec = (data.get("result") or {}).get(str(pmid))
    if not rec:
        raise RuntimeError(f"PMID {pmid} not found")
    return rec


def extract_doi(url: str) -> str:
    m = re.search(r"doi\.org/(.+)$", (url or "").strip(), re.I)
    return m.group(1).strip() if m else ""


def extract_year(date_str: str) -> int | None:
    m = re.search(r"(19|20)\d{2}", str(date_str or ""))
    return int(m.group(0)) if m else None


def verify_entry(entry: dict) -> tuple[bool, str]:
    cid = entry.get("id", "<no-id>")
    src = entry.get("source") or {}
    kind = (src.get("kind") or "").lower()
    url = (src.get("url") or "").strip()
    citation = (src.get("citation") or "").strip()
    expected_year = extract_year(src.get("date") or citation or entry.get("title"))

    if not url.startswith("https://"):
        return False, f"{cid}: source.url 必须以 https:// 开头 ({url})"
    if not citation:
        return False, f"{cid}: 缺少 source.citation"

    if kind == "doi":
        doi = extract_doi(url)
        if not doi:
            return False, f"{cid}: 无法从 url 提取 DOI ({url})"
        msg = fetch_crossref(doi)
        cr_title = ((msg.get("title") or [""])[0] or "").strip()
        if not cr_title:
            return False, f"{cid}: Crossref 返回空标题 ({doi})"
        # Check publication year across issued/published-print/published-online/created
        years: set[int] = set()
        for k in ("issued", "published-print", "published-online", "created"):
            parts = (msg.get(k) or {}).get("date-parts") or []
            if parts and parts[0] and parts[0][0]:
                years.add(int(parts[0][0]))
        if expected_year and years and not any(abs(expected_year - y) <= 1 for y in years):
            return False, f"{cid}: 年份不匹配 expected={expected_year} crossref={sorted(years)} ({doi})"
        # Check first author or org appears in Crossref author / title / container
        authors = [
            norm_text(f"{au.get('family', '')} {au.get('given', '')}")
            for au in (msg.get("author") or [])
        ]
        first_token = norm_text(citation.split(".")[0].split(",")[0].split(" ")[0])
        if first_token and len(first_token) >= 3 and first_token not in ("acsm", "who", "nsca", "issn"):
            haystack = " ".join(authors) + " " + norm_text(cr_title)
            if first_token not in haystack:
                return False, f"{cid}: 作者不匹配 expected={first_token} crossref_authors={authors[:3]} ({doi})"
        return True, f"OK [DOI {doi}] {cr_title[:64]}"

    if kind == "pmid":
        m = re.search(r"(\d{6,10})", url)
        if not m:
            return False, f"{cid}: 无法提取 PMID ({url})"
        pmid = m.group(1)
        rec = fetch_pubmed(pmid)
        ptitle = (rec.get("title") or "").strip()
        pyear = extract_year(rec.get("pubdate") or "")
        if expected_year and pyear and abs(expected_year - pyear) > 1:
            return False, f"{cid}: PubMed 年份不匹配 expected={expected_year} pubmed={pyear}"
        return True, f"OK [PMID {pmid}] {ptitle[:64]}"

    return False, f"{cid}: 不支持的 source.kind={kind}（须使用 doi 或 pmid）"


def main() -> None:
    parser = argparse.ArgumentParser(description="核验 paper/guide 的真实 DOI / PMID")
    parser.add_argument(
        "--kb",
        help="可选：直接核验已生成的 coach-kb.json 中所有 paper/guide 切片",
    )
    parser.add_argument(
        "--files",
        nargs="*",
        default=[],
        help="要核验的源 JSON 文件列表",
    )
    args = parser.parse_args()

    entries: list[dict] = []
    if args.kb:
        kb = json.loads(Path(args.kb).read_text(encoding="utf-8"))
        entries = [ch for ch in kb.get("chunks", []) if ch.get("type") in ("paper", "guide")]
    else:
        targets = [Path(f) for f in args.files] if args.files else [p for p in DEFAULT_SOURCES if p.exists()]
        for p in targets:
            data = json.loads(p.read_text(encoding="utf-8"))
            if isinstance(data, dict) and "items" in data:
                entries.extend(data["items"])
            elif isinstance(data, list):
                entries.extend(data)
            elif isinstance(data, dict):
                for k, v in data.items():
                    if isinstance(v, dict):
                        entries.append({"id": k, **v})

    if not entries:
        raise SystemExit("ERROR: 未找到任何待核验的 paper/guide 条目。")

    # Check duplicate DOIs across distinct paper prefixes
    seen_doi_prefix: dict[str, str] = {}
    verified_cache: dict[str, tuple[bool, str]] = {}
    failures: list[str] = []
    ok_count = 0

    for e in entries:
        cid = str(e.get("id") or "")
        prefix = re.sub(r"_\d+$", "", cid)
        url = ((e.get("source") or {}).get("url") or "").strip().lower()
        doi = extract_doi(url)
        if doi:
            prev = seen_doi_prefix.get(doi)
            if prev and prev != prefix:
                failures.append(f"DUPLICATE DOI {doi}: {prev} vs {prefix}")
                continue
            seen_doi_prefix[doi] = prefix

        cache_key = f"{url}|{extract_year((e.get('source') or {}).get('date') or '')}|{((e.get('source') or {}).get('citation') or '').split(',')[0]}"
        if cache_key in verified_cache:
            ok, msg = verified_cache[cache_key]
        else:
            try:
                ok, msg = verify_entry(e)
            except Exception as exc:
                ok, msg = False, f"{cid}: 请求失败 {exc}"
            verified_cache[cache_key] = (ok, msg)
            time.sleep(0.12)

        if ok:
            ok_count += 1
            print(f"  [PASS] {cid}: {msg}")
        else:
            failures.append(msg)
            print(f"  [FAIL] {msg}", file=sys.stderr)

    print(f"\nVerify summary: passed={ok_count}/{len(entries)}, unique_dois={len(seen_doi_prefix)}, failed={len(failures)}")
    if failures:
        sys.exit(1)


if __name__ == "__main__":
    main()
