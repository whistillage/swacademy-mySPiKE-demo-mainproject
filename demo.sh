#!/usr/bin/env bash
# mySPiKE 시연: SPiKE 서버 둘(MCP, A2A 에이전트)과 사이트 넷(interior, supplement, wine, comics)을 켜고 끈다.
#
#   ./demo.sh up [이름…]      켠다. 이름이 없으면 전부. SPiKE 서버는 늘 먼저 켠다 (켜져 있으면 그대로)
#   ./demo.sh down [이름…]    끈다. 이름이 없으면 사이트 전부 + SPiKE 서버. spike = SPiKE 서버 둘
#   ./demo.sh status          무엇이 켜져 있는지, 주소, 각 저장소의 커밋
#   ./demo.sh check           시연 전 점검: 키·설정 파일이 있는지 (값은 보이지 않는다), docker, 이미지, 포트
#   ./demo.sh build [이름…]   docker 사이트의 이미지를 다시 만든다 (코드나 포트를 바꾼 뒤)
#   ./demo.sh logs 이름       최근 로그 (mcp, a2a, comics, wine, supplement, interior, explain). 키 모양 글자는 가린다
#
#   장애 연습 (한 번에 하나):
#   ./demo.sh break 경우 [사이트]  mcp | agent | agent-claude | key 사이트 | site-claude 사이트
#                             (MCP 끄기, 에이전트 끄기, 에이전트를 Claude 키 없이, 사이트에 틀린 SPiKE 키, 사이트를 Claude 키 없이)
#   ./demo.sh fix             되돌리기
#   ./demo.sh probe [사이트…]  사이트마다 페이지 추천 하나와 챗봇 한 마디로 지금 상태를 본다 (Claude 를 부른다)
#   ./demo.sh drill [사이트…]  정상 + 5가지 경우를 차례로 내고 probe → 결과표 (/tmp/mySPiKE-demo/drill-*.md)
#
# 이름: spike, interior, supplement, wine, comics, explain. 폴더·포트는 demo.conf.
#   explain = 추천 이유 숫자 상세 화면 (explain_view/). 이름 없이 up 하면 켜지지 않는다 (./demo.sh up explain).
#             처음 켤 때 explain_view/.venv 를 만든다 (1분쯤)
# 키는 실행할 때 파일에서 읽어 해당 프로세스·컨테이너에만 넘긴다. 화면·로그에 쓰지 않는다.
#   SPiKE 사이트 키 = mySPiKE-serving/configs/keys.json (사이트마다 하나, 숫자 상세 화면은 "demo")
#   Claude 키      = demo.conf 의 ANTHROPIC_ENV (에이전트, comics, wine, supplement). interior 는 interior-api/.env
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
CONF=${DEMO_CONF:-$HERE/demo.conf}
[ -f "$CONF" ] || { echo "설정 파일이 없어요: $CONF"; exit 2; }
. "$CONF"
mkdir -p "$LOG_DIR"

SITES=(interior supplement wine comics)
export COMPOSE_BAKE=false   # 이 컴퓨터의 docker 에서 compose build 가 bake 없이 되는 길

say()  { printf '%s\n' "$*"; }
warn() { printf '  ! %s\n' "$*"; }

