#!/usr/bin/env python3
"""上传后：等苹果处理完 → 填出口合规 → 写 zh-Hans/en-US 测试说明 → 加进测试群组 → 按需提交外部测试审核。
所有步骤失败都只打印警告，不让整个任务失败（构建已经上传成功）。"""
import json, os, sys, time, urllib.request, urllib.error
import jwt  # PyJWT

KEY_ID = os.environ["ASC_KEY_ID"]; ISSUER = os.environ["ASC_ISSUER_ID"]
KEY = open(os.environ["ASC_KEY_PATH"]).read()
BUNDLE = os.environ["APP_BUNDLE_ID"]; BUILD_NO = os.environ["BUILD_NO"]
NOTES = (os.environ.get("NOTES") or "").strip()[:3900] or "日常更新与修复"
INTERNAL = os.environ.get("INTERNAL") == "true"
EXTERNAL = os.environ.get("EXTERNAL") == "true"
# 只有 external=true 才发外部组。送审 App Store 的包（两个都关）没有饮食、大队长等功能，不能推给外部测试者。
ALLOW_EXTERNAL = EXTERNAL
API = "https://api.appstoreconnect.apple.com/v1"

def token():
    now = int(time.time())
    return jwt.encode({"iss": ISSUER, "iat": now, "exp": now + 1100, "aud": "appstoreconnect-v1"},
                      KEY, algorithm="ES256", headers={"kid": KEY_ID, "typ": "JWT"})

def call(method, path, body=None, retries=4):
    payload = json.dumps(body).encode() if body is not None else None
    last_err = None
    for attempt in range(1, retries + 1):
        req = urllib.request.Request(
            API + path,
            method=method,
            data=payload,
            headers={"Authorization": "Bearer " + token(), "Content-Type": "application/json"},
        )
        try:
            with urllib.request.urlopen(req, timeout=60) as r:
                t = r.read()
                return r.status, (json.loads(t) if t else {})
        except urllib.error.HTTPError as e:
            t = e.read().decode(errors="replace")
            if e.code >= 500 and attempt < retries:
                print(f"API {method} {path} 返回 {e.code}，第 {attempt} 次重试…")
                time.sleep(attempt * 5)
                continue
            return e.code, {"error": t[:600]}
        except (TimeoutError, urllib.error.URLError, OSError) as e:
            last_err = str(e)
            if attempt < retries:
                print(f"API {method} {path} 网络异常 ({last_err})，第 {attempt} 次重试…")
                time.sleep(attempt * 5)
                continue
    return 0, {"error": last_err or "network timeout"}

def warn(msg): print("::warning::" + msg)

s, r = call("GET", f"/apps?filter[bundleId]={BUNDLE}")
if s != 200 or not r.get("data"):
    warn(f"找不到 App {BUNDLE}: {s} {r}"); sys.exit(0)
app = r["data"][0]["id"]

# 1. 等构建处理完（最多 45 分钟）
build = None
for i in range(90):
    s, r = call("GET", f"/builds?filter[app]={app}&filter[version]={BUILD_NO}&limit=1")
    if s == 200 and r.get("data"):
        b = r["data"][0]; st = b["attributes"].get("processingState")
        print(f"构建 {BUILD_NO}: {st}")
        if st == "VALID": build = b["id"]; break
        if st in ("FAILED", "INVALID"): warn(f"苹果处理失败: {st}"); sys.exit(0)
    else:
        print(f"还没看到构建 {BUILD_NO}（{s}）")
    time.sleep(30)
if not build: warn("等待苹果处理超时，请在 App Store Connect 手动分发"); sys.exit(0)

# 2. 出口合规（usesNonExemptEncryption = false）
s, r = call("PATCH", f"/builds/{build}", {"data": {"type": "builds", "id": build,
     "attributes": {"usesNonExemptEncryption": False}}})
print(f"出口合规设置: {s}") if s < 300 else warn(f"出口合规设置失败: {s} {r}")

