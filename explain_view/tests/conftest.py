"""Test setup for the explain view, made before its modules are imported (mcp_client.py reads SPIKE_MCP_URL at import):
a fake SPiKE MCP server whose list_domains gives comics and wine, and whose recommend (explain "detail") gives five items:
a 'pair' reason (same attribute, with a quote), a 'one' and a 'two' (near liked items), a 'context' reason, and one
without the numbers split ("split": false). FAKE.mode "down" answers 503; FAKE.domain_without_reasons gives items with
no detail at all. No real SPiKE server is used.
"""
import json
import os
import socket
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))      # explain_view/
sys.path.insert(0, ROOT)

SHARES = {"user_own": 0.30, "record_own": 0.20, "record_text": 0.05, "attribute_own": 0.25, "attribute_text": 0.10,
          "second_hop": 0.10}
LIKED = [{"item_id": "L1", "name": "Liked One", "share": 0.12}, {"item_id": "L2", "name": "Liked Two", "share": 0.06}]
ATTRS = [{"value": "Shigeru Mizuki", "value_id": "author:mizuki", "relation": "has_author", "share": 0.08},
         {"value": "전쟁", "value_id": "theme:war", "relation": "has_theme", "share": 0.02}]
PATHS = [{"liked_id": "L1", "via": "author:mizuki", "relation": "has_author", "share": 0.08}]


def item(rank, kind, reason, rule=None, split=True, quote=False):
    detail = {"split": split, "score": 7.5, "shares": SHARES, "liked": LIKED, "attributes": ATTRS, "paths": PATHS}
    if quote:
        detail["quote"] = {"ko": "전쟁의 기억을 그린", "en": "a memoir of the war", "source": "reviews"}
    if not split:
        detail = {"split": False, "note": "이 상품은 점수를 나눌 수 없습니다"}
    return {"rank": rank, "item_id": f"I{rank}", "name": f"Item {rank}", "score": 7.5 - rank, "reason": reason,
            "reason_kind": kind, "reason_rule": rule, "detail": detail}


ITEMS = [
    item(1, "pair", "좋아한 작가가 쓴 작품이라 앞에 두었어요. 보신 「Liked One」과 같은 「Shigeru Mizuki」의 작품이에요. "
                    "전쟁의 기억을 그린 작품이에요", rule="좋아한 작가 올리기", quote=True),
    item(2, "one", "보신 「Liked One」에 가까운 만화예요"),
    item(3, "two", "보신 「Liked One」, 「Liked Two」에 가까운 만화예요"),
    item(4, "context", "취향에 가까운 만화예요"),
    item(5, "context", "취향에 가까운 만화예요", split=False),
]


class FakeSpike:
    def __init__(self):
        self.reset()

    def reset(self):
        self.mode, self.domain_without_reasons, self.calls = "ok", False, []

    def tool(self, name, args):
        self.calls.append((name, args))
        if name == "list_domains":
            return {"domains": [{"domain": "comics"}, {"domain": "wine"}]}
        if args.get("user_id") == "nobody":
            return None                                      # the tool refuses: not in the training data
        items = ITEMS[:args.get("n", 6)]
        if self.domain_without_reasons:
            items = [{**it, "reason": None, "reason_kind": None, "reason_rule": None, "detail": None} for it in items]
        return {"items": items, "reason_summary": "보신 「Liked One」 중심으로 골랐어요", "warnings": ["테스트 알림"]}


FAKE = FakeSpike()


class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        if FAKE.mode == "down":
            return self.reply(503, b"")
        if body.get("method") == "initialize":
            return self.reply(200, {"jsonrpc": "2.0", "id": body["id"], "result": {}}, {"mcp-session-id": "s1"})
        if body.get("method") == "notifications/initialized":
            return self.reply(202, b"")
        out = FAKE.tool(body["params"]["name"], body["params"]["arguments"])
        result = ({"isError": True, "content": [{"type": "text", "text": "학습 데이터에 없는 사용자입니다: nobody"}]}
                  if out is None else {"isError": False, "content": [], "structuredContent": out})
        return self.reply(200, {"jsonrpc": "2.0", "id": body["id"], "result": result})

    def reply(self, status, out, headers=None):
        raw = out if isinstance(out, bytes) else json.dumps(out).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        for k, v in (headers or {}).items():
            self.send_header(k, v)
        self.end_headers()
        self.wfile.write(raw)

    def log_message(self, *args):
        pass


def free_port() -> int:
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


SERVER = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
threading.Thread(target=SERVER.serve_forever, daemon=True).start()
BASE = f"http://127.0.0.1:{SERVER.server_address[1]}"
CLOSED = f"http://127.0.0.1:{free_port()}"
os.environ.update(SPIKE_MCP_URL=BASE + "/mcp", SPIKE_KEY="spk_demo_test")

import pytest  # noqa: E402


@pytest.fixture(autouse=True)
def fake():
    FAKE.reset()
    yield FAKE
    FAKE.reset()