# ---------- 작은 도구 ----------
port_open() { (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null; }
http_code() { curl -s -o /dev/null -m 5 -w '%{http_code}' "$1" 2>/dev/null || true; }
wait_http() {  # 주소 초: 200~399 가 올 때까지 기다린다
  local url=$1 n=$2 i c
  for ((i = 0; i < n; i += 2)); do
    c=$(http_code "$url"); [[ $c =~ ^[23] ]] && return 0
    sleep 2
  done
  return 1
}
load_anthropic() { [ -f "$ANTHROPIC_ENV" ] && { set -a; . "$ANTHROPIC_ENV"; set +a; }; }
site_key() {  # 사이트 이름 → SPiKE 키 (없으면 빈 줄). 출력은 변수로만 받는다
  (cd "$SERVING_DIR" && .venv/bin/python -c '
import sys
from serving.keys import read_keys
k = [s.key for s in read_keys().sites if s.site == sys.argv[1]]
print(k[0] if k else "")' "$1" 2>/dev/null)
}
mask() { sed -E 's/spk_[A-Za-z0-9_-]+/spk_***/g; s/sk-ant-[A-Za-z0-9_-]+/sk-ant-***/g'; }
commit_of() {  # 폴더 → "짧은커밋 [수정 있음] [안 올린 커밋 N]"
  local d=$1 h dirty ahead
  h=$(git -C "$d" log -1 --format=%h 2>/dev/null) || { echo "-"; return; }
  dirty=$(git -C "$d" status --porcelain 2>/dev/null | head -1)
  ahead=$(git -C "$d" rev-list --count '@{u}..HEAD' 2>/dev/null || echo "")
  printf '%s%s%s' "$h" "${dirty:+ [수정 있음]}" "$([ -n "$ahead" ] && [ "$ahead" != 0 ] && echo " [안 올린 커밋 $ahead]")"
}

# ---------- 프로세스 (MCP, A2A, comics): 번호 파일로만 끈다 ----------
proc_pid()   { local f="$LOG_DIR/$1.pid"; [ -f "$f" ] && cat "$f"; }
proc_alive() { local p; p=$(proc_pid "$1") && [ -n "$p" ] && kill -0 "$p" 2>/dev/null; }
proc_start() {  # 이름 폴더 명령…  (부른 셸의 환경 변수를 물려받는다. 새 세션이라 이 스크립트가 끝나도 남는다)
  local name=$1 dir=$2; shift 2
  rm -f "$LOG_DIR/$name.pid"
  (cd "$dir" && exec setsid bash -c 'echo $$ > "$0"; exec "$@"' "$LOG_DIR/$name.pid" "$@" \
      > "$LOG_DIR/$name.log" 2>&1 < /dev/null &)
  local i; for ((i = 0; i < 20; i++)); do [ -s "$LOG_DIR/$name.pid" ] && return 0; sleep 0.1; done
}
proc_stop() {
  local name=$1 p i
  proc_alive "$name" || { rm -f "$LOG_DIR/$name.pid"; return 0; }
  p=$(proc_pid "$name")
  kill -- "-$p" 2>/dev/null || kill "$p" 2>/dev/null
  for ((i = 0; i < 20; i++)); do kill -0 "$p" 2>/dev/null || break; sleep 0.5; done
  kill -0 "$p" 2>/dev/null && kill -9 -- "-$p" 2>/dev/null
  rm -f "$LOG_DIR/$name.pid"
}
start_proc_checked() {  # 이름 포트 (나머지는 proc_start 에)
  local name=$1 port=$2; shift 2
  if proc_alive "$name"; then say "  $name: 이미 켜져 있음"; return 0; fi
  if port_open "$port"; then warn "$name: 포트 $port 를 다른 프로그램이 쓰고 있어요 (켜지 않음)"; return 1; fi
  proc_start "$name" "$@"
}

# ---------- SPiKE 서버 ----------
spike_up() {
  say "SPiKE 서버"
  start_proc_checked mcp "$MCP_PORT" "$SERVING_DIR" .venv/bin/python mcp_server.py --transport http \
      --host 0.0.0.0 --allow-host host.docker.internal --port "$MCP_PORT" || return 1
  # 에이전트만 Claude 키를 받는다
  ( load_anthropic
    start_proc_checked a2a "$A2A_PORT" "$SERVING_DIR" .venv/bin/python a2a_server.py \
        --host 0.0.0.0 --port "$A2A_PORT" --mcp-url "http://127.0.0.1:$MCP_PORT/mcp" ) || return 1
  wait_spike
}
start_a2a_nokey() {  # 장애 연습: 에이전트를 Claude 키 없이 (에이전트는 켜지지만 추천하지 못한다고 답한다)
  ( unset ANTHROPIC_API_KEY ANTHROPIC_WORKSPACE_ID
    start_proc_checked a2a "$A2A_PORT" "$SERVING_DIR" .venv/bin/python a2a_server.py \
        --host 0.0.0.0 --port "$A2A_PORT" --mcp-url "http://127.0.0.1:$MCP_PORT/mcp" )
  wait_http "http://127.0.0.1:$A2A_PORT/.well-known/agent-card.json" 60 || { warn "A2A 에이전트가 켜지지 않았어요"; return 1; }
}
wait_spike() {
  local i
  for ((i = 0; i < 120; i++)); do port_open "$MCP_PORT" && break; sleep 1; done
  port_open "$MCP_PORT" || { warn "MCP 가 켜지지 않았어요: ./demo.sh logs mcp"; return 1; }
  wait_http "http://127.0.0.1:$A2A_PORT/.well-known/agent-card.json" 60 \
      || { warn "A2A 에이전트가 켜지지 않았어요: ./demo.sh logs a2a"; return 1; }
  say "  MCP http://localhost:$MCP_PORT/mcp, A2A http://localhost:$A2A_PORT/ 켜짐"
}
spike_down() { proc_stop a2a; proc_stop mcp; say "SPiKE 서버 꺼짐"; }

# 장애 연습 스위치 (break 가 정한다): 이 사이트를 틀린 SPiKE 키로 / Claude 키 없이 켠다
WRONG_KEY_SITE=""
NO_CLAUDE_SITE=""

# 사이트에 넘기는 SPiKE 키 (부른 서브셸에서만)
export_site_key() {
  export SPIKE_KEY
  if [ "$WRONG_KEY_SITE" = "$1" ]; then SPIKE_KEY="spk_${1}_wrong0000000000000000000000"; return; fi
  SPIKE_KEY=$(site_key "$1")
  [ -n "$SPIKE_KEY" ] || warn "$1: SPiKE 키가 없어요 (configs/keys.json). 사이트는 SPiKE 없이 켜진다"
}
# 사이트에 넘기는 Claude 키 (장애 연습 중인 사이트에는 넘기지 않는다)
site_anthropic() {
  if [ "$NO_CLAUDE_SITE" = "$1" ]; then unset ANTHROPIC_API_KEY ANTHROPIC_WORKSPACE_ID; else load_anthropic; fi
}
spike_env_for_container() {
  export_site_key "$1"
  export SPIKE_MCP_URL="http://host.docker.internal:$MCP_PORT/mcp"
  export SPIKE_AGENT_URL="http://host.docker.internal:$A2A_PORT/"
}
# 사이트의 compose 파일 (+ Claude 키 없이 켤 때 파일 속 키를 가리는 덧씌우기: overrides/)
compose_files() {
  local base=$1 site=$2
  printf '%s\n' -f "$base"
  if [ "$NO_CLAUDE_SITE" = "$site" ] && [ -f "$HERE/overrides/$site-no-claude.yml" ]; then
    printf '%s\n' -f "$HERE/overrides/$site-no-claude.yml"
  fi
}

# ---------- 사이트: 켜기 (기다리지 않음) ----------
need_images() {  # 사이트 이미지…: 없으면 build 를 안내하고 실패
  local s=$1 img missing=""; shift
  for img in "$@"; do docker image inspect "$img" > /dev/null 2>&1 || missing+=" $img"; done
  [ -z "$missing" ] && return 0
  warn "$s: 이미지가 없어요:$missing → ./demo.sh build $s"; return 1
}
compose_up() {  # 사이트 폴더 compose파일 서비스…  (설정·환경 변수가 바뀌었으면 compose 가 컨테이너를 다시 만든다)
  local s=$1 dir=$2 file=$3 files; shift 3
  mapfile -t files < <(compose_files "$file" "$s")
  (cd "$dir" && docker compose "${files[@]}" up -d --no-build "$@") > "$LOG_DIR/$s.compose.log" 2>&1 \
      || { warn "$s: docker compose up 실패: $LOG_DIR/$s.compose.log"; tail -5 "$LOG_DIR/$s.compose.log" | mask; return 1; }
}
start_interior() {
  need_images interior interior-api-api interior-api-worker interior-api-web || return 1
  # Claude 키 등은 interior-api/.env 에서 compose 가 읽는다
  ( spike_env_for_container interior; export INTERIOR_DATA_OUT="$INTERIOR_DATA_DIR/out"
    compose_up interior "$INTERIOR_DIR" compose.yaml )
}
start_supplement() {
  need_images supplement oni-api oni-web || return 1
  ( site_anthropic supplement; spike_env_for_container supplement; compose_up supplement "$SUPPLEMENT_DIR" docker-compose.yml api web )
}
start_wine() {
  need_images wine seollem-app || return 1
  ( site_anthropic wine; spike_env_for_container wine; compose_up wine "$WINE_DIR" docker-compose.yml db app )
}
start_explain() {  # 추천 이유 숫자 상세 화면: 이 컴퓨터에서 바로 켠다. venv 가 없으면 먼저 만든다
  local dir="$HERE/explain_view"
  if [ ! -x "$dir/.venv/bin/streamlit" ]; then
    say "  explain: 처음이라 $dir/.venv 를 만들어요 (1분쯤)"
    (cd "$dir" && python3 -m venv .venv && .venv/bin/pip install -q -r requirements.txt) > "$LOG_DIR/explain.setup.log" 2>&1 \
      || { warn "explain: venv 를 만들지 못했어요 ($LOG_DIR/explain.setup.log)"; return 1; }
  fi
  ( export_site_key demo
    export SPIKE_MCP_URL="http://127.0.0.1:$MCP_PORT/mcp"
    start_proc_checked explain "$EXPLAIN_PORT" "$dir" .venv/bin/streamlit run app.py \
        --server.port "$EXPLAIN_PORT" --server.headless true )
}
start_comics() {  # docker 가 아니라 이 컴퓨터에서 바로 켠다 (SPiKE 는 127.0.0.1 로)
  ( site_anthropic comics
    export_site_key comics
    export SPIKE_MCP_URL="http://127.0.0.1:$MCP_PORT/mcp" SPIKE_AGENT_URL="http://127.0.0.1:$A2A_PORT/"
    start_proc_checked comics "$COMICS_WEB_PORT" "$COMICS_DIR" .venv/bin/streamlit run app.py \
        --server.port "$COMICS_WEB_PORT" --server.headless true )
}

# ---------- 사이트: 다 켜졌는지 기다리기 ----------
wait_site() {
  local s=$1
  case $s in
    interior)
      wait_http "http://127.0.0.1:$INTERIOR_API_PORT/actuator/health" 300 || { warn "interior api 가 아직이에요 (처음엔 3분쯤)"; return 1; }
      wait_http "http://127.0.0.1:$INTERIOR_WEB_PORT/" 120 || { warn "interior 웹이 아직이에요"; return 1; } ;;
    supplement)
      wait_http "http://127.0.0.1:$SUPPLEMENT_API_PORT/health" 300 || { warn "supplement api 가 아직이에요"; return 1; }
      wait_http "http://127.0.0.1:$SUPPLEMENT_WEB_PORT/" 120 || { warn "supplement 웹이 아직이에요"; return 1; } ;;
    wine)   wait_http "http://127.0.0.1:$WINE_WEB_PORT/_stcore/health" 180 || { warn "wine 이 아직이에요"; return 1; } ;;
    comics) wait_http "http://127.0.0.1:$COMICS_WEB_PORT/_stcore/health" 120 || { warn "comics 가 아직이에요: ./demo.sh logs comics"; return 1; } ;;
    explain) wait_http "http://127.0.0.1:$EXPLAIN_PORT/_stcore/health" 120 || { warn "explain 이 아직이에요: ./demo.sh logs explain"; return 1; } ;;
  esac
  say "  $s 켜짐: $(site_url "$s")"
}
site_url() {
  case $1 in
    interior)   echo "http://localhost:$INTERIOR_WEB_PORT" ;;
    supplement) echo "http://localhost:$SUPPLEMENT_WEB_PORT" ;;
    wine)       echo "http://localhost:$WINE_WEB_PORT" ;;
    comics)     echo "http://localhost:$COMICS_WEB_PORT" ;;
    explain)    echo "http://localhost:$EXPLAIN_PORT" ;;
  esac
}

