#!/usr/bin/env python3
"""
faster-whisper 中文口播转写 + 仅针对 ASR 同音错别字/专有名词的保守纠错。
转写完成后自动删除本地临时音视频文件（严禁向仓库提交任何 mp4/音频）。
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
from pathlib import Path

INITIAL_PROMPT = (
    "以下是中文运动科学与力量训练科普口播，常见术语：机械张力、RIR、RPE、拉长位、离心、向心、"
    "三角肌前束、中束、后束、背阔肌、斜方肌、腘绳肌、股四头肌、臀大肌、腓肠肌、比目鱼肌、"
    "小腿提踵、握力、前臂、力臂、单转点、多连杆、助力带、Versa Gripps、狼窝、肌肉播客、"
    "减载周、渐进超负荷、顶组、减负组、身体重组、同期训练、肌酸、咖啡因、乳清蛋白、无痛训练。"
)

# 仅修正明确无歧义的 ASR 同音错字/术语错写，绝不改写原意、绝不添加原文没有的内容
ASR_TERM_FIXES: list[tuple[str, str]] = [
    ("师弟夫", "史蒂夫"),
    ("史迪夫", "史蒂夫"),
    ("肌肥打", "肌肥大"),
    ("背脯肌", "背阔肌"),
    ("背括肌", "背阔肌"),
    ("国绳肌", "腘绳肌"),
    ("国神肌", "腘绳肌"),
    ("郭绳肌", "腘绳肌"),
    ("股四头鸡", "股四头肌"),
    ("三脚肌", "三角肌"),
    ("斜防肌", "斜方肌"),
    ("滑船", "划船"),
    ("歪举", "弯举"),
    ("万举", "弯举"),
    ("卧推架子", "卧推架"),
    ("离新", "离心"),
    ("向新", "向心"),
    ("肌酸冲击", "肌酸冲击"),
    ("肌肉博客", "肌肉播客"),
    ("朗窝", "狼窝"),
    ("狼卧", "狼窝"),
    ("机械章力", "机械张力"),
    ("机械涨力", "机械张力"),
    ("检载周", "减载周"),
    ("减灾周", "减载周"),
    ("提重", "提踵"),
    ("比目于肌", "比目鱼肌"),
    ("非肠肌", "腓肠肌"),
    ("飞肠肌", "腓肠肌"),
]


def fix_asr_terms(text: str) -> str:
    out = re.sub(r"[ \t]+", " ", text or "").strip()
    for wrong, right in ASR_TERM_FIXES:
        out = out.replace(wrong, right)
    return out


def setup_cuda_dlls() -> None:
    """Register pip-installed nvidia cublas/cudnn DLL dirs on Windows and patch av.open metadata_errors."""
    if os.name == "nt":
        for sp in sys.path:
            nv = Path(sp) / "nvidia"
            if nv.exists():
                for sub in ("cublas/bin", "cudnn/bin", "cuda_runtime/bin"):
                    d = nv / sub
                    if d.exists():
                        os.add_dll_directory(str(d))
                        os.environ["PATH"] = str(d) + os.pathsep + os.environ.get("PATH", "")
    try:
        import av

        orig_open = av.open

        def patched_open(*args, **kwargs):
            kwargs.pop("metadata_errors", None)
            return orig_open(*args, **kwargs)

        av.open = patched_open
    except Exception:
        pass


def main() -> None:
    parser = argparse.ArgumentParser(description="faster-whisper 转写并自动清理临时音视频")
    parser.add_argument("--meta", default=str(Path(__file__).resolve().parent / "_tmp_fetched.json"))
    parser.add_argument("--out", default=str(Path(__file__).resolve().parent / "sources" / "douyin_videos_v6.jsonl"))
    parser.add_argument("--model", default="large-v3", help="faster-whisper 模型名（默认 large-v3）")
    parser.add_argument("--device", default="cuda")
    parser.add_argument("--compute-type", default="int8_float16")
    parser.add_argument("--keep-media", action="store_true", help="调试用；默认转写后立即删除音视频")
    args = parser.parse_args()

    meta_path = Path(args.meta)
    if not meta_path.exists():
        raise SystemExit(f"找不到 {meta_path}，请先运行 fetch_douyin.py")

    payload = json.loads(meta_path.read_text(encoding="utf-8"))
    items = payload.get("fetched") or []
    if not items:
        print("没有待转写的新视频。")
        return

    os.environ.setdefault("HF_ENDPOINT", "https://hf-mirror.com")
    setup_cuda_dlls()
    from faster_whisper import WhisperModel

    print(f"[transcribe] loading faster-whisper {args.model} ({args.device}/{args.compute_type})...", flush=True)
    model = WhisperModel(args.model, device=args.device, compute_type=args.compute_type)

    out_path = Path(args.out)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    existing: dict[str, dict] = {}
    if out_path.exists():
        for ln in out_path.read_text(encoding="utf-8").splitlines():
            if ln.strip():
                obj = json.loads(ln)
                existing[str(obj["aweme_id"])] = obj

    for it in items:
        aid = str(it["aweme_id"])
        mp = Path(it["media_path"])
        if not mp.exists():
            print(f"  MISSING media: {mp}", flush=True)
            continue
        try:
            segs, _ = model.transcribe(
                str(mp),
                language="zh",
                vad_filter=True,
                initial_prompt=INITIAL_PROMPT,
                beam_size=5,
            )
            raw_text = "\n".join(s.text.strip() for s in segs if s.text.strip())
            clean_text = fix_asr_terms(raw_text)
            existing[aid] = {
                "aweme_id": aid,
                "desc": it.get("desc", ""),
                "create_date": it.get("create_date", ""),
                "duration_sec": it.get("duration_sec", 0),
                "digg_count": it.get("digg_count", 0),
                "comment_count": it.get("comment_count", 0),
                "text": clean_text,
            }
            print(f"  OK {aid}: {len(clean_text)} chars ({it.get('desc','')[:30]})", flush=True)
        except Exception as exc:
            print(f"  FAIL {aid}: {exc}", flush=True)
        finally:
            if not args.keep_media and mp.exists():
                try:
                    mp.unlink()
                except OSError:
                    pass

    with out_path.open("w", encoding="utf-8") as fh:
        for obj in sorted(existing.values(), key=lambda x: x.get("create_date", ""), reverse=True):
            fh.write(json.dumps(obj, ensure_ascii=False) + "\n")

    # Clean up temporary folder & meta file if empty
    if not args.keep_media:
        tmp_dir = Path(__file__).resolve().parent / "_tmp_media"
        if tmp_dir.exists():
            for f in tmp_dir.glob("*"):
                try:
                    f.unlink()
                except OSError:
                    pass
            try:
                tmp_dir.rmdir()
            except OSError:
                pass
    print(f"[transcribe] saved {len(existing)} videos to {out_path}")


if __name__ == "__main__":
    main()
