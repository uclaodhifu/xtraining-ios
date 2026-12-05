#!/usr/bin/env python3
"""
抖音博主公开作品与评论采集工具（仅采集指定博主本人公开作品与本人回复）。
TikHub Key 必须通过环境变量 TIKHUB_API_KEY 提供，严禁写进代码或仓库。
"""

from __future__ import annotations

import argparse
import datetime
import json
import os
import time
import urllib.parse
import urllib.request
from pathlib import Path

DEFAULT_SEC_UID = "MS4wLjABAAAANi5WHZDIoz-QPAZVkYohioIl6hJx-xZKTqO2i5jKl1o"
BASE_API = "https://api.tikhub.io/api/v1/douyin/app/v3"


def api_get(endpoint: str, params: dict[str, str], api_key: str) -> dict:
    url = f"{BASE_API}/{endpoint}?{urllib.parse.urlencode(params)}"
    last_exc: Exception | None = None
    for attempt in range(3):
        try:
            req = urllib.request.Request(
                url,
                headers={"Authorization": f"Bearer {api_key.strip()}", "User-Agent": "XTrainingCoachKB/6.0"},
            )
            with urllib.request.urlopen(req, timeout=25) as resp:
                return json.loads(resp.read().decode("utf-8"))
        except Exception as exc:
            last_exc = exc
            time.sleep(0.8 * (attempt + 1))
    raise last_exc or RuntimeError("api_get failed")


def fetch_recent_posts(sec_uid: str, api_key: str, pages: int = 2) -> list[dict]:
    items: list[dict] = []
    seen: set[str] = set()
    cursor = "0"
    for _ in range(pages):
        data = api_get(
            "fetch_user_post_videos",
            {"sec_user_id": sec_uid, "max_cursor": cursor, "count": "20"},
            api_key,
        )
        d = data.get("data") or {}
        for a in d.get("aweme_list") or []:
            aid = str(a.get("aweme_id") or "")
            if not aid or aid in seen:
                continue
            seen.add(aid)
            st = a.get("statistics") or {}
            ct = int(a.get("create_time") or 0)
            dt = datetime.datetime.fromtimestamp(ct).strftime("%Y-%m-%d") if ct else ""
            items.append(
                {
                    "aweme_id": aid,
                    "desc": (a.get("desc") or "").strip(),
                    "create_time": ct,
                    "create_date": dt,
                    "duration_sec": round(int((a.get("video") or {}).get("duration") or 0) / 1000.0, 1),
                    "digg_count": int(st.get("digg_count") or 0),
                    "comment_count": int(st.get("comment_count") or 0),
                }
            )
        if not d.get("has_more"):
            break
        cursor = str(d.get("max_cursor") or "0")
        if cursor == "0":
            break
        time.sleep(0.4)
    return items


def extract_media_urls(aweme: dict) -> list[str]:
    urls: list[str] = []
    video = aweme.get("video") or {}
    # 优先选最低码率的 bit_rate 流（只做语音转写，体积小下载快）
    bit_rates = sorted(
        video.get("bit_rate") or [],
        key=lambda br: int((br.get("play_addr") or {}).get("data_size") or br.get("bit_rate") or 10**12),
    )
    for br in bit_rates:
        u = (br.get("play_addr") or {}).get("url_list") or []
        urls.extend(u)
    for key in ("play_addr_h264", "play_addr", "download_addr"):
        u = (video.get(key) or {}).get("url_list") or []
        urls.extend(u)
    seen: set[str] = set()
    out: list[str] = []
    for u in urls:
        if u and u not in seen:
            seen.add(u)
            out.append(u)
    return out


