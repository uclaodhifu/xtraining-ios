#!/usr/bin/env python3
"""只读：看 App Store 版本、商店资料、截图、审核备注和年龄分级填到哪一步。
审核备注和演示账号可能有密钥，只打印填没填，不打印内容。"""
import json, os, re, time, urllib.request, urllib.error
import jwt  # PyJWT

KEY = open(os.environ["ASC_KEY_PATH"]).read()
API = "https://api.appstoreconnect.apple.com/v1"


def get(path):
    now = int(time.time())
    tok = jwt.encode({"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"},
                     KEY, algorithm="ES256", headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"})
    req = urllib.request.Request(API + path, headers={"Authorization": "Bearer " + tok})
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            return json.loads(r.read())
    except urllib.error.HTTPError as e:
        print(f"!! {path.split('?')[0]} {e.code} {e.read().decode(errors='replace')[:200]}")
        return {"data": []}


app = get(f"/apps?filter[bundleId]={os.environ['APP_BUNDLE_ID']}")["data"][0]
A = app["id"]
print("APP", A, app["attributes"].get("name"), "主语言", app["attributes"].get("primaryLocale"))

for v in get(f"/apps/{A}/appStoreVersions?limit=5")["data"]:
    a = v["attributes"]
    print(f"\n== 版本 {a.get('versionString')} 状态 {a.get('appStoreState')} / {a.get('appVersionState')} 发布方式 {a.get('releaseType')} 版权 {a.get('copyright')}")
    b = get(f"/appStoreVersions/{v['id']}/build").get("data")
    print("  构建", b and b["attributes"].get("version"))
    for loc in get(f"/appStoreVersions/{v['id']}/appStoreVersionLocalizations")["data"]:
        x = loc["attributes"]
        print("  语言", x["locale"], {k: (len(x[k]) if x.get(k) else None) for k in ("description", "keywords", "whatsNew", "promotionalText")},
              "支持", x.get("supportUrl"), "营销", x.get("marketingUrl"))
        print("    关键词:", x.get("keywords"))
        print("    描述:", json.dumps(x.get("description"), ensure_ascii=False))
        for st in get(f"/appStoreVersionLocalizations/{loc['id']}/appScreenshotSets")["data"]:
            n = len(get(f"/appScreenshotSets/{st['id']}/appScreenshots")["data"])
            print("    截图", st["attributes"]["screenshotDisplayType"], n)
    d = get(f"/appStoreVersions/{v['id']}/appStoreReviewDetail").get("data")
    if d:
        x = d["attributes"]
        print("  审核信息已填:", {k: bool(x.get(k)) for k in ("contactFirstName", "contactPhone", "contactEmail", "demoAccountName", "demoAccountPassword", "notes")},
              "需要演示账号", x.get("demoAccountRequired"), "备注字数", len(x.get("notes") or ""))
        for line in (x.get("notes") or "").splitlines():
            secret = re.search(r"pass|key|code|token|密码|密钥|码|@|\d{6}|[A-Za-z0-9_-]{20}", line, re.I)
            print("    |", "（这行可能有密钥，不显示）" if secret else line)
    else:
        print("  审核信息: 没有")

for info in get(f"/apps/{A}/appInfos")["data"]:
    print("\n== App 信息", info["attributes"].get("appStoreState"), info["attributes"].get("state"), "年龄", info["attributes"].get("appStoreAgeRating"))
    for loc in get(f"/appInfos/{info['id']}/appInfoLocalizations")["data"]:
        x = loc["attributes"]
        print("  ", x["locale"], x.get("name"), "|", x.get("subtitle"), "|", x.get("privacyPolicyUrl"))
    ar = get(f"/appInfos/{info['id']}/ageRatingDeclaration").get("data")
    if ar:
        print("  年龄分级:", json.dumps(ar["attributes"], ensure_ascii=False))

print("\n== 审核提交")
for s in get(f"/reviewSubmissions?filter[app]={A}&limit=5")["data"]:
    print("  ", s["attributes"])
av = get(f"/apps/{A}/appAvailabilityV2").get("data")
if av:
    print("上架地区 自动加新地区:", av["attributes"])