stop_site() {
  case $1 in
    interior)   (cd "$INTERIOR_DIR" && docker compose stop) > /dev/null 2>&1 ;;
    supplement) (cd "$SUPPLEMENT_DIR" && docker compose stop api web) > /dev/null 2>&1 ;;
    wine)       (cd "$WINE_DIR" && docker compose stop app db) > /dev/null 2>&1 ;;
    comics)     proc_stop comics ;;
    explain)    proc_stop explain ;;
  esac
  say "$1 꺼짐"
}

build_site() {
  say "$1 이미지 만들기 (로그 $LOG_DIR/$1.build.log)"
  case $1 in
    interior)   (cd "$INTERIOR_DIR" && docker compose build api worker web) ;;
    supplement) (cd "$SUPPLEMENT_DIR" && docker compose build api web) ;;
    wine)       (cd "$WINE_DIR" && DOCKER_BUILDKIT=0 docker build -t seollem-app .) ;;
    comics|explain) say "  $1 은 docker 이미지가 없어요 (건너뜀)"; return 0 ;;
  esac > "$LOG_DIR/$1.build.log" 2>&1 && say "  끝" || { warn "실패: $LOG_DIR/$1.build.log"; tail -5 "$LOG_DIR/$1.build.log" | mask; return 1; }
}