# 3. 测试说明（zh-Hans 与 en-US 都写入）
s, r = call("GET", f"/builds/{build}/betaBuildLocalizations")
have = {x["attributes"]["locale"]: x["id"] for x in r.get("data", [])} if s == 200 else {}
for loc in ("zh-Hans", "en-US"):
    if loc in have:
        s, r = call("PATCH", f"/betaBuildLocalizations/{have[loc]}", {"data": {"type": "betaBuildLocalizations",
              "id": have[loc], "attributes": {"whatsNew": NOTES}}})
    else:
        s, r = call("POST", "/betaBuildLocalizations", {"data": {"type": "betaBuildLocalizations",
              "attributes": {"locale": loc, "whatsNew": NOTES},
              "relationships": {"build": {"data": {"type": "builds", "id": build}}}}})
    print(f"测试说明 {loc}: {s}") if s < 300 else warn(f"测试说明 {loc} 失败: {s} {r}")

# 4. 加进测试群组（ALLOW_EXTERNAL 为 True 时包含现有外部测试组 isInternalGroup == false）
s, r = call("GET", f"/apps/{app}/betaGroups?limit=50")
groups = r.get("data", []) if s == 200 else []
external_groups = []
for g in groups:
    a = g["attributes"]; name = a.get("name") or g["id"]
    is_internal_group = bool(a.get("isInternalGroup"))
    if not ALLOW_EXTERNAL and not is_internal_group:
        print(f"external=false，跳过外部群组 {name}")
        continue
    if a.get("publicLinkEnabled") and a.get("publicLink"):
        print(f"公开测试链接 {name}: {a['publicLink']}")
    if is_internal_group and a.get("hasAccessToAllBuilds"):
        print(f"内部群组 {name}: 自动获得所有构建"); continue
    s, r = call("POST", f"/betaGroups/{g['id']}/relationships/builds",
                {"data": [{"type": "builds", "id": build}]})
    if s < 300:
        print(f"加入群组 {name} (internal={is_internal_group}): {s}")
        if not is_internal_group:
            external_groups.append(name)
    else:
        warn(f"加入群组 {name} 失败: {s} {r}")

# 5. 提交外部测试审核并查询最终审核状态
review_state = "NOT_SUBMITTED"
if ALLOW_EXTERNAL and external_groups:
    s, r = call("POST", "/betaAppReviewSubmissions",
                {"data": {"type": "betaAppReviewSubmissions",
                          "relationships": {"build": {"data": {"type": "builds", "id": build}}}}})
    if s < 300:
        review_state = (r.get("data", {}).get("attributes", {}).get("betaReviewState")) or "SUBMITTED"
        print(f"提交外部测试审核: {s} ({review_state})")
    else:
        warn(f"提交外部测试审核返回 {s}: {r}")
        # 查一下是否已处于审核中或免审状态
        gs, gr = call("GET", f"/builds/{build}/betaAppReviewSubmission")
        if gs == 200 and gr.get("data"):
            review_state = gr["data"].get("attributes", {}).get("betaReviewState") or f"HTTP_{s}"
            print(f"当前外部审核状态: {review_state}")
        else:
            # 同样检查 build 的 betaAppReviewSubmission 详情或 buildAudienceType
            review_state = f"HTTP_{s}"
elif not ALLOW_EXTERNAL:
    print("external=false：没有发给外部测试组，也没有提交外部测试审核")
else:
    print("未找到外部测试组（isInternalGroup=false）")

print("=== TESTFLIGHT_SUMMARY ===")
print(f"BUILD_NO={BUILD_NO}")
print(f"INTERNAL={INTERNAL}")
print(f"EXTERNAL={EXTERNAL}")
print(f"EXTERNAL_GROUPS={', '.join(external_groups) if external_groups else 'NONE'}")
print(f"BETA_REVIEW_STATE={review_state}")
print("完成")
