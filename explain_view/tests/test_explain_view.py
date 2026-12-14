"""The explain view: its MCP client, the card-reason helpers, and the whole screen headless (Streamlit AppTest) against
the fake SPiKE (conftest.py)."""
import os

import pytest
from streamlit.testing.v1 import AppTest

import mcp_client
from conftest import BASE, CLOSED, ITEMS, ROOT

APP = os.path.join(ROOT, "app.py")


# ---------- the MCP client ----------
def test_the_client_calls_tools_with_the_demo_key(fake):
    c = mcp_client.McpClient(BASE + "/mcp", "spk_demo_test", timeout=5)
    assert c.call("list_domains", {})["domains"][0]["domain"] == "comics"
    assert c.call("recommend", {"domain": "comics", "user_id": "u", "n": 2})["items"][1]["reason_kind"] == "one"


def test_a_refusal_and_a_dead_server():
    with pytest.raises(mcp_client.SpikeToolError, match="학습 데이터에 없는"):
        mcp_client.McpClient(BASE + "/mcp", "k", timeout=5).call("recommend", {"user_id": "nobody"})
    with pytest.raises(mcp_client.SpikeDown):
        mcp_client.McpClient(CLOSED + "/mcp", "k", timeout=2).call("list_domains", {})


# ---------- the whole screen ----------
def text(at) -> str:
    return "\n".join(str(m.value) for m in [*at.markdown, *at.caption, *at.info, *at.warning, *at.error, *at.title])


def ok(at):
    assert not at.exception, [e.message for e in at.exception]
    return at


def show(**query):
    at = AppTest.from_file(APP, default_timeout=60)
    for k, v in query.items():
        at.query_params[k] = v
    ok(at.run())
    if not query:
        at.button[0].click().run()                               # '추천과 이유 보기'
    return ok(at)


def pick(at, rank):
    [s for s in at.selectbox if s.label == "자세히 볼 상품"][0].set_value(rank - 1).run()
    return ok(at)


def test_the_first_item_shows_every_part():
    at = show()
    page = text(at)
    for part in ("보신 「Liked One」 중심으로 골랐어요", "① 카드의 추천 이유는 어디서 왔나", "② 추천 점수는 이렇게 계산됐어요",
                 "③ 어떤 근거가 가장 컸나", "④ 카드 이유는 이 순서로 골랐어요", "운영 규칙 「좋아한 작가 올리기」",
                 "알림: 테스트 알림"):
        assert part in page, part


@pytest.mark.parametrize("rank, expect", [(2, "가까운 상품 하나"), (3, "가까운 상품 둘"), (4, "모델 근거 없음")])
def test_each_reason_kind_explains_where_it_came_from(rank, expect):
    assert expect in text(pick(show(), rank))


def test_an_item_without_the_split_says_so():
    page = text(pick(show(), 5))
    assert "점수를 나눌 수 없습니다" in page


def test_a_domain_without_reasons(fake):
    fake.domain_without_reasons = True
    assert "추천 이유 자료가 없습니다" in text(show())


def test_a_link_opens_the_item_straight_away(fake):
    at = show(domain="wine", basis="user_id", value="USR_1", item="3")
    assert "3. Item 3" in text(at)
    assert ("recommend", {"domain": "wine", "n": 6, "explain": "detail", "user_id": "USR_1"}) in fake.calls


def test_a_refused_customer_shows_the_reason():
    assert "학습 데이터에 없는" in text(show(domain="comics", basis="user_id", value="nobody"))


def test_spike_down_when_asking(fake):
    at = AppTest.from_file(APP, default_timeout=60)
    ok(at.run())                                    # the domain list is cached by the app (st.cache_data)
    fake.mode = "down"
    at.button[0].click().run()
    assert "MCP 서버에 닿지 않아요" in text(ok(at)) and len(ITEMS) == 5