# ---------- 상태 ----------
row() { printf '%s\t%s\t%s\t%s\n' "$@"; }
up_or_down() { [[ $(http_code "$1") =~ ^[23] ]] && echo "켜짐" || echo "꺼짐"; }
port_state() { port_open "$1" && echo "켜짐" || echo "꺼짐"; }
status() {
  status_rows | column -t -s $'\t'; say ""
  [ -s "$LOG_DIR/broken" ] && say "장애 연습 중: $(cat "$LOG_DIR/broken") → 되돌리기: ./demo.sh fix"
  say "로그: $LOG_DIR (./demo.sh logs 이름)"
}
status_rows() {
  local mcp a2a
  proc_alive mcp && port_open "$MCP_PORT" && mcp="켜짐" || mcp="꺼짐"
  a2a=$(up_or_down "http://127.0.0.1:$A2A_PORT/.well-known/agent-card.json")
  row "이름" "상태" "주소" "커밋"
  row "SPiKE MCP"        "$mcp" "http://localhost:$MCP_PORT/mcp" "serving $(commit_of "$SERVING_DIR")"
  row "SPiKE A2A"        "$a2a" "http://localhost:$A2A_PORT/" ""
  row "interior 웹"      "$(up_or_down "http://127.0.0.1:$INTERIOR_WEB_PORT/")" "http://localhost:$INTERIOR_WEB_PORT" "web $(commit_of "$INTERIOR_WEB_DIR")"
  row "interior api"     "$(up_or_down "http://127.0.0.1:$INTERIOR_API_PORT/actuator/health")" "http://localhost:$INTERIOR_API_PORT" "api $(commit_of "$INTERIOR_DIR")"
  row "interior DB·redis" "$(port_state "$INTERIOR_DB_PORT")·$(port_state "$INTERIOR_REDIS_PORT")" "localhost:$INTERIOR_DB_PORT, :$INTERIOR_REDIS_PORT" "data $(commit_of "$INTERIOR_DATA_DIR")"
  row "supplement 웹"    "$(up_or_down "http://127.0.0.1:$SUPPLEMENT_WEB_PORT/")" "http://localhost:$SUPPLEMENT_WEB_PORT" "$(commit_of "$SUPPLEMENT_DIR")"
  row "supplement api"   "$(up_or_down "http://127.0.0.1:$SUPPLEMENT_API_PORT/health")" "http://localhost:$SUPPLEMENT_API_PORT" ""
  row "wine"             "$(up_or_down "http://127.0.0.1:$WINE_WEB_PORT/_stcore/health")" "http://localhost:$WINE_WEB_PORT" "$(commit_of "$WINE_DIR")"
  row "wine DB"          "$(port_state "$WINE_DB_PORT")" "localhost:$WINE_DB_PORT" ""
  row "comics"           "$(up_or_down "http://127.0.0.1:$COMICS_WEB_PORT/_stcore/health")" "http://localhost:$COMICS_WEB_PORT" "$(commit_of "$COMICS_DIR")"
  row "숫자 상세 화면"   "$(up_or_down "http://127.0.0.1:$EXPLAIN_PORT/_stcore/health")" "http://localhost:$EXPLAIN_PORT" "demo $(commit_of "$HERE")"
}

