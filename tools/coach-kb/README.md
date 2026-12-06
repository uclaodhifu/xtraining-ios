# 大队长循证知识库构建工具链（`tools/coach-kb/`）

本目录用于维护 X Training「大队长」（原创虚拟运动科学 AI 教练）的循证知识包（`XTraining/Coach/coach-kb.json`）与同义词表（`XTraining/Coach/coach-synonyms.json`）。所有内容均来自原创循证总结与经过核验的运动科学论文 / 权威指南，不采集或包含第三方博主视频与评论。

## 目录结构

```text
tools/coach-kb/
├── build_kb.py        # 汇总 sources/ -> 校验 -> 输出 coach-kb.json 与 coach-synonyms.json
├── verify_refs.py     # 向 Crossref / PubMed 逐条实查 paper/guide 的真实 DOI/PMID
├── sources/
│   ├── core_cards.json    # 原创循证核心知识卡（每条附权威来源）
│   ├── papers_legacy.json # 经典顶刊综述摘要（附 DOI）
│   └── papers_v6.json     # 扩展运动科学论文与指南（附 DOI/PMID）
└── README.md
```

## 运行步骤

```bash
python3 tools/coach-kb/verify_refs.py
python3 tools/coach-kb/build_kb.py
python3 tools/coach-kb/verify_refs.py --kb XTraining/Coach/coach-kb.json
```
