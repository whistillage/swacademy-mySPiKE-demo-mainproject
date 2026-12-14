"""supplement 점검: 홈 추천과 AI 영양 도우미 한 마디를 사이트 API 로 부른다.

supplement api 컨테이너 안에서 실행한다 (demo.sh probe: docker compose exec -T supplement-api python -). 결과는 JSON 한 줄.
학습 데이터의 사용자(demo_users.json 첫 사람 = 시연 회원 1)로 로그인해 묻는다: 홈 = SPiKE recommend (MCP, source model),
도우미(/agent/chat) = 사이트 Claude → ask_spike (A2A). Claude 를 못 쓰면 규칙 도우미가 답한다 (/health 의 helper).
"""
import json
import time
import urllib.request

from app import config

API = "http://localhost:8000"


TOKEN = None


def call(path, body=None, method=None):
    headers = {"Content-Type": "application/json"}
    if TOKEN:
        headers["Authorization"] = f"Bearer {TOKEN}"
    req = urllib.request.Request(API + path, data=None if body is None else json.dumps(body).encode(),
                                 headers=headers, method=method)
    with urllib.request.urlopen(req, timeout=120) as r:
        return json.load(r)


uid = json.load(open(config.AMAZON_DIR / "demo_users.json", encoding="utf-8"))[0]["model_user_id"]
login = call("/auth/demo/1", method="POST")              # 시연 회원 1 (= demo_users.json 첫 사람)으로 로그인
TOKEN = login.get("access_token") or login.get("token")
out = {"site": "supplement"}
rec = call("/recommend", {"profile": {"user_id": uid}, "limit": 5})
out["page"] = {"spike": rec["source"] in ("model", "similar"), "note": f"source {rec['source']}"}

helper = call("/health")["helper"]
t = time.time()
c = call("/agent/chat", {"profile": {"user_id": uid}, "message": "나한테 맞는 영양제 추천해줘"})
out["chat"] = {"by": "사이트 Claude" if helper.startswith("claude") else "규칙 도우미 (Claude 못 씀)",
               "spike_tool": "-", "cards": len(c.get("items") or []), "reply": c.get("reply", ""),
               "s": round(time.time() - t, 1)}
print(json.dumps(out, ensure_ascii=False))