# ---------- 시연 전 점검 (값은 보이지 않는다) ----------
ok=0; bad=0; warn=0
mark() { if [ "$1" = 0 ]; then say "  ✓ $2"; ok=$((ok + 1)); else say "  ✗ $2${3:+ → $3}"; bad=$((bad + 1)); fi; }
# 간편 로그인·결제 (선택): 없거나 어긋나면 그 기능만 꺼진다. 값은 읽어 맞는지만 보고, 보이지 않는다
login_checks() {
  python3 - "$INTERIOR_DIR/.env" "$INTERIOR_WEB_DIR/.env.local" "$WINE_DIR/.streamlit/secrets.toml" \
      "$INTERIOR_WEB_PORT" "$WINE_WEB_PORT" <<'PY'
import re, sys, tomllib
api_env, web_env, wine_secrets, interior_port, wine_port = sys.argv[1:]
def env(path):
    d = {}
    try:
        for line in open(path, encoding="utf-8"):
            m = re.match(r"\s*(?:export\s+)?([A-Za-z_]+)\s*=\s*(.*)", line)
            if m:
                d[m.group(1)] = m.group(2).split(" #")[0].strip().strip("\"'")
    except OSError:
        pass
    return d
api, web = env(api_env), env(web_env)
try:
    auth = tomllib.load(open(wine_secrets, "rb")).get("auth", {})
except (OSError, tomllib.TOMLDecodeError):
    auth = {}
def line(ok, label, hint):
    print(("OK|" if ok else "WARN|") + label + ("" if ok else "|" + hint))
# wine 구글 로그인 (st.login): 클라이언트 ID·시크릿, 돌아올 주소의 포트
line(auth.get("client_id") and auth.get("client_secret"), "wine 구글 로그인 키 (secrets.toml [auth])",
     "구글 클라우드 콘솔의 웹 클라이언트 ID·보안 비밀 (README '콘솔 등록')")
want = f"http://localhost:{wine_port}/oauth2callback"
line(auth.get("redirect_uri") == want, f"wine 구글 redirect_uri = {want}", "secrets.toml 의 redirect_uri 를 고치고, 콘솔의 리디렉션 URI 에도")
# interior 구글 로그인 (버튼): 웹(빌드에 들어감)과 서버가 같은 클라이언트 ID
gid = web.get("NEXT_PUBLIC_GOOGLE_CLIENT_ID", "")
line(bool(gid), "interior 구글 클라이언트 ID (interior-web/.env.local)", "NEXT_PUBLIC_GOOGLE_CLIENT_ID (바꾼 뒤 ./demo.sh build interior)")
line(bool(gid) and gid in [x.strip() for x in api.get("INTERIOR_GOOGLE_CLIENT_IDS", "").split(",")],
     "interior 구글: 서버(INTERIOR_GOOGLE_CLIENT_IDS)에 웹과 같은 ID", "interior-api/.env 의 INTERIOR_GOOGLE_CLIENT_IDS 에 같은 값")
# interior 카카오 로그인: 서버가 REST API 키로 로그인 주소를 만들고 코드를 토큰으로 바꾼다
line(api.get("INTERIOR_KAKAO_APP_ID") and api.get("INTERIOR_KAKAO_REST_API_KEY"), "interior 카카오 앱 ID·REST API 키",
     "카카오 developers 의 앱 (README '콘솔 등록')")
want = f"http://localhost:{interior_port}/auth/kakao/callback"
line(want in [x.strip() for x in api.get("INTERIOR_KAKAO_WEB_REDIRECT_URIS", "").split(",")],
     f"interior 카카오 돌아올 주소에 {want}", "INTERIOR_KAKAO_WEB_REDIRECT_URIS 에 더하고, 콘솔의 리다이렉트 URI 에도")
line(bool(api.get("INTERIOR_KAKAO_CLIENT_SECRET")), "interior 카카오 클라이언트 시크릿",
     "콘솔에서 시크릿을 켰다면 꼭 필요 (값이 다르면 KOE010)")
# interior 결제 (토스 테스트 키)
line(api.get("TOSS_SECRET_KEY") and web.get("NEXT_PUBLIC_TOSS_CLIENT_KEY"), "interior 결제 (토스 테스트 키 둘)",
     "interior-api/.env TOSS_SECRET_KEY, interior-web/.env.local NEXT_PUBLIC_TOSS_CLIENT_KEY")
PY
}
has_var() { grep -Eq "^[[:space:]]*(export[[:space:]]+)?$2[[:space:]]*=[[:space:]]*[\"']?[^\"'[:space:]]" "$1" 2>/dev/null; }
check() {
  say "키·설정 파일"
  local s k
  [ -x "$SERVING_DIR/.venv/bin/python" ]; mark $? "mySPiKE-serving 의 .venv (SPiKE 키를 읽고 서버를 켜는 데 쓴다)" \
      "mySPiKE-serving 에서 python3 -m venv .venv && .venv/bin/pip install -r requirements.txt"
  for s in "${SITES[@]}"; do
    k=$(site_key "$s"); [ -n "$k" ]; mark $? "SPiKE 키: $s" "mySPiKE-serving 에서 python tools/make_key.py"
  done
  k=$(site_key demo); [ -n "$k" ]; mark $? "SPiKE 키: demo (숫자 상세 화면)" \
      "mySPiKE-serving 에서 python tools/make_key.py demo comics interior_dining interior_room supplement wine"
  "$HERE/tools/sync_clients.sh" --check > /dev/null 2>&1; mark $? "SPiKE 클라이언트: 사이트 네 곳의 spike_client.py 가 원본과 같음" \
      "tools/sync_clients.sh 로 다시 복사"
  has_var "$ANTHROPIC_ENV" ANTHROPIC_API_KEY; mark $? "Claude 키 (에이전트·comics·wine·supplement)" "$ANTHROPIC_ENV 에 export ANTHROPIC_API_KEY=…"
  has_var "$ANTHROPIC_ENV" ANTHROPIC_WORKSPACE_ID; mark $? "Claude 작업 공간 ID" "$ANTHROPIC_ENV 에 export ANTHROPIC_WORKSPACE_ID=…"
  for k in POSTGRES_PASSWORD ANTHROPIC_API_KEY INTERIOR_INTERNAL_TOKEN; do
    has_var "$INTERIOR_DIR/.env" "$k"; mark $? "interior-api/.env: $k" "팀 공유 시트(interior-env-keys)"
  done
  [ -f "$INTERIOR_WEB_DIR/.env.local" ]; mark $? "interior-web/.env.local (구글 로그인 등, 이미지 만들 때 들어감)" ".env.example 을 복사"
  [ -f "$WINE_DIR/.streamlit/secrets.toml" ]; mark $? "wine .streamlit/secrets.toml (구글 로그인)" "secrets.toml.example 을 복사"
  [ -d "$INTERIOR_DATA_DIR/out/backend" ]; mark $? "interior-data/out (상품·리뷰어 데이터)" "interior-api README '팀원 셋업'"
  say "간편 로그인·결제 (선택: 없으면 그 기능만 꺼진다)"
  local kind label hint
  while IFS='|' read -r kind label hint; do
    if [ "$kind" = OK ]; then say "  ✓ $label"; ok=$((ok + 1)); else say "  △ $label → $hint"; warn=$((warn + 1)); fi
  done < <(login_checks)
  say "docker"
  docker info > /dev/null 2>&1; mark $? "docker 엔진" "sudo service docker start"
  for k in interior-api-api interior-api-worker interior-api-web oni-api oni-web seollem-app; do
    docker image inspect "$k" > /dev/null 2>&1; mark $? "이미지 $k" "./demo.sh build"
  done
  say "포트 (꺼져 있을 때 비어 있어야 한다)"
  local p
  for p in "$MCP_PORT" "$A2A_PORT" "$INTERIOR_WEB_PORT" "$INTERIOR_API_PORT" "$INTERIOR_DB_PORT" "$INTERIOR_REDIS_PORT" \
           "$SUPPLEMENT_WEB_PORT" "$SUPPLEMENT_API_PORT" "$WINE_WEB_PORT" "$WINE_DB_PORT" "$COMICS_WEB_PORT" "$EXPLAIN_PORT"; do
    if port_open "$p"; then say "  · $p 사용 중 (시연이 켜져 있으면 정상)"; else say "  · $p 비어 있음"; fi
  done
  say ""
  say "점검: 통과 $ok, 문제 $bad, 주의 $warn (문제 = 시연이 안 됨, 주의 = 그 기능만 꺼짐)"
  [ "$bad" = 0 ]
}

