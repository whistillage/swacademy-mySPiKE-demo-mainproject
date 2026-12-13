#!/usr/bin/env bash
# mySPiKE 시연: SPiKE 서버 둘(MCP, A2A 에이전트)과 사이트 넷(interior, supplement, wine, comics)을 켜고 끈다.
#
#   ./demo.sh up [이름…]      켠다. 이름이 없으면 전부. SPiKE 서버는 늘 먼저 켠다 (켜져 있으면 그대로)
#   ./demo.sh down [이름…]    끈다. 이름이 없으면 사이트 전부 + SPiKE 서버. spike = SPiKE 서버 둘
#   ./demo.sh status          무엇이 켜져 있는지, 주소, 각 저장소의 커밋
#   ./demo.sh check           시연 전 점검: 키·설정 파일이 있는지 (값은 보이지 않는다), docker, 이미지, 포트
#   ./demo.sh build [이름…]   docker 사이트의 이미지를 다시 만든다 (코드나 포트를 바꾼 뒤)
#   ./demo.sh logs 이름       최근 로그 (mcp, a2a, comics, wine, supplement, interior). 키 모양 글자는 가린다
#
# 이름: spike, interior, supplement, wine, comics. 폴더·포트는 demo.conf.
# 키는 실행할 때 파일에서 읽어 해당 프로세스·컨테이너에만 넘긴다. 화면·로그에 쓰지 않는다.
#   SPiKE 사이트 키 = mySPiKE-serving/configs/keys.json (사이트마다 하나)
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
  local i
  for ((i = 0; i < 120; i++)); do port_open "$MCP_PORT" && break; sleep 1; done
  port_open "$MCP_PORT" || { warn "MCP 가 켜지지 않았어요: ./demo.sh logs mcp"; return 1; }
  wait_http "http://127.0.0.1:$A2A_PORT/.well-known/agent-card.json" 60 \
      || { warn "A2A 에이전트가 켜지지 않았어요: ./demo.sh logs a2a"; return 1; }
  say "  MCP http://localhost:$MCP_PORT/mcp, A2A http://localhost:$A2A_PORT/ 켜짐"
}
spike_down() { proc_stop a2a; proc_stop mcp; say "SPiKE 서버 꺼짐"; }

# 사이트 컨테이너에 넘기는 SPiKE 주소와 키 (부른 서브셸에서만)
spike_env_for_container() {
  export SPIKE_KEY; SPIKE_KEY=$(site_key "$1")
  [ -n "$SPIKE_KEY" ] || warn "$1: SPiKE 키가 없어요 (configs/keys.json). 사이트는 SPiKE 없이 켜진다"
  export SPIKE_MCP_URL="http://host.docker.internal:$MCP_PORT/mcp"
  export SPIKE_AGENT_URL="http://host.docker.internal:$A2A_PORT/"
}

# ---------- 사이트: 켜기 (기다리지 않음) ----------
need_images() {  # 사이트 이미지…: 없으면 build 를 안내하고 실패
  local s=$1 img missing=""; shift
  for img in "$@"; do docker image inspect "$img" > /dev/null 2>&1 || missing+=" $img"; done
  [ -z "$missing" ] && return 0
  warn "$s: 이미지가 없어요:$missing → ./demo.sh build $s"; return 1
}
compose_up() {  # 사이트 폴더 서비스…
  local s=$1 dir=$2; shift 2
  (cd "$dir" && docker compose up -d --no-build "$@") > "$LOG_DIR/$s.compose.log" 2>&1 \
      || { warn "$s: docker compose up 실패: $LOG_DIR/$s.compose.log"; tail -5 "$LOG_DIR/$s.compose.log" | mask; return 1; }
}
start_interior() {
  need_images interior interior-api-api interior-api-worker interior-api-web || return 1
  # Claude 키 등은 interior-api/.env 에서 compose 가 읽는다
  ( spike_env_for_container interior; compose_up interior "$INTERIOR_DIR" )
}
start_supplement() {
  need_images supplement oni-api oni-web || return 1
  ( load_anthropic; spike_env_for_container supplement; compose_up supplement "$SUPPLEMENT_DIR" api web )
}
start_wine() {
  need_images wine seollem-app || return 1
  ( load_anthropic; spike_env_for_container wine; compose_up wine "$WINE_DIR" db app )
}
start_comics() {  # docker 가 아니라 이 컴퓨터에서 바로 켠다 (SPiKE 는 127.0.0.1 로)
  ( load_anthropic
    export SPIKE_KEY; SPIKE_KEY=$(site_key comics)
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
  esac
  say "  $s 켜짐: $(site_url "$s")"
}
site_url() {
  case $1 in
    interior)   echo "http://localhost:$INTERIOR_WEB_PORT" ;;
    supplement) echo "http://localhost:$SUPPLEMENT_WEB_PORT" ;;
    wine)       echo "http://localhost:$WINE_WEB_PORT" ;;
    comics)     echo "http://localhost:$COMICS_WEB_PORT" ;;
  esac
}