def download_media(aweme_id: str, out_dir: Path, api_key: str) -> tuple[Path | None, dict, str]:
    """Fetch fresh media URL via fetch_one_video and download directly (bypassing local proxy for CN CDN)."""
    detail = api_get("fetch_one_video", {"aweme_id": aweme_id}, api_key)
    aweme = (detail.get("data") or {}).get("aweme_detail") or {}
    if not aweme:
        return None, {}, "empty_aweme_detail"

    st = aweme.get("statistics") or {}
    ct = int(aweme.get("create_time") or 0)
    meta = {
        "aweme_id": aweme_id,
        "desc": (aweme.get("desc") or "").strip(),
        "create_date": datetime.datetime.fromtimestamp(ct).strftime("%Y-%m-%d") if ct else "",
        "duration_sec": round(int((aweme.get("video") or {}).get("duration") or 0) / 1000.0, 1),
        "digg_count": int(st.get("digg_count") or 0),
        "comment_count": int(st.get("comment_count") or 0),
    }

    urls = extract_media_urls(aweme)
    if not urls:
        return None, meta, "no_media_url"

    out_dir.mkdir(parents=True, exist_ok=True)
    target = out_dir / f"{aweme_id}.mp4"
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    last_err = "unknown"
    for u in urls[:8]:
        if "experiment" in u:
            continue
        try:
            req = urllib.request.Request(
                u,
                headers={
                    "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/126.0.0.0 Safari/537.36",
                    "Referer": "https://www.douyin.com/",
                },
            )
            t_start = time.time()
            chunks = []
            total_bytes = 0
            with opener.open(req, timeout=15) as resp:
                while True:
                    buf = resp.read(262144)
                    if not buf:
                        break
                    chunks.append(buf)
                    total_bytes += len(buf)
                    if time.time() - t_start > 40:
                        raise TimeoutError(f"download_too_slow_{total_bytes}")
            if total_bytes < 8192:
                last_err = f"too_small_{total_bytes}"
                continue
            target.write_bytes(b"".join(chunks))
            return target, meta, f"ok_{round(total_bytes/1048576, 1)}MB_{round(time.time()-t_start, 1)}s"
        except Exception as exc:
            last_err = str(exc)[:120]
    return None, meta, last_err


def fetch_author_comments(aweme_id: str, video_title: str, video_date: str, sec_uid: str, api_key: str) -> list[dict]:
    """Fetch top-level comments & replies authored by the creator (matching sec_uid)."""
    replies: list[dict] = []
    seen_cids: set[str] = set()
    cursor = "0"
    for _ in range(3):
        try:
            res = api_get(
                "fetch_video_comments",
                {"aweme_id": aweme_id, "cursor": cursor, "count": "30"},
                api_key,
            )
        except Exception:
            break
        d = res.get("data") or {}
        comments = d.get("comments") or []
        if not comments:
            break
        for c in comments:
            cid = str(c.get("cid") or "")
            c_sec = ((c.get("user") or {}).get("sec_uid") or "").strip()
            c_text = (c.get("text") or "").strip()
            if c_sec == sec_uid and cid and cid not in seen_cids and len(c_text) >= 4:
                seen_cids.add(cid)
                replies.append(
                    {
                        "cid": cid,
                        "aweme_id": aweme_id,
                        "video_title": video_title,
                        "video_date": video_date,
                        "parent_text": "",
                        "author_text": c_text,
                        "digg_count": int(c.get("digg_count") or 0),
                    }
                )
            # Check sub-replies when comment has replies
            if int(c.get("reply_comment_total") or 0) > 0:
                sub_list = c.get("reply_comment") or []
                if not sub_list:
                    try:
                        sres = api_get(
                            "fetch_video_comment_replies",
                            {"item_id": aweme_id, "comment_id": cid, "cursor": "0", "count": "20"},
                            api_key,
                        )
                        sub_list = (sres.get("data") or {}).get("comments") or []
                        time.sleep(0.25)
                    except Exception:
                        sub_list = []
                for sc in sub_list:
                    scid = str(sc.get("cid") or "")
                    sc_sec = ((sc.get("user") or {}).get("sec_uid") or "").strip()
                    sc_text = (sc.get("text") or "").strip()
                    if sc_sec == sec_uid and scid and scid not in seen_cids and len(sc_text) >= 4:
                        seen_cids.add(scid)
                        replies.append(
                            {
                                "cid": scid,
                                "aweme_id": aweme_id,
                                "video_title": video_title,
                                "video_date": video_date,
                                "parent_text": c_text,
                                "author_text": sc_text,
                                "digg_count": int(sc.get("digg_count") or 0),
                            }
                        )
        if not d.get("has_more"):
            break
        cursor = str(d.get("cursor") or "0")
        time.sleep(0.3)
    return replies


