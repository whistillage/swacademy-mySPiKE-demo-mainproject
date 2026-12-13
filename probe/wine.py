"""wine 점검: 와인 상세의 "비슷한 와인" 점수와 AI 소믈리에 한 마디를 사이트 코드 그대로 부른다.

wine 앱 컨테이너 안에서 실행한다 (demo.sh probe: docker compose exec -T app python -). 결과는 JSON 한 줄.
학습 데이터의 사용자(USR_…, 미리 만든 계정)로 묻는다: 페이지 = SPiKE score_items (MCP),
도우미 = chatbot.reply (앱과 같은 입구): AI 소믈리에(사이트 Claude) → ask_spike (A2A),
소믈리에가 답하지 못하면 규칙 챗봇이 답한다.
"""
import json
import os
import time

from lingering import agent, chatbot, db, spike
from lingering.data import load_items
from lingering.personal import build_profile

USER = os.environ.get("PROBE_USER", "USR_1000004")
out = {"site": "wine"}
items = load_items()
top = items.sort_values("n_ratings", ascending=False).index
s = spike.similar_scores(top[0], top[:300])
if s is not None:
    note = "SPiKE 점수"
elif not spike.enabled():
    note = "SPiKE 키 없음: 맛·품종·산지로만"
else:
    note = "SPiKE 에 닿지 않음: 맛·품종·산지로만"
out["page"] = {"spike": s is not None, "note": note}

# 앱의 chat_send 와 같게: 로그인한 회원의 와인 기록 → 취향 프로필 (미리 만든 계정은 모두 같은 시연 비밀번호)
user = db.verify_user(USER, os.environ.get("PROBE_PASSWORD", "wine1234"))
entries = db.list_entries(user["id"]) if user else None
hist = build_profile(entries, items) if entries is not None and len(entries) else None
exclude = set(hist.tasted) if hist is not None else set()
t = time.time()
# 앱의 도우미 화면과 같은 입구: AI 소믈리에(사이트 Claude)가 답하지 못하면 규칙 챗봇이 답한다
r = chatbot.reply("내 기록에 맞는 와인 추천해줘", [], items, False, exclude,
                  hist if (hist is not None and hist.usable) else None, entries=entries, user=user)
by = {"agent": "사이트 Claude (AI 소믈리에)", "llm": "사이트 Claude"}.get(r.source, "규칙 챗봇")
if r.source == "rule":
    by += " (Claude 키 없음)" if not agent.available() else f" ({agent.error_hint(agent.last_error()) or 'AI 오류'})"
out["chat"] = {"by": by, "spike_tool": "-", "cards": len(r.wine_ids or []), "reply": r.text,
               "s": round(time.time() - t, 1)}
print(json.dumps(out, ensure_ascii=False))
