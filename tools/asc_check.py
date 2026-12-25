"""上傳 TestFlight 前先用 App Store Connect 金鑰問一次蘋果，十幾秒內抓出設錯的地方。testflight.yml 會跑這支。
repo 是公開的，所以執行紀錄誰都看得到：不印金鑰、不印帳號裡其他 App 的名字或 Bundle ID。"""
import json, os, re, sys, time, urllib.error, urllib.parse, urllib.request


def fail(*lines):
    for line in lines:
        print("::error::" + line)
    sys.exit(1)


BEGIN, END = "-----BEGIN PRIVATE KEY-----", "-----END PRIVATE KEY-----"


def clean_key(raw):
    """貼進 secret 時換行常常變成空格（整把擠成一行）或字面的 \\n，那樣讀不出來。把中間那段重新排成一行 64 個字"""
    key = raw.replace("\\n", "\n").strip()
    if not (key.startswith(BEGIN) and key.endswith(END)):
        return key
    body = "".join(key[len(BEGIN):-len(END)].split())
    return "\n".join([BEGIN] + [body[i:i + 64] for i in range(0, len(body), 64)] + [END])


def key_problem(key):
    """讀得出來就回 None。只講中間有幾個字，不印內容"""
    from cryptography.hazmat.primitives.asymmetric import ec
    from cryptography.hazmat.primitives.serialization import load_pem_private_key
    try:
        good = isinstance(load_pem_private_key(key.encode(), None), ec.EllipticCurvePrivateKey)
    except Exception:
        good = False
    if good:
        return None
    size = len("".join(key[len(BEGIN):-len(END)].split()))
    return f"ASC_PRIVATE_KEY 頭尾兩行都在，中間那段讀不出來（{size} 個字，正常大約 200 個）。用記事本打開 .p8，全選複製，重貼一次"


def format_problems(kid, iss, team, key):
    out = []
    if not re.fullmatch(r"[0-9A-Z]{10}", kid):
        out.append(f"ASC_KEY_ID 應該是 10 個大寫英數字，現在是 {len(kid)} 個字")
    if not re.fullmatch(r"[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}", iss):
        out.append(f"ASC_ISSUER_ID 應該是 36 個字、有四個減號的那一串，現在是 {len(iss)} 個字")
    if not re.fullmatch(r"[0-9A-Z]{10}", team):
        out.append(f"APPLE_TEAM_ID 應該是 10 個大寫英數字，現在是 {len(team)} 個字")
    if not (key.startswith(BEGIN) and key.endswith(END)):
        out.append("ASC_PRIVATE_KEY 要貼 .p8 檔的全部內容，包含 BEGIN 和 END 那兩行")
    return out


def app_problem(data, bundle, display):
    """回傳錯誤訊息；沒問題就回 None。Bundle ID 要完全一樣（蘋果的篩選可能回傳相近的）"""
    found = [a["attributes"] for a in data.get("data", []) if a["attributes"]["bundleId"] == bundle]
    if not found:
        return f"App Store Connect 還沒有 Bundle ID 是 {bundle} 的 App，要先建好"
    if display not in found[0]["name"]:
        return f"{bundle} 那個 App 在 App Store Connect 的名字裡沒有「{display}」。可能是別的 App，先停下來，免得傳錯地方"
    return None


def main():
    import jwt
    kid, iss = os.environ["ASC_KEY_ID"].strip(), os.environ["ASC_ISSUER_ID"].strip()
    team = os.environ["APPLE_TEAM_ID"].strip()
    key = clean_key(os.environ["ASC_PRIVATE_KEY"])
    bad = format_problems(kid, iss, team, key)
    if bad:
        fail(*bad)
    broken = key_problem(key)
    if broken:
        fail(broken)
    spec = open("ios/project.yml", encoding="utf-8").read()
    bundle = re.search(r"PRODUCT_BUNDLE_IDENTIFIER:\s*(\S+)", spec).group(1)
    display = re.search(r"CFBundleDisplayName:\s*(\S+)", spec).group(1)
    now = int(time.time())
    token = jwt.encode({"iss": iss, "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"}, key,
                       algorithm="ES256", headers={"kid": kid, "typ": "JWT"})
    url = "https://api.appstoreconnect.apple.com/v1/apps?" + urllib.parse.urlencode({"filter[bundleId]": bundle, "limit": 200})
    try:
        with urllib.request.urlopen(urllib.request.Request(url, headers={"Authorization": "Bearer " + token}), timeout=60) as r:
            data = json.load(r)
    except urllib.error.HTTPError as e:
        hint = {401: "Key ID、Issuer ID、.p8 不是同一把，或這把是個人金鑰。要用「團隊金鑰」，三個值都從同一把拿",
                403: "這把金鑰權限不夠，或有合約還沒同意。金鑰的角色要選「管理」"}.get(e.code, "")
        fail(f"App Store Connect 不收這把金鑰（HTTP {e.code}）。{hint}")
    wrong = app_problem(data, bundle, display)
    if wrong:
        fail(wrong)
    folder = os.path.join(os.environ["RUNNER_TEMP"], "keys")
    os.makedirs(folder, mode=0o700, exist_ok=True)
    path = os.path.join(folder, "AuthKey.p8")
    with open(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as f:
        f.write(key + "\n")
    print(f"金鑰可以用，{bundle} 對到的 App 名字裡有「{display}」")


if __name__ == "__main__":
    main()
