"""SPiKE 추천 이유 숫자 상세 화면 (「SPiKE 추천 이유 설명 설계서」 8장, 단계 B-10).

손님(학습 데이터의 사용자, 상품 목록, 보고 있는 상품)을 고르면 MCP recommend 를 explain "detail" 로 불러,
추천 목록과 카드의 이유를 보이고, 상품을 고르면 그 점수가 어디서 왔는지 숫자로 보인다.
    몫        점수를 손님 고유 / 기록(상품 고유·글) / 속성(고유·글) / 2단계로 나눈 비율 (합 100%, 음수도 있다)
    좋아한 상품, 경로   몫이 큰 좋아한 상품과 "좋아한 상품 → 속성" 경로
    공유 속성  카드의 "같은 속성" 근거를 고른 후보: 몫, 가중치(흔함 × 명세의 관계 가중치), 가중치를 곱한 순서
    인용 구절  카드에 붙은 상품 설명 구절의 한국어와 영어 원문, 근거
발표에서는 사이트 챗봇 장면 다음에 같은 손님으로 연다. 실행: ./demo.sh up explain (포트는 demo.conf 의 EXPLAIN_PORT)
주소로 바로 열기: ?domain=comics&basis=user_id&value=<ID>&item=1 (item = 순위, 열면 바로 그 상품의 상세)
"""

import html

import altair as alt
import pandas as pd
import streamlit as st

from mcp_client import McpClient, SpikeDown, SpikeToolError

st.set_page_config(page_title="SPiKE 추천 이유 상세", page_icon="🔍", layout="wide")

# 챗봇 시연과 같은 손님 (B-6 ~ B-9 의 실제 챗봇 시험에서 쓴 사람·상품)
EXAMPLES = {
    "comics": {"user_id": "000efb30c5236d7437c3cdf4bf3e4dc7", "user_items": "s_maus, s_naruto", "viewing_item": "s_naruto"},
    "wine": {"user_id": "USR_1000058", "user_items": "WINE_111624", "viewing_item": "WINE_193486"},
    "supplement": {"user_id": "AGTMX7DFJLYO4AUMQHKRZUXJUPMQ", "user_items": "B0C7TMPQQ7", "viewing_item": "B0000DAO41"},
    "interior_dining": {"user_id": "AG3BTCTFODYHLV3TQ2ZXZOBWI5BQ", "user_items": "B0B1P669ZG", "viewing_item": "B0B1P669ZG"},
    "interior_room": {"user_id": "AG2DQFEOI7MJG4SXHE3UNF6VC6TQ", "user_items": "B0BCHC9D5W", "viewing_item": "B0BCHC9D5W"},
}
BASES = {"user_id": "학습된 손님 (사용자 ID)", "user_items": "상품 목록 (새 손님, 쉼표로)", "viewing_item": "보고 있는 상품"}
KINDS = {"pair": "같은 속성", "one": "가까운 상품 하나", "two": "가까운 상품 둘", "context": "요청 맥락만"}
GROUPS = [("user_own", "손님 고유"), ("record_own", "기록 · 상품 고유"), ("record_text", "기록 · 상품 글"),
          ("attribute_own", "속성 · 고유"), ("attribute_text", "속성 · 글"), ("second_hop", "2단계 (속성의 이웃)")]
SOURCES = {"listing": "상품 정보", "reviews": "후기", "both": "상품 정보와 후기", "inferred": "설명 글의 판단"}
POSITIVE, NEGATIVE, INK, MUTED = "#257de0", "#ec4647", "#191919", "#666666"     # 몫의 부호 (dataviz 기본 팔레트, 검증 통과)
SHARES_HEIGHT = 6 * 34
ROW = 34                  # 근거 후보 막대 한 줄의 높이 (px). st.altair_chart 에 높이를 따로 준다 (기본 'content' 는 겹친 차트를 줄인다)


@st.cache_resource
def client() -> McpClient:
    return McpClient()


@st.cache_data(ttl=600)
def domains() -> list:
    return client().call("list_domains", {})["domains"]


def pct(x) -> str:
    return f"{x * 100:+.1f}%" if x < 0 else f"{x * 100:.1f}%"


