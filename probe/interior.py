"""interior 점검: 시연 회원의 첫 화면 취향 추천과 쇼핑 도우미 한 마디를 사이트 API 로 부른다.

이 컴퓨터의 python3 로 실행한다 (demo.sh probe). 인자: API 주소, interior-data/out/backend 폴더. 결과는 JSON 한 줄.
다이닝 리뷰어가 연결된 첫 시연 회원으로 로그인한다 (비밀번호는 쓰지 않는다):
첫 화면 = SPiKE recommend raw (MCP), 도우미 = 사이트 Claude → ask_spike (A2A).
"""
import csv
import http.cookiejar
import json
import sys
import time
import urllib.error
import urllib.request

API, DATA = sys.argv[1].rstrip("/"), sys.argv[2].rstrip("/")
jar = http.cookiejar.CookieJar()
web = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(jar))


def call(method, path, body=None, timeout=120):
    headers = {"Content-Type": "application/json", "Accept": "application/json"}
    if method == "POST":
        if not any(c.name == "XSRF-TOKEN" for c in jar):
            call("GET", "/api/v1/categories/anchors")
        headers["X-XSRF-TOKEN"] = next((c.value for c in jar if c.name == "XSRF-TOKEN"), "")
    req = urllib.request.Request(API + path, data=None if body is None else json.dumps(body).encode(),
                                 method=method, headers=headers)
    try:
        with web.open(req, timeout=timeout) as r:
            text = r.read().decode()
            return r.status, (json.loads(text) if text else None)
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode()[:200]


a = next(a for a in csv.DictReader(open(f"{DATA}/demo_accounts.csv", encoding="utf-8")) if a["model"] == "dining")
status, _ = call("POST", "/api/v1/auth/web/email/sign-in", {"email": a["email"], "password": a["password"]})
out = {"site": "interior"}
if status != 200:
    out["page"] = {"spike": False, "note": f"로그인 실패 {status}"}
    print(json.dumps(out, ensure_ascii=False))
    sys.exit()

status, taste = call("GET", "/api/v1/me/reviewer-taste?limit=10")
n = len((taste or {}).get("recommendations") or []) if status == 200 else 0
out["page"] = {"spike": n > 0, "note": f"취향 추천 {n}개" if n else f"취향 추천 없음 (HTTP {status})"}

t = time.time()
status, c = call("POST", "/api/v1/assistant/chat",
                 {"messages": [{"role": "user", "text": "내 취향에 맞는 그릇 추천해줘"}], "page": "/"})
if status != 200:
    out["chat"] = {"by": f"오류 HTTP {status}", "spike_tool": "-", "cards": 0, "reply": str(c)[:120],
                   "s": round(time.time() - t, 1)}
else:
    used = c.get("usedTools") or []
    out["chat"] = {"by": "사이트 Claude" if used or c.get("products") else "사이트 (도구 안 씀)",
                   "spike_tool": "ask_spike 부름" if "ask_spike" in used else "안 부름",
                   "cards": len(c.get("products") or []), "reply": c.get("text", ""), "s": round(time.time() - t, 1)}
print(json.dumps(out, ensure_ascii=False))
