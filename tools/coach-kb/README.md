# 大队长知识库构建工具链（`tools/coach-kb/`）

本目录用于固化 XTraining App「大队长」知识包（`XTraining/Coach/coach-kb.json`）与同义词表（`XTraining/Coach/coach-synonyms.json`）的采集、转写、DOI 核验、去重与打包全流程。本目录不打进 iOS App 包体。

## 目录结构

```text
tools/coach-kb/
├── fetch_douyin.py    # 通过 TikHub 拉取博主最新公开作品与本人评论（读取环境变量 TIKHUB_API_KEY）
├── transcribe.py      # faster-whisper large-v3 中文转写 + 术语纠错，转写完自动删除临时音视频
├── verify_refs.py     # 向 Crossref / PubMed 逐条实查 paper/guide 的真实 DOI/PMID，失败即退出
├── build_kb.py        # 汇总 sources/ -> 三层去重 -> 校验 -> 输出 coach-kb.json 与 coach-synonyms.json
├── sources/           # 中间纯文本素材（json / jsonl）；严禁提交 mp4/音频或 API Key
└── README.md
```

## 运行步骤

### 1. 拉取博主最新公开作品与评论（可选，需要 TikHub Key）

```bash
export TIKHUB_API_KEY="你的_TIKHUB_API_KEY"
python3 tools/coach-kb/fetch_douyin.py --since 2026-11-26
```

### 2. 本地 GPU 转写并自动清理临时音视频

```bash
export HF_ENDPOINT="https://hf-mirror.com"
python3 tools/coach-kb/transcribe.py --model large-v3 --device cuda --compute-type int8_float16
```

### 3. 核验全部权威论文与指南 DOI

```bash
python3 tools/coach-kb/verify_refs.py
```

### 4. 一键去重、校验并生成 `coach-kb.json` 与 `coach-synonyms.json`

```bash
python3 tools/coach-kb/build_kb.py
```

生成后可再对最终产物运行一次全量出处复验：

```bash
python3 tools/coach-kb/verify_refs.py --kb XTraining/Coach/coach-kb.json
```