def shares_chart(shares: dict) -> alt.Chart:
    """점수의 몫: 가로 막대 하나씩 (음수는 빨강, 0 기준선), 막대 끝에 값"""
    df = pd.DataFrame([{"몫": label, "비율": shares.get(key, 0.0) * 100, "값": pct(shares.get(key, 0.0)),
                        "부호": "양" if shares.get(key, 0.0) >= 0 else "음"} for key, label in GROUPS])
    order = [label for _, label in GROUPS]
    base = alt.Chart(df).encode(y=alt.Y("몫:N", sort=order, title=None, scale=alt.Scale(paddingInner=0.3),
                                        axis=alt.Axis(labelColor=INK, labelFontSize=13, ticks=False, domain=False, labelOverlap=False)))
    bars = base.mark_bar(cornerRadiusEnd=4).encode(
        x=alt.X("비율:Q", title="점수에서 차지하는 비율 (%)", axis=alt.Axis(gridColor="#e7e7e7", domainColor="#c2c2c2", titleColor=MUTED, labelColor=MUTED)),
        color=alt.Color("부호:N", scale=alt.Scale(domain=["양", "음"], range=[POSITIVE, NEGATIVE]), legend=None),
        tooltip=[alt.Tooltip("몫:N"), alt.Tooltip("값:N", title="비율")],
    )
    labels = base.mark_text(align="left", dx=4, color=INK, fontSize=12).encode(x=alt.X("비율:Q"), text="값:N")
    zero = alt.Chart(pd.DataFrame({"x": [0]})).mark_rule(color="#c2c2c2").encode(x="x:Q")
    return (bars + labels + zero).properties(height=SHARES_HEIGHT)


PAIR_SHARE, ONE_SHARE, TWO_SHARE = 0.05, 0.10, 0.15   # mySPiKE-serving serving/reasons.py 의 기준선과 같은 값
UNUSED, RULE_INK, PHRASE = "#c2c2c2", "#666666", "#2f6f5a"


def named_in(text: str, name: str) -> bool:
    """카드 문장 속 「…」 이름 (30자에서 잘림)이 이 상품 이름인지"""
    for quoted in text.split("「")[1:]:
        q = quoted.split("」")[0].rstrip("…").strip()
        if q and name.startswith(q):
            return True
    return False


def evidence(item: dict, d: dict) -> dict:
    """카드 이유의 모델 근거: 쓴 좋아한 상품, 쓴 속성, 그 몫, 한 줄 설명"""
    kind, text, liked, attrs = item.get("reason_kind"), item.get("reason") or "", d["liked"], d["attributes"]
    if kind == "pair":
        attr = next((a for a in attrs if a["value"] in text), None) or next((a for a in attrs if a["share"] >= PAIR_SHARE), None)
        who = [x["item_id"] for x in liked if named_in(text, x["name"])][:1]
        share = attr["share"] if attr else 0.0
        say = f"같은 속성 · 좋아한 상품과 함께 가진 「{attr['value']}」 ({attr['relation']}) — 점수의 {pct(share)}" if attr else "같은 속성"
        return {"liked": who, "attr": attr["value_id"] if attr else None, "share": share, "say": say}
    if kind == "one" and liked:
        return {"liked": [liked[0]["item_id"]], "attr": None, "share": liked[0]["share"],
                "say": f"가까운 상품 하나 · 좋아한 「{liked[0]['name'][:40]}」 — 점수의 {pct(liked[0]['share'])}"}
    if kind == "two" and len(liked) >= 2:
        share = liked[0]["share"] + liked[1]["share"]
        return {"liked": [liked[0]["item_id"], liked[1]["item_id"]], "attr": None, "share": share,
                "say": f"가까운 상품 둘 · 좋아한 두 상품을 합쳐 점수의 {pct(share)}"}
    return {"liked": [], "attr": None, "share": 0.0, "say": "모델 근거 없음 · 어느 근거도 기준선을 넘지 못해 요청 맥락만 말함"}


def pieces(item: dict, ev: dict) -> list:
    """카드 이유를 조각으로 나눠 (글, 어디서 왔나, 색)"""
    parts = [p.strip() for p in (item.get("reason") or "").split(". ") if p.strip()]
    out = []
    if item.get("reason_rule") and parts:
        out.append((parts.pop(0).rstrip(".") + ".", f"운영 규칙 「{item['reason_rule']}」 — 모델 밖의 사실 (명세의 규칙이 이 상품을 올림)", RULE_INK))
    if parts:
        out.append((parts.pop(0), "모델 근거 · " + ev["say"], POSITIVE))
    if parts:
        out.append((". ".join(parts), "상품 설명 구절 — 근거를 사람의 말로 풀어 줌 (점수의 몫이 아니라 말)", PHRASE))
    return out


