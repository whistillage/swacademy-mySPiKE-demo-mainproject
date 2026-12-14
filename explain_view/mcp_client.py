"""SPiKE MCP 서버 (Streamable HTTP)를 표준 라이브러리로 부른다 (comics-web spike.py 의 McpClient 와 같은 방식).

주소와 키는 환경 변수 SPIKE_MCP_URL, SPIKE_KEY (demo.sh 가 시연 저장소의 키를 넘긴다). 키는 화면·로그에 쓰지 않는다.
"""

import http.client
import json
import os
import socket
import threading
import urllib.error
import urllib.request
import uuid

MCP_URL = os.environ.get("SPIKE_MCP_URL", "http://127.0.0.1:9301/mcp")
KEY = os.environ.get("SPIKE_KEY", "").strip()
PROTOCOL = "2025-11-25"


class SpikeDown(Exception):
    """MCP 서버에 닿지 않음 (꺼짐, 시간 초과, 키 오류)"""


class SpikeToolError(Exception):
    """도구가 돌려준 오류 (예: 학습 데이터에 없는 사용자). 글은 한국어 이유"""


def _json(raw):
    """본문의 JSON. 비었거나 JSON이 아니면 None (부른 쪽이 SpikeDown으로 바꾼다)"""
    try:
        return json.loads(raw) if raw else None
    except ValueError:
        return None


def _post(url, body, headers, timeout):
    """(상태 코드, 머리글, JSON 또는 None). 연결 실패와 시간 초과는 SpikeDown"""
    req = urllib.request.Request(url, data=json.dumps(body, ensure_ascii=False).encode("utf-8"), method="POST",
                                 headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return r.status, r.headers, _json(r.read())
    except urllib.error.HTTPError as e:
        try:
            raw = e.read()
        except (OSError, http.client.HTTPException):
            raw = b""
        return e.code, e.headers, _json(raw)
    except (urllib.error.URLError, socket.timeout, TimeoutError, ConnectionError, http.client.HTTPException) as e:
        raise SpikeDown(f"{url}: {e}") from e


class McpClient:
    """세션을 한 번 열어 두고 다시 쓴다. 서버를 다시 켜서 세션을 모르면 한 번 다시 연다"""

    def __init__(self, url=MCP_URL, key=KEY, timeout=20.0):
        self.url, self.key, self.timeout = url, key, timeout
        self.session = None
        self.lock = threading.Lock()

    def _headers(self, session=None):
        h = {"Authorization": f"Bearer {self.key}", "Content-Type": "application/json",
             "Accept": "application/json, text/event-stream"}
        if session:
            h.update({"Mcp-Session-Id": session, "MCP-Protocol-Version": PROTOCOL})
        return h

    def _start(self):
        status, headers, _ = _post(self.url, {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {
            "protocolVersion": PROTOCOL, "capabilities": {}, "clientInfo": {"name": "mySPiKE-demo-explain", "version": "1"}}},
            self._headers(), self.timeout)
        session = headers.get("mcp-session-id") if status == 200 else None
        if not session:
            raise SpikeDown(f"MCP 서버가 세션을 열지 않음 (HTTP {status}). SPIKE_KEY 를 확인하세요")
        _post(self.url, {"jsonrpc": "2.0", "method": "notifications/initialized"}, self._headers(session), self.timeout)
        return session

    def call(self, name, arguments):
        """도구의 결과(structuredContent). 도구 오류는 SpikeToolError, 닿지 않으면 SpikeDown"""
        for attempt in range(2):
            with self.lock:
                if self.session is None:
                    self.session = self._start()
                session = self.session
            status, _, out = _post(self.url, {"jsonrpc": "2.0", "id": str(uuid.uuid4()), "method": "tools/call",
                                              "params": {"name": name, "arguments": arguments}},
                                   self._headers(session), self.timeout)
            if status in (400, 404) and attempt == 0:      # 세션을 모름 (서버를 다시 켬): 다시 연다
                with self.lock:
                    if self.session == session:
                        self.session = None
                continue
            out = out if isinstance(out, dict) else {}
            result = out.get("result")
            if status != 200 or not isinstance(result, dict):
                raise SpikeDown(f"MCP 서버 HTTP {status}: {out.get('error')}")
            if result.get("isError"):
                raise SpikeToolError(" ".join(c.get("text", "") for c in result.get("content") or []
                                              if isinstance(c, dict)))
            if not isinstance(result.get("structuredContent"), dict):
                raise SpikeDown("MCP 서버의 답에 structuredContent가 없음")
            return result["structuredContent"]
        raise SpikeDown("MCP 서버의 세션을 열 수 없음")