logs() {
  case ${1:-} in
    mcp|a2a|comics|explain) tail -n 40 "$LOG_DIR/$1.log" 2>/dev/null | mask || say "로그 없음" ;;
    interior)   (cd "$INTERIOR_DIR" && docker compose logs --tail 40 api worker web) 2>&1 | mask ;;
    supplement) (cd "$SUPPLEMENT_DIR" && docker compose logs --tail 40 api web) 2>&1 | mask ;;
    wine)       (cd "$WINE_DIR" && docker compose logs --tail 40 app) 2>&1 | mask ;;
    *) say "이름: mcp, a2a, comics, interior, supplement, wine, explain"; return 2 ;;
  esac
}

# ---------- 장애 연습: 한 번에 하나만 ----------
BROKEN="$LOG_DIR/broken"
CASES="mcp agent agent-claude key site-claude"
broken_now() { [ -s "$BROKEN" ] && cat "$BROKEN"; }
case_name() {
  case $1 in
    none) echo "정상" ;;
    mcp) echo "MCP 서버 꺼짐" ;;
    agent) echo "A2A 에이전트 꺼짐" ;;
    agent-claude) echo "에이전트의 Claude 없음" ;;
    key) echo "사이트 키 틀림" ;;
    site-claude) echo "사이트의 Claude 없음" ;;
  esac
}
health_url() {
  case $1 in
    interior)   echo "http://127.0.0.1:$INTERIOR_API_PORT/actuator/health" ;;
    supplement) echo "http://127.0.0.1:$SUPPLEMENT_API_PORT/health" ;;
    wine)       echo "http://127.0.0.1:$WINE_WEB_PORT/_stcore/health" ;;
    comics)     echo "http://127.0.0.1:$COMICS_WEB_PORT/_stcore/health" ;;
  esac
}
restart_site() {  # 사이트를 지금 스위치대로 다시 켜고 기다린다 (docker 사이트는 compose 가 바뀐 컨테이너만 다시 만든다)
  [ "$1" = comics ] && proc_stop comics
  "start_$1" && wait_site "$1"
}
break_case() {  # 경우 [사이트]
  local c=$1 s=${2:-}
  if [ -n "$(broken_now)" ]; then warn "이미 장애 연습 중: $(broken_now) → 먼저 ./demo.sh fix"; return 1; fi
  case $c in
    mcp|agent|agent-claude) s="" ;;
    key|site-claude)
      case $s in interior|supplement|wine|comics) ;; *) warn "사이트를 함께 주세요 (예: ./demo.sh break $c wine)"; return 2 ;; esac ;;
    *) warn "경우: $CASES"; return 2 ;;
  esac
  echo "$c${s:+ $s}" > "$BROKEN"     # 다시 켜다 실패해도 fix 로 되돌릴 수 있게 먼저 적는다
  case $c in
    mcp)          proc_stop mcp ;;
    agent)        proc_stop a2a ;;
    agent-claude) proc_stop a2a; start_a2a_nokey || return 1 ;;
    key)          WRONG_KEY_SITE=$s; restart_site "$s" > /dev/null || return 1 ;;
    site-claude)  NO_CLAUDE_SITE=$s; restart_site "$s" > /dev/null || return 1 ;;
  esac
  say "장애: $(case_name "$c")${s:+ ($s)}. 되돌리기: ./demo.sh fix"
}
fix_case() {
  local c s
  read -r c s < <(broken_now) || { say "장애 연습 중이 아니에요"; return 0; }
  WRONG_KEY_SITE=""; NO_CLAUDE_SITE=""
  case $c in
    mcp|agent)    spike_up > /dev/null || return 1 ;;
    agent-claude) proc_stop a2a; spike_up > /dev/null || return 1 ;;
    key|site-claude) restart_site "$s" > /dev/null || return 1 ;;
  esac
  rm -f "$BROKEN"
  say "되돌림: $(case_name "$c")${s:+ ($s)}"
}

