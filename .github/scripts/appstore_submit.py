#!/usr/bin/env python3
"""App Store 送审：
prepare  建新版本，填中英文资料、截图、审核备注、年龄分级；给了构建号就挂上。不提交，可以反复跑。
attach   只挂构建，别的不动。
submit   检查齐全后提交审核。审核备注里还有 [PASTE 就停下。
审核备注由用户在网页上填密钥，已有内容时绝不覆盖，也不打印。"""
import hashlib, json, os, pathlib, sys, time, urllib.request, urllib.error
import jwt  # PyJWT

STEP = sys.argv[1]
KEY = open(os.environ["ASC_KEY_PATH"]).read()
VERSION = os.environ["VERSION"]
BUILD_NO = os.environ.get("BUILD_NO", "").strip()
DOCS = pathlib.Path("docs/appstore") / VERSION
SHOTS = pathlib.Path(os.environ.get("SHOTS_DIR", "shots"))
API = "https://api.appstoreconnect.apple.com/v1"
MARK = "[PASTE"
EDITABLE = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "INVALID_BINARY"}
DEVICES = {"iphone-6.9": "APP_IPHONE_67", "iphone-6.3": "APP_IPHONE_61", "ipad-13": "APP_IPAD_PRO_3GEN_129",
           "watch-46": "APP_WATCH_SERIES_10"}
LANGS = {"en-US": "en", "zh-Hans": "zh-Hans"}
SCREENS = ["01-home", "02x-focus", "01-diet-v4-today", "10-supplements", "05-body", "03-progress", "03-exlib"]
# iPad 用的是大队长关掉之前拍的图：首页和补剂页等重拍后再加回来
SCREENS_IPAD = ["02x-focus", "01-diet-v4-today", "05-body", "03-progress", "03-exlib"]
SCREENS_WATCH = ["01-live", "02-sports"]


def stop(msg):
    print("::error::" + msg)
    sys.exit(1)