def candidates_chart(rows: list, threshold: float) -> tuple:
    """근거 후보의 몫 막대 (카드에 쓴 것은 파랑, 아니면 회색)와 그 근거를 쓰는 기준선 (점선): (차트, 높이)"""
    df = pd.DataFrame(rows)
    top = max([threshold * 100 * 1.3] + list(df["비율"])) if len(df) else threshold * 130
    base = alt.Chart(df).encode(y=alt.Y("이름:N", sort=None, title=None, scale=alt.Scale(paddingInner=0.3),
                                        axis=alt.Axis(labelColor=INK, labelFontSize=12, labelLimit=260, ticks=False, domain=False, labelOverlap=False)))
    bars = base.mark_bar(cornerRadiusEnd=4).encode(
        x=alt.X("비율:Q", title="점수에서 차지하는 비율 (%)", scale=alt.Scale(domain=[min(0, df["비율"].min() if len(df) else 0), top]),
                axis=alt.Axis(gridColor="#e7e7e7", domainColor="#c2c2c2", titleColor=MUTED, labelColor=MUTED)),
        color=alt.Color("씀:N", scale=alt.Scale(domain=["카드에 씀", "안 씀"], range=[POSITIVE, UNUSED]), legend=None),
        tooltip=[alt.Tooltip("이름:N"), alt.Tooltip("값:N", title="비율"), alt.Tooltip("씀:N", title="카드")],
    )
    text = base.mark_text(align="left", dx=4, color=INK, fontSize=12).encode(x="비율:Q", text="값:N")
    line = alt.Chart(pd.DataFrame({"x": [threshold * 100]})).mark_rule(color=INK, strokeDash=[4, 3], strokeWidth=1.5).encode(x="x:Q")
    height = max(1, len(df)) * ROW + 50
    return (bars + text + line).properties(height=height), height


def big(label: str, value: str, sub: str = "") -> str:
    return (f"<div style='padding:10px 12px;border:1px solid #e7e7e7;border-radius:10px;background:#fff'>"
            f"<div style='font-size:12.5px;color:{MUTED}'>{label}</div><div style='font-size:24px;font-weight:800;color:{INK}'>{value}</div>"
            f"<div style='font-size:12px;color:{MUTED}'>{sub}</div></div>")


