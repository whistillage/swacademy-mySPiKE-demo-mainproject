"""SPiKE MCP 서버를 부른다. 부르는 법 자체는 spike_client.py (mySPiKE-serving 의 원본을 그대로 복사한 것, 고치지
않는다: tools/sync_clients.sh). 여기는 이 화면의 설정만.

주소와 키는 환경 변수 SPIKE_MCP_URL, SPIKE_KEY (compose 가 keys/demo.env 의 키를 넘긴다). 키는 화면·로그에 쓰지 않는다.
숫자 상세(explain detail)는 계산이 길어 20초까지 기다린다.
"""
import os

import spike_client
from spike_client import SpikeDown, SpikeToolError  # noqa: F401  (this screen's names for them)

MCP_URL = os.environ.get("SPIKE_MCP_URL", "http://127.0.0.1:9301/mcp")
KEY = os.environ.get("SPIKE_KEY", "").strip()


class McpClient(spike_client.McpClient):
    def __init__(self, url=MCP_URL, key=KEY, timeout=20.0):
        super().__init__(url, key, timeout, client_name="mySPiKE-demo-explain")