def call(method, path, body=None):
    for attempt in range(4):
        now = int(time.time())
        tok = jwt.encode({"iss": os.environ["ASC_ISSUER_ID"], "iat": now - 30, "exp": now + 600, "aud": "appstoreconnect-v1"},
                         KEY, algorithm="ES256", headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"})
        req = urllib.request.Request(API + path, method=method,
                                     data=json.dumps(body).encode() if body is not None else None,
                                     headers={"Authorization": "Bearer " + tok, "Content-Type": "application/json"})
        try:
            with urllib.request.urlopen(req, timeout=60) as r:
                t = r.read()
                return json.loads(t) if t else {}
        except urllib.error.HTTPError as e:
            t = e.read().decode(errors="replace")
            # 苹果偶尔对有效的 token 回 401；401 的请求没有执行，重发是安全的
            if (e.code == 401 or (e.code >= 500 and method == "GET")) and attempt < 3:
                time.sleep(3 * (attempt + 1))
                continue
            stop(f"{method} {path.split('?')[0]} 返回 {e.code}: {t[:6000]}")


def node(kind, attrs=None, rel=None, id=None):
    d = {"type": kind}
    if id: d["id"] = id
    if attrs: d["attributes"] = attrs
    if rel: d["relationships"] = {k: {"data": {"type": t, "id": i}} for k, (t, i) in rel.items()}
    return {"data": d}


def text(name):
    p = DOCS / name
    return p.read_text(encoding="utf-8").strip() if p.exists() else None


APP = call("GET", f"/apps?filter[bundleId]={os.environ['APP_BUNDLE_ID']}")["data"][0]["id"]


def versions():
    return call("GET", f"/apps/{APP}/appStoreVersions?filter[platform]=IOS&limit=10")["data"]


def current():
    v = next((v for v in versions() if v["attributes"]["versionString"] == VERSION), None)
    if v and v["attributes"]["appVersionState"] not in EDITABLE:
        stop(f"{VERSION} 现在是 {v['attributes']['appVersionState']}，不能改")
    return v


def upload(shot_set, path):
    data = path.read_bytes()
    s = call("POST", "/appScreenshots", node("appScreenshots", {"fileName": path.name, "fileSize": len(data)},
             {"appScreenshotSet": ("appScreenshotSets", shot_set)}))["data"]
    for op in s["attributes"]["uploadOperations"]:
        req = urllib.request.Request(op["url"], method=op["method"], data=data[op["offset"]:op["offset"] + op["length"]],
                                     headers={h["name"]: h["value"] for h in op["requestHeaders"]})
        urllib.request.urlopen(req, timeout=120).read()
    call("PATCH", f"/appScreenshots/{s['id']}", node("appScreenshots",
         {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}, id=s["id"]))
    return s["id"]


def prepare():
    v = current()
    if not v:
        live = versions()[0]["attributes"]
        v = call("POST", "/appStoreVersions", node("appStoreVersions",
                 {"platform": "IOS", "versionString": VERSION, "releaseType": "AFTER_APPROVAL",
                  "copyright": live.get("copyright")}, {"app": ("apps", APP)}))["data"]
        print("新建版本", VERSION)
    vid = v["id"]

    locs = {x["attributes"]["locale"]: x for x in call("GET", f"/appStoreVersions/{vid}/appStoreVersionLocalizations")["data"]}
    for lang, folder in LANGS.items():
        fields = {k: text(f"{lang}.{k}.txt") for k in ("description", "keywords", "promotionalText", "whatsNew")}
        loc = locs[lang]
        call("PATCH", f"/appStoreVersionLocalizations/{loc['id']}",
             node("appStoreVersionLocalizations", {k: x for k, x in fields.items() if x}, id=loc["id"]))
        print("资料", lang, "已填")
        sets = {s["attributes"]["screenshotDisplayType"]: s["id"]
                for s in call("GET", f"/appStoreVersionLocalizations/{loc['id']}/appScreenshotSets")["data"]}
        for device, kind in DEVICES.items():
            files = [SHOTS / f"shots-{device}" / folder / device / f"{n}.png" for n in {"ipad-13": SCREENS_IPAD, "watch-46": SCREENS_WATCH}.get(device, SCREENS)]
            missing = [str(f) for f in files if not f.exists()]
            if missing: stop(f"少截图 {missing}")
            sid = sets.get(kind) or call("POST", "/appScreenshotSets", node("appScreenshotSets",
                  {"screenshotDisplayType": kind},
                  {"appStoreVersionLocalization": ("appStoreVersionLocalizations", loc["id"])}))["data"]["id"]
            have = call("GET", f"/appScreenshotSets/{sid}/appScreenshots?limit=20")["data"]
            want = [(f.name, hashlib.md5(f.read_bytes()).hexdigest()) for f in files]
            if [(h["attributes"]["fileName"], h["attributes"]["sourceFileChecksum"]) for h in have] == want:
                print("截图", lang, device, "没变")
                continue
            # 只删这个新版本草稿里的旧图，线上版本的不受影响
            for h in have: call("DELETE", f"/appScreenshots/{h['id']}")
            ids = [upload(sid, f) for f in files]
            call("PATCH", f"/appScreenshotSets/{sid}/relationships/appScreenshots",
                 {"data": [{"type": "appScreenshots", "id": i} for i in ids]})
            print("截图", lang, device, len(ids), "张")

    d = call("GET", f"/appStoreVersions/{vid}/appStoreReviewDetail").get("data")
    # 有备注而且不是上一版带过来的，就当用户改过，不覆盖
    old_notes = call("GET", f"/appStoreVersions/{next(x for x in versions() if x['id'] != vid)['id']}/appStoreReviewDetail")["data"]["attributes"].get("notes")
    now_notes = d["attributes"].get("notes") if d else None
    if now_notes and MARK in now_notes and ("COACH (AI chat)" in now_notes or "RESTORE WITH SYNC CODE" in now_notes):
        # 这版不带大队长和同步码找回：还留着 [PASTE] 的旧备注整段换成新的
        call("PATCH", f"/appStoreReviewDetails/{d['id']}", node("appStoreReviewDetails", {"notes": text("review-notes.txt")}, id=d["id"]))
        print("审核备注换成不带大队长和同步码的版本")
    elif now_notes and now_notes != old_notes:
        print("审核备注已有，不动")
    elif d:
        call("PATCH", f"/appStoreReviewDetails/{d['id']}", node("appStoreReviewDetails",
             {"notes": text("review-notes.txt"), "demoAccountRequired": False}, id=d["id"]))
        print("审核备注已填")
    else:
        old = next(x for x in versions() if x["id"] != vid)
        a = call("GET", f"/appStoreVersions/{old['id']}/appStoreReviewDetail")["data"]["attributes"]
        contact = {k: a[k] for k in ("contactFirstName", "contactLastName", "contactPhone", "contactEmail") if a.get(k)}
        call("POST", "/appStoreReviewDetails", node("appStoreReviewDetails",
             {**contact, "notes": text("review-notes.txt"), "demoAccountRequired": False},
             {"appStoreVersion": ("appStoreVersions", vid)}))
        print("审核备注已填，联系人沿用上一版")

    # 补剂剂量和体检解读属于偶尔出现的医疗健康信息，照实填
    for info in call("GET", f"/apps/{APP}/appInfos")["data"]:
        if info["attributes"].get("state") in EDITABLE:
            ar = call("GET", f"/appInfos/{info['id']}/ageRatingDeclaration")["data"]
            if ar["attributes"].get("medicalOrTreatmentInformation") == "NONE":
                call("PATCH", f"/ageRatingDeclarations/{ar['id']}", node("ageRatingDeclarations",
                     {"medicalOrTreatmentInformation": "INFREQUENT"}, id=ar["id"]))
            print("年龄分级", call("GET", f"/appInfos/{info['id']}")["data"]["attributes"].get("appStoreAgeRating"))
    if BUILD_NO: attach(vid)


def attach(vid):
    b = call("GET", f"/builds?filter[app]={APP}&filter[version]={BUILD_NO}&filter[preReleaseVersion.version]={VERSION}&limit=1")["data"]
    if not b or b[0]["attributes"]["processingState"] != "VALID": stop(f"构建 {BUILD_NO} 还不能用")
    call("PATCH", f"/appStoreVersions/{vid}/relationships/build", {"data": {"type": "builds", "id": b[0]["id"]}})
    print("已挂构建", BUILD_NO)


def submit():
    v = current()
    if not v: stop("还没有这个版本，先跑 prepare")
    if not BUILD_NO: stop("要写构建号")
    vid = v["id"]
    attach(vid)
    notes = call("GET", f"/appStoreVersions/{vid}/appStoreReviewDetail")["data"]["attributes"].get("notes") or ""
    if MARK in notes: stop("审核备注里还有没填的 [PASTE]，先在 App Store Connect 填好")
    open_ = [s for s in call("GET", f"/reviewSubmissions?filter[app]={APP}&filter[platform]=IOS&filter[state]=READY_FOR_REVIEW")["data"]]
    sub = open_[0]["id"] if open_ else call("POST", "/reviewSubmissions", node("reviewSubmissions",
          {"platform": "IOS"}, {"app": ("apps", APP)}))["data"]["id"]
    if not call("GET", f"/reviewSubmissions/{sub}/items")["data"]:
        call("POST", "/reviewSubmissionItems", node("reviewSubmissionItems", None,
             {"reviewSubmission": ("reviewSubmissions", sub), "appStoreVersion": ("appStoreVersions", vid)}))
    r = call("PATCH", f"/reviewSubmissions/{sub}", node("reviewSubmissions", {"submitted": True}, id=sub))
    print("已提交审核:", r["data"]["attributes"]["state"])


def attach_only():
    v = current()
    if not v or not BUILD_NO: stop("要先有这个版本，并写上构建号")
    attach(v["id"])
    notes = call("GET", f"/appStoreVersions/{v['id']}/appStoreReviewDetail")["data"]["attributes"].get("notes") or ""
    print("审核备注还没填的地方:", notes.count(MARK))


{"prepare": prepare, "attach": attach_only, "submit": submit}[STEP]()