def detail_view(item: dict) -> None:
    d = item.get("detail")
    st.markdown(f"### {item['rank']}. {item['name']}")
    if not d:
        st.info("이 도메인은 추천 이유 자료가 없습니다.")
        return
    if not d.get("split"):
        st.markdown(f"**카드의 이유**: {item.get('reason') or '-'}")
        st.warning(d.get("note", "점수를 나눌 수 없습니다"))
        return
    s, score = d["shares"], d["score"]
    ev = evidence(item, d)

    # ① 카드 이유: 조각마다 어디서 왔는지
    st.markdown("#### ① 카드의 추천 이유는 어디서 왔나")
    for text, where, color in pieces(item, ev):
        st.markdown(f"<div style='border-left:5px solid {color};background:#fafafa;border-radius:6px;padding:8px 12px;margin:6px 0'>"
                    f"<div style='font-size:16px;color:{INK}'>{html.escape(text)}</div>"
                    f"<div style='font-size:12.5px;color:{color};margin-top:3px'>{html.escape(where)}</div></div>",
                    unsafe_allow_html=True)

    # ② 점수 = 부분의 합
    st.markdown("#### ② 추천 점수는 이렇게 계산됐어요")
    record, attribute = s["record_own"] + s["record_text"], s["attribute_own"] + s["attribute_text"]
    terms = [("손님 고유", s["user_own"], "손님 벡터 자체 (말로 풀 수 없음)")] if abs(s["user_own"]) > 1e-9 else []
    terms += [("좋아한 상품의 기록", record, f"그중 상품 설명 글 {pct(s['record_text'])}"),
              ("좋아한 상품의 속성", attribute, f"그중 속성 설명 글 {pct(s['attribute_text'])}")]
    if abs(s["second_hop"]) > 1e-9:
        terms.append(("2단계 (속성의 이웃)", s["second_hop"], "속성에 이어진 다른 상품·속성"))
    cols = st.columns([1.1] + [1] * len(terms))
    cols[0].markdown(big("추천 점수 (손님 · 상품 벡터의 내적)", f"{score:.3f}", "= 아래 부분의 합 (100%)"), unsafe_allow_html=True)
    top_term = max(terms, key=lambda t: t[1])
    for c, (name, v, sub) in zip(cols[1:], terms):
        mark = " ★" if (name, v, sub) == top_term else ""
        c.markdown(big(f"+ {name}{mark}", pct(v), f"{v * score:.3f} · {sub}"), unsafe_allow_html=True)
    st.caption(f"★ 가장 큰 부분. 카드 이유로 말할 수 있는 몫(손님 고유를 뺀 나머지)은 {pct(1 - s['user_own'])}입니다.")

    # ③ 근거 후보와 기준선
    st.markdown("#### ③ 어떤 근거가 가장 컸나 (파랑 = 카드에 쓴 근거)")
    liked_rows = [{"이름": x["name"][:45], "비율": x["share"] * 100, "값": pct(x["share"]),
                   "씀": "카드에 씀" if x["item_id"] in ev["liked"] else "안 씀"} for x in d["liked"]]
    attr_rows = [{"이름": f"{x['value']} ({x['relation'].split(':')[-1]})", "비율": x["share"] * 100, "값": pct(x["share"]),
                  "씀": "카드에 씀" if x["value_id"] == ev["attr"] else "안 씀"} for x in d["attributes"]]
    left, right = st.columns(2)
    with left:
        st.markdown("**좋아한 상품별 몫** · 점선 = 상품 하나만으로 쓰는 기준 10%")
        st.caption("그 상품의 기록 + 그 상품에서 이어진 속성 경로. 둘을 합친 기준(15%)은 ④에서")
        if liked_rows:
            chart, h = candidates_chart(liked_rows, ONE_SHARE)
            st.altair_chart(chart, width="stretch", height=h)
        else:
            st.caption("좋아한 상품이 없습니다.")
    with right:
        st.markdown("**함께 가진 속성별 몫** · 점선 = 같은 속성으로 쓰는 기준 5%")
        st.caption("좋아한 상품들에서 그 속성을 거친 경로의 합")
        if attr_rows:
            chart, h = candidates_chart(attr_rows, PAIR_SHARE)
            st.altair_chart(chart, width="stretch", height=h)
            by_share = [x["value_id"] for x in sorted(d["attributes"], key=lambda x: -x["share"])]
            if by_share != [x["value_id"] for x in d["attributes"]]:
                st.caption("위에서부터 고르는 순서입니다 (몫 × 가중치: 흔한 값은 낮게, 명세의 관계 가중치). 몫 순서와 다릅니다.")
        else:
            st.caption("좋아한 상품과 함께 가진 속성이 없습니다.")
    st.caption("두 그래프는 겹칩니다: 좋아한 상품의 몫에 그 상품에서 이어진 속성 경로가 들어 있습니다.")

    # ④ 고르는 순서
    st.markdown("#### ④ 카드 이유는 이 순서로 골랐어요")
    best_attr = max([a["share"] for a in d["attributes"]] or [0.0])
    top1 = d["liked"][0]["share"] if d["liked"] else 0.0
    top2 = sum(x["share"] for x in d["liked"][:2])
    steps = [("pair", "같은 속성", f"함께 가진 속성의 몫 ≥ {pct(PAIR_SHARE)}", best_attr),
             ("one", "가까운 상품 하나", f"좋아한 상품 하나의 몫 ≥ {pct(ONE_SHARE)}", top1),
             ("two", "가까운 상품 둘", f"좋아한 상품 둘의 몫 ≥ {pct(TWO_SHARE)}", top2),
             ("context", "요청 맥락만", "앞의 셋이 모두 기준 미달", None)]
    chosen = item.get("reason_kind")
    done = False
    for kind, name, rule, value in steps:
        if done:
            mark, color = "—  (앞에서 정해짐)", UNUSED
        elif kind == chosen:
            mark, color, done = "✓  카드에 씀", POSITIVE, True
        else:
            mark, color = "✗  기준 미달", NEGATIVE
        got = "" if value is None else f" · 이번 상품: {pct(value)}"
        st.markdown(f"<div style='display:flex;gap:12px;align-items:center;padding:6px 10px;border-bottom:1px solid #f0f0f0'>"
                    f"<b style='width:130px;color:{INK}'>{name}</b><span style='flex:1;color:{MUTED}'>{rule}{got}</span>"
                    f"<b style='color:{color}'>{mark}</b></div>", unsafe_allow_html=True)

    with st.expander("몫 자세히 (고유 · 설명 글)"):
        st.altair_chart(shares_chart(s), width="stretch", height=SHARES_HEIGHT)
        st.dataframe(pd.DataFrame([{"몫": label, "비율": pct(s.get(key, 0.0))} for key, label in GROUPS]),
                     hide_index=True, width="stretch")
    with st.expander("경로 (좋아한 상품 → 거친 노드)"):
        names = {x["item_id"]: x["name"] for x in d["liked"]}
        st.dataframe(pd.DataFrame([{"좋아한 상품": names.get(p["liked_id"], p["liked_id"]), "거친 노드": p["via"],
                                    "관계": p["relation"], "몫": pct(p["share"])} for p in d["paths"]]),
                     hide_index=True, width="stretch")
    q = d.get("quote")
    if q:
        with st.expander("인용 구절의 원문"):
            st.markdown(f"> {q['ko']}")
            st.caption(f"영어 원문 ({SOURCES.get(q['source'], q['source'])}): {q['en']}")