stop_site() {
  case $1 in
    interior)   (cd "$INTERIOR_DIR" && docker compose stop) > /dev/null 2>&1 ;;
    supplement) (cd "$SUPPLEMENT_DIR" && docker compose stop api web) > /dev/null 2>&1 ;;
    wine)       (cd "$WINE_DIR" && docker compose stop app db) > /dev/null 2>&1 ;;
    comics)     proc_stop comics ;;
  esac
  say "$1 꺼짐"
}

build_site() {
  say "$1 이미지 만들기 (로그 $LOG_DIR/$1.build.log)"
  case $1 in
    interior)   (cd "$INTERIOR_DIR" && docker compose build api worker web) ;;
    supplement) (cd "$SUPPLEMENT_DIR" && docker compose build api web) ;;
    wine)       (cd "$WINE_DIR" && DOCKER_BUILDKIT=0 docker build -t seollem-app .) ;;
    comics)     say "  comics 는 docker 이미지가 없어요 (건너뜀)"; return 0 ;;
  esac > "$LOG_DIR/$1.build.log" 2>&1 && say "  끝" || { warn "실패: $LOG_DIR/$1.build.log"; tail -5 "$LOG_DIR/$1.build.log" | mask; return 1; }
}

# ---------- 상태 ----------
row() { printf '%s\t%s\t%s\t%s\n' "$@"; }
up_or_down() { [[ $(http_code "$1") =~ ^[23] ]] && echo "켜짐" || echo "꺼짐"; }
port_state() { port_open "$1" && echo "켜짐" || echo "꺼짐"; }
status() { status_rows | column -t -s $'\t'; say ""; say "로그: $LOG_DIR (./demo.sh logs 이름)"; }
status_rows() {
  local mcp a2a
  proc_alive mcp && port_open "$MCP_PORT" && mcp="켜짐" || mcp="꺼짐"
  a2a=$(up_or_down "http://127.0.0.1:$A2A_PORT/.well-known/agent-card.json")
  row "이름" "상태" "주소" "커밋"
  row "SPiKE MCP"        "$mcp" "http://localhost:$MCP_PORT/mcp" "serving $(commit_of "$SERVING_DIR")"
  row "SPiKE A2A"        "$a2a" "http://localhost:$A2A_PORT/" ""
  row "interior 웹"      "$(up_or_down "http://127.0.0.1:$INTERIOR_WEB_PORT/")" "http://localhost:$INTERIOR_WEB_PORT" "web $(commit_of "$INTERIOR_DIR/../interior-web")"
  row "interior api"     "$(up_or_down "http://127.0.0.1:$INTERIOR_API_PORT/actuator/health")" "http://localhost:$INTERIOR_API_PORT" "api $(commit_of "$INTERIOR_DIR")"
  row "interior DB·redis" "$(port_state "$INTERIOR_DB_PORT")·$(port_state "$INTERIOR_REDIS_PORT")" "localhost:$INTERIOR_DB_PORT, :$INTERIOR_REDIS_PORT" "data $(commit_of "$INTERIOR_DIR/../interior-data")"
  row "supplement 웹"    "$(up_or_down "http://127.0.0.1:$SUPPLEMENT_WEB_PORT/")" "http://localhost:$SUPPLEMENT_WEB_PORT" "$(commit_of "$SUPPLEMENT_DIR")"
  row "supplement api"   "$(up_or_down "http://127.0.0.1:$SUPPLEMENT_API_PORT/health")" "http://localhost:$SUPPLEMENT_API_PORT" ""
  row "wine"             "$(up_or_down "http://127.0.0.1:$WINE_WEB_PORT/_stcore/health")" "http://localhost:$WINE_WEB_PORT" "$(commit_of "$WINE_DIR")"
  row "wine DB"          "$(port_state "$WINE_DB_PORT")" "localhost:$WINE_DB_PORT" ""
  row "comics"           "$(up_or_down "http://127.0.0.1:$COMICS_WEB_PORT/_stcore/health")" "http://localhost:$COMICS_WEB_PORT" "$(commit_of "$COMICS_DIR")"
}