def main() -> None:
    parser = argparse.ArgumentParser(description="拉取博主最新抖音公开作品及本人评论回复")
    parser.add_argument("--sec-uid", default=DEFAULT_SEC_UID)
    parser.add_argument("--since", default="2026-11-26", help="按发布日期过滤 YYYY-MM-DD（含当天）")
    parser.add_argument("--ids", nargs="*", default=[], help="额外指定要下载的作品 aweme_id 列表")
    parser.add_argument("--skip-download", nargs="*", default=[], help="跳过媒体下载仅拉评论的 aweme_id")
    parser.add_argument("--pages", type=int, default=2, help="拉取主页列表页数")
    parser.add_argument("--out-media", default=str(Path(__file__).resolve().parent / "_tmp_media"))
    parser.add_argument("--out-meta", default=str(Path(__file__).resolve().parent / "_tmp_fetched.json"))
    parser.add_argument("--out-comments", default=str(Path(__file__).resolve().parent / "sources" / "douyin_comments_v6.jsonl"))
    args = parser.parse_args()

    api_key = os.environ.get("TIKHUB_API_KEY", "").strip()
    if not api_key:
        raise SystemExit("ERROR: 请先设置环境变量 TIKHUB_API_KEY（严禁写进代码）。")

    posts = fetch_recent_posts(args.sec_uid, api_key, pages=args.pages)
    target_ids: list[str] = []
    for p in posts:
        if p["create_date"] >= args.since:
            target_ids.append(p["aweme_id"])
    for aid in args.ids:
        if aid not in target_ids:
            target_ids.append(aid)

    media_dir = Path(args.out_media)
    fetched: list[dict] = []
    failed: list[dict] = []
    all_comments: list[dict] = []

    skip_dl = set(args.skip_download)
    for aid in target_ids:
        print(f"[fetch] processing {aid}...", flush=True)
        if aid in skip_dl:
            detail = api_get("fetch_one_video", {"aweme_id": aid}, api_key)
            aweme = (detail.get("data") or {}).get("aweme_detail") or {}
            ct = int(aweme.get("create_time") or 0)
            meta = {
                "desc": (aweme.get("desc") or "").strip(),
                "create_date": datetime.datetime.fromtimestamp(ct).strftime("%Y-%m-%d") if ct else "",
            }
            print(f"  SKIP_DL (already transcribed): {aid}", flush=True)
        else:
            path, meta, status = download_media(aid, media_dir, api_key)
            if path is not None:
                fetched.append({"aweme_id": aid, "media_path": str(path), **meta})
                print(f"  OK ({status}): {meta.get('create_date')} {meta.get('desc','')[:36]}", flush=True)
            else:
                failed.append({"aweme_id": aid, "reason": status, **meta})
                print(f"  SKIP ({status}): {aid}", flush=True)
        cmts = fetch_author_comments(
            aid, meta.get("desc", ""), meta.get("create_date", ""), args.sec_uid, api_key
        )
        print(f"  comments={len(cmts)}", flush=True)
        all_comments.extend(cmts)
        time.sleep(0.3)

    meta_out = Path(args.out_meta)
    meta_out.parent.mkdir(parents=True, exist_ok=True)
    meta_out.write_text(
        json.dumps({"fetched": fetched, "failed": failed}, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )

    if all_comments:
        cmt_out = Path(args.out_comments)
        cmt_out.parent.mkdir(parents=True, exist_ok=True)
        existing_cids: set[str] = set()
        if cmt_out.exists():
            for line in cmt_out.read_text(encoding="utf-8").splitlines():
                if line.strip():
                    existing_cids.add(str(json.loads(line).get("cid") or ""))
        with cmt_out.open("a", encoding="utf-8") as fh:
            for r in all_comments:
                if r["cid"] not in existing_cids:
                    existing_cids.add(r["cid"])
                    fh.write(json.dumps(r, ensure_ascii=False) + "\n")

    print(f"Done: fetched={len(fetched)}, failed={len(failed)}, author_comments={len(all_comments)}")


if __name__ == "__main__":
    main()