st.title("SPiKE 추천 이유 · 숫자 상세")
st.caption("카드의 추천 이유가 모델이 계산한 점수의 몫에서 나온다는 것을 숫자로 봅니다. 모든 몫을 더하면 점수와 정확히 같습니다.")

try:
    doms = domains()
except (SpikeDown, SpikeToolError) as e:
    st.error(f"MCP 서버에 닿지 않아요: {e}\n\n./demo.sh up spike 로 SPiKE 서버를 켜고, demo 키(SPIKE_KEY)를 확인하세요.")
    st.stop()

qp = st.query_params                     # 주소로 바로 열기 (발표용 링크): 처음 한 번만 쓴다
linked = "domain" in qp and not st.session_state.get("linked")
with st.sidebar:
    st.header("손님")
    names = [d["domain"] for d in doms]
    want = qp.get("domain") if qp.get("domain") in names else "comics"
    domain = st.selectbox("도메인", names, index=names.index(want) if want in names else 0)
    basis = st.radio("기준", list(BASES), format_func=BASES.get,
                     index=list(BASES).index(qp.get("basis")) if qp.get("basis") in BASES else 0)
    value = st.text_input("값", value=qp.get("value") if linked and qp.get("value") else EXAMPLES.get(domain, {}).get(basis, ""),
                          key=f"v_{domain}_{basis}")
    n = st.number_input("상품 수", 1, 20, 6)
    go = st.button("추천과 이유 보기", type="primary", width="stretch")
    st.caption("기본값은 사이트 챗봇 시연에서 쓴 손님·상품입니다.")

if linked:
    st.session_state["linked"] = True
    go = True
if go:
    args = {"domain": domain, "n": int(n), "explain": "detail"}
    if basis == "user_items":
        args["user_items"] = [x.strip() for x in value.split(",") if x.strip()]
    else:
        args[basis] = value.strip()
    try:
        st.session_state["result"] = (domain, basis, value, client().call("recommend", args))
    except SpikeToolError as e:
        st.session_state.pop("result", None)
        st.error(str(e))
    except SpikeDown as e:
        st.session_state.pop("result", None)
        st.error(f"MCP 서버에 닿지 않아요: {e}")

if "result" in st.session_state:
    domain, basis, value, out = st.session_state["result"]
    st.markdown(f"**{domain}** · {BASES[basis]}: `{value}`")
    if out.get("reason_summary"):
        st.info(f"💡 {out['reason_summary']}")
    for w in out.get("warnings", []):
        st.caption(f"알림: {w}")
    items = out.get("items") or []
    if not items:
        st.warning("추천 상품이 없습니다.")
        st.stop()
    first = min(max(int(qp.get("item", 1)) - 1, 0), len(items) - 1) if str(qp.get("item", "1")).isdigit() else 0
    pick = st.selectbox("자세히 볼 상품", range(len(items)), index=first,
                        format_func=lambda k: f"{items[k]['rank']}위 · {items[k]['name']} · {KINDS.get(items[k].get('reason_kind'), '-')}")
    detail_view(items[pick])
    st.divider()
    with st.expander(f"추천 목록 전체 ({len(items)}개)와 카드 이유"):
        st.dataframe(pd.DataFrame([{"순위": it["rank"], "상품": it["name"], "근거": KINDS.get(it.get("reason_kind"), "-"),
                                    "카드의 이유": it.get("reason") or "-"} for it in items]),
                     hide_index=True, width="stretch")
else:
    st.info("왼쪽에서 도메인과 손님을 고르고 '추천과 이유 보기'를 누르세요.")