# ---------- 점검: 사이트마다 페이지 추천 하나 + 챗봇 한 마디 (Claude 를 부른다) ----------
log_lines() { if [ -f "$1" ]; then wc -l < "$1"; else echo 0; fi; }
spike_calls() {  # 점검 전 MCP·A2A 로그 줄 수 → 그 뒤에 들어온 요청 (HTTP 상태별 횟수, 에이전트의 답 종류)
  local m a st
  m=$(tail -n +$(($1 + 1)) "$LOG_DIR/mcp.log" 2>/dev/null | grep -oE '"POST /mcp HTTP/1.1" [0-9]+' \
      | awk '{print $NF}' | sort | uniq -c | awk '{printf "%s×%s ", $2, $1}')
  a=$(tail -n +$(($2 + 1)) "$LOG_DIR/a2a.log" 2>/dev/null | grep -oE '"POST / HTTP/1.1" [0-9]+' \
      | awk '{print $NF}' | sort | uniq -c | awk '{printf "%s×%s ", $2, $1}')
  st=$(tail -n +$(($2 + 1)) "$LOG_DIR/a2a.log" 2>/dev/null | grep -oE '요청 [^ ]+ 대화 [^ ]+ 작업 [^ :]+: [A-Za-z_]+( [A-Za-z_]+)?' \
      | sed -E 's/.*: //' | sort | uniq -c | awk '{c=$1; $1=""; printf "%s×%s, ", substr($0, 2), c}')
  printf 'MCP %s· A2A %s%s' "${m:-0 }" "${a:-0 }" "${st:+(${st%, })}"
}
probe_one() {  # 사이트 → 화면에 몇 줄, $PROBE_OUT 에 JSON 한 줄 (경우 = $PROBE_CASE)
  local s=$1 m0 a0 json envs err="$LOG_DIR/probe-$1.err"
  if ! [[ $(http_code "$(health_url "$s")") =~ ^[23] ]]; then warn "$s: 꺼져 있어 건너뜀"; return 1; fi
  m0=$(log_lines "$LOG_DIR/mcp.log"); a0=$(log_lines "$LOG_DIR/a2a.log")
  case $s in
    comics)  # 켜진 comics 프로세스와 같은 SPiKE·Claude 환경 변수로 사이트 코드를 부른다 (값은 보이지 않는다)
      mapfile -t envs < <(tr '\0' '\n' < "/proc/$(proc_pid comics)/environ" | grep -E '^(SPIKE_|ANTHROPIC_)')
      json=$(cd "$COMICS_DIR" && env -i HOME="$HOME" PATH="$PATH" LANG=C.UTF-8 "${envs[@]}" \
             .venv/bin/python "$HERE/probe/comics.py" 2> "$err") ;;
    wine)       json=$(cd "$WINE_DIR" && docker compose exec -T app python - < "$HERE/probe/wine.py" 2> "$err") ;;
    supplement) json=$(cd "$SUPPLEMENT_DIR" && docker compose exec -T api python - < "$HERE/probe/supplement.py" 2> "$err") ;;
    interior)   json=$(python3 "$HERE/probe/interior.py" "http://127.0.0.1:$INTERIOR_API_PORT" \
                       "$INTERIOR_DATA_DIR/out/backend" 2> "$err") ;;
  esac
  json=$(printf '%s\n' "$json" | grep '^{' | tail -1)
  [ -n "$json" ] || { warn "$s: 점검 스크립트가 실패했어요 ($err)"; json="{\"site\": \"$s\", \"error\": true}"; }
  python3 - "$json" "$(spike_calls "$m0" "$a0")" "${PROBE_CASE:-none}" "$(case_name "${PROBE_CASE:-none}")" \
      "${PROBE_OUT:-$LOG_DIR/probe.jsonl}" <<'PY'
