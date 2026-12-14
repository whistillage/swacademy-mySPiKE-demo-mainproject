"""comics 점검: 페이지 추천과 챗봇 한 마디를 사이트 코드 그대로 부른다 (사이트가 켜진 것과 같은 환경 변수로).

comics 컨테이너 안에서 실행한다 (demo.sh probe: docker compose exec -T comics python -). 결과는 JSON 한 줄. 키는 쓰지 않는다.
학습 데이터의 독자로 묻는다: 페이지 = SPiKE recommend (MCP), 챗봇 = 사이트 Claude → ask_spike (A2A).
"""
import json
import sys
import time

sys.path.insert(0, ".")
import spike  # noqa: E402
from chat_agent import CHAT_DOWN, ChatAgent  # noqa: E402
from recommender import Recommender  # noqa: E402

def spike_result(result):
    """ask_spike 결과 한 줄: 추천 N편 / 오류 글 / 되물음"""
    if isinstance(result, dict):
        if result.get("error"):
            return "오류: " + str(result["error"])[:50]
        if result.get("question"):
            return "되물음: " + str(result["question"])[:50]
        if "items" in result:
            return f"추천 {len(result['items'])}편"
    return str(result)[:60]


out = {"site": "comics"}
rec = Recommender()
reader = next(iter(rec.readers))
r = rec.recommend([], user_id=reader, k=5)
out["page"] = {"spike": not r.fallback, "note": r.source}

bot = ChatAgent(rec.items, rec.order_popular, spike.AgentClient())
t = time.time()
o = bot.reply("내 독서 기록에 맞는 만화 추천해줘", {}, {"id": reader, "kind": "reader"}, [])
asked = [x for x in o["trace"] if x.get("도구") == "ask_spike"]
out["chat"] = {
    "by": "불가 (챗봇 꺼짐)" if o["text"] == CHAT_DOWN else "사이트 Claude",
    "spike_tool": (spike_result(asked[-1]["결과"]) if asked else "안 부름"),
    "cards": len(o["items"]),
    "reply": o["text"],
    "s": round(time.time() - t, 1),
}
print(json.dumps(out, ensure_ascii=False))
