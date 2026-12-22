# X Training（iOS）

## 界面
- 界面改动先读 `specs/ui-rules.md`，不用已否掉的方向。
- 新文案必须同时有 en 和 zh-Hans。

## 编译与测试
- 没有本地 Mac：编译和测试走 GitHub Actions。
- 单元测试只能手动触发（`tests.yml`），一次 15–25 分钟：改完一批再跑，不要每个小改动都跑。
- 测试失败就停下报告，不跳过、不禁用测试。

## 分工
- 大队长（AI 教练）功能：反重力（Antigravity）写代码，Claude 出实施计划，做完后按计划末尾的清单验收。

## 合并
- `Localizable.xcstrings` 冲突用三方 JSON 合并，不手改冲突标记；两边改了同一词条时问我。

## 发布（`testflight.yml`，手动触发）
- 发 TestFlight：`internal` 和 `external` 都开。
- 送审 App Store：两个都关。