import json, sys
r, calls, case, case_name, out = json.loads(sys.argv[1]), sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5]
r.update(case=case, case_name=case_name, calls=calls)
with open(out, "a", encoding="utf-8") as f:
    f.write(json.dumps(r, ensure_ascii=False) + "\n")
p, c = r.get("page") or {}, r.get("chat") or {}
print(f"[{r['site']}] 페이지: {'SPiKE' if p.get('spike') else '대체'} ({p.get('note', '점검 실패')})")
if c:
    print(f"    챗봇: {c['by']} · SPiKE 도구: {c['spike_tool']} · 카드 {c['cards']} · {c['s']}초")
    print(f"    답: {' '.join(str(c['reply']).split())[:90]}")
print(f"    SPiKE 쪽 기록: {calls}")
PY
}
probe() {
  local s sites=("$@"); [ $# -eq 0 ] && sites=("${SITES[@]}")
  [ -n "$(broken_now)" ] && say "(장애 연습 중: $(broken_now))"
  for s in "${sites[@]}"; do probe_one "$s"; done
}

# ---------- 장애 연습 전체: 정상 + 5가지 경우, 결과표 ----------
drill_table() {  # jsonl → 마크다운 표
  python3 - "$1" <<'PY'
import json, sys
rows = [json.loads(l) for l in open(sys.argv[1], encoding="utf-8") if l.strip()]
print("| 경우 | 사이트 | 페이지 추천 | 챗봇 | SPiKE 도구 결과 | 카드 | 시간 | SPiKE 쪽 기록 | 챗봇의 답 (앞부분) |")
print("|---|---|---|---|---|---|---|---|---|")
for r in rows:
    p, c = r.get("page") or {}, r.get("chat") or {}
    cell = lambda x: str(x).replace("|", "/").replace("\n", " ")
    print("| " + " | ".join(cell(x) for x in [
        r["case_name"], r["site"], ("SPiKE · " if p.get("spike") else "대체 · ") + p.get("note", "점검 실패"),
        c.get("by", "-"), c.get("spike_tool", "-"), c.get("cards", "-"), f"{c['s']}초" if c else "-", r["calls"],
        " ".join(str(c.get("reply", "")).split())[:70]]) + " |")
PY
}
drill() {
  local s c sites=("$@") out
  [ $# -eq 0 ] && sites=("${SITES[@]}")
  [ -z "$(broken_now)" ] || { warn "장애 연습 중이에요: 먼저 ./demo.sh fix"; return 1; }
  for s in "${sites[@]}"; do
    [[ $(http_code "$(health_url "$s")") =~ ^[23] ]] || { warn "$s 가 꺼져 있어요: 먼저 ./demo.sh up"; return 1; }
  done
  out="$LOG_DIR/drill-$(date +%Y%m%d-%H%M%S)"; export PROBE_OUT="$out.jsonl"; : > "$PROBE_OUT"
  say "== 정상"; PROBE_CASE=none probe "${sites[@]}"
  for c in mcp agent agent-claude; do
    say "== $(case_name "$c")"; break_case "$c" || return 1
    PROBE_CASE=$c probe "${sites[@]}"
    fix_case || return 1
    say "  (사이트가 SPiKE 를 '꺼짐'으로 기억하는 시간 30초를 기다림)"; sleep 35
  done
  for c in key site-claude; do
    for s in "${sites[@]}"; do
      say "== $(case_name "$c"): $s"; break_case "$c" "$s" || return 1
      PROBE_CASE=$c probe_one "$s"
      fix_case || return 1
    done
  done
  drill_table "$PROBE_OUT" > "$out.md"
  say ""; say "결과표: $out.md"
}

# ---------- 이름 고르기 ----------
pick() {  # 인자 → 사이트 목록 (spike 는 빼고). 이름이 틀리면 실패
  local a
  for a in "$@"; do
    case $a in spike) ;; interior|supplement|wine|comics|explain) echo "$a" ;; *) say "모르는 이름: $a" >&2; return 2 ;; esac
  done
}

cmd=${1:-}; shift || true
case $cmd in
  up)
    sites=$(pick "$@") || exit 2
    [ $# -eq 0 ] && sites="${SITES[*]}"
    spike_up || exit 1
    started=()
    for s in $sites; do say "$s 켜는 중"; "start_$s" && started+=("$s"); done
    rc=0
    for s in "${started[@]}"; do wait_site "$s" || rc=1; done
    say ""; status; exit $rc ;;
  down)
    sites=$(pick "$@") || exit 2
    if [ $# -eq 0 ]; then
      for s in "${SITES[@]}"; do stop_site "$s"; done
      proc_alive explain && stop_site explain
      spike_down
      rm -f "$BROKEN"
    else
      for s in $sites; do stop_site "$s"; done
      [[ " $* " == *" spike "* ]] && spike_down
    fi ;;
  status) status ;;
  check)  check ;;
  build)
    sites=$(pick "$@") || exit 2
    [ $# -eq 0 ] && sites="interior supplement wine"
    rc=0; for s in $sites; do build_site "$s" || rc=1; done; exit $rc ;;
  logs)   logs "${1:-}" ;;
  break)  break_case "${1:-}" "${2:-}" ;;
  fix)    fix_case ;;
  probe)  sites=$(pick "$@") || exit 2; probe $sites ;;
  drill)  sites=$(pick "$@") || exit 2; drill $sites ;;
  *) sed -n '2,21p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