# ---------- 시연 전 점검 (값은 보이지 않는다) ----------
ok=0; bad=0
mark() { if [ "$1" = 0 ]; then say "  ✓ $2"; ok=$((ok + 1)); else say "  ✗ $2${3:+ → $3}"; bad=$((bad + 1)); fi; }
has_var() { grep -Eq "^[[:space:]]*(export[[:space:]]+)?$2[[:space:]]*=[[:space:]]*[\"']?[^\"'[:space:]]" "$1" 2>/dev/null; }
check() {
  say "키·설정 파일"
  local s k
  for s in "${SITES[@]}"; do
    k=$(site_key "$s"); [ -n "$k" ]; mark $? "SPiKE 키: $s" "mySPiKE-serving 에서 python tools/make_key.py"
  done
  has_var "$ANTHROPIC_ENV" ANTHROPIC_API_KEY; mark $? "Claude 키 (에이전트·comics·wine·supplement)" "$ANTHROPIC_ENV 에 export ANTHROPIC_API_KEY=…"
  has_var "$ANTHROPIC_ENV" ANTHROPIC_WORKSPACE_ID; mark $? "Claude 작업 공간 ID" "$ANTHROPIC_ENV 에 export ANTHROPIC_WORKSPACE_ID=…"
  for k in POSTGRES_PASSWORD ANTHROPIC_API_KEY INTERIOR_INTERNAL_TOKEN; do
    has_var "$INTERIOR_DIR/.env" "$k"; mark $? "interior-api/.env: $k" "팀 공유 시트(interior-env-keys)"
  done
  [ -f "$INTERIOR_DIR/../interior-web/.env.local" ]; mark $? "interior-web/.env.local (구글 로그인 등, 이미지 만들 때 들어감)" ".env.example 을 복사"
  [ -f "$WINE_DIR/.streamlit/secrets.toml" ]; mark $? "wine .streamlit/secrets.toml (구글 로그인)" "secrets.toml.example 을 복사"
  [ -d "$INTERIOR_DIR/../interior-data/out/backend" ]; mark $? "interior-data/out (상품·리뷰어 데이터)" "interior-api README '팀원 셋업'"
  say "docker"
  docker info > /dev/null 2>&1; mark $? "docker 엔진" "sudo service docker start"
  for k in interior-api-api interior-api-worker interior-api-web oni-api oni-web seollem-app; do
    docker image inspect "$k" > /dev/null 2>&1; mark $? "이미지 $k" "./demo.sh build"
  done
  say "포트 (꺼져 있을 때 비어 있어야 한다)"
  local p
  for p in "$MCP_PORT" "$A2A_PORT" "$INTERIOR_WEB_PORT" "$INTERIOR_API_PORT" "$INTERIOR_DB_PORT" "$INTERIOR_REDIS_PORT" \
           "$SUPPLEMENT_WEB_PORT" "$SUPPLEMENT_API_PORT" "$WINE_WEB_PORT" "$WINE_DB_PORT" "$COMICS_WEB_PORT"; do
    if port_open "$p"; then say "  · $p 사용 중 (시연이 켜져 있으면 정상)"; else say "  · $p 비어 있음"; fi
  done
  say ""
  say "점검: 통과 $ok, 문제 $bad"
  [ "$bad" = 0 ]
}

logs() {
  case ${1:-} in
    mcp|a2a|comics) tail -n 40 "$LOG_DIR/$1.log" 2>/dev/null | mask || say "로그 없음" ;;
    interior)   (cd "$INTERIOR_DIR" && docker compose logs --tail 40 api worker web) 2>&1 | mask ;;
    supplement) (cd "$SUPPLEMENT_DIR" && docker compose logs --tail 40 api web) 2>&1 | mask ;;
    wine)       (cd "$WINE_DIR" && docker compose logs --tail 40 app) 2>&1 | mask ;;
    *) say "이름: mcp, a2a, comics, interior, supplement, wine"; return 2 ;;
  esac
}

# ---------- 이름 고르기 ----------
pick() {  # 인자 → 사이트 목록 (spike 는 빼고). 이름이 틀리면 실패
  local a
  for a in "$@"; do
    case $a in spike) ;; interior|supplement|wine|comics) echo "$a" ;; *) say "모르는 이름: $a" >&2; return 2 ;; esac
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
      spike_down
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
  *) sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
