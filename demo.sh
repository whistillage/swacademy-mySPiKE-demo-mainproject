#!/usr/bin/env bash
# mySPiKE 시연: SPiKE 서버 둘(MCP, A2A 에이전트)과 사이트 넷(interior, supplement, wine, comics)을 켜고 끈다.
# 모두 이 저장소의 compose.yaml 로 docker 에서 돈다 (그냥 docker compose up -d 해도 같다). 이 스크립트는 그 위에
# 기다리기, 상태 표, 시연 전 점검, 장애 연습을 더한다.
#
#   ./demo.sh up [이름…]      켠다. 이름이 없으면 전부. SPiKE 서버는 늘 먼저 켠다 (이미지가 없으면 처음에 만든다)
#   ./demo.sh down [이름…]    끈다. 이름이 없으면 전부 (DB 의 데이터는 남는다). spike = SPiKE 서버 둘
#   ./demo.sh status          무엇이 켜져 있는지, 주소, 각 저장소의 커밋
#   ./demo.sh check           시연 전 점검: 키·설정 파일이 있는지 (값은 보이지 않는다), docker, 이미지, 포트
#   ./demo.sh build [이름…]   이미지를 다시 만든다 (코드를 바꾼 뒤). 이름이 없으면 전부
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
#   explain = 추천 이유 숫자 상세 화면 (explain_view/). docker 가 아니라 이 컴퓨터에서 켠다. 이름 없이 up 하면
#             켜지지 않는다 (./demo.sh up explain). 처음 켤 때 explain_view/.venv 를 만든다 (1분쯤)
# 키는 .env 에서 compose 가 읽는다 (tools/make_env.sh 가 아래 파일들로 만든다. git 에 없음). 화면·로그에 쓰지 않는다.
#   SPiKE 사이트 키 = mySPiKE-serving/configs/keys.json (사이트마다 하나, 숫자 상세 화면은 "demo")
#   Claude 키      = demo.conf 의 ANTHROPIC_ENV (에이전트, comics, wine, supplement). interior 는 interior-api/.env
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
CONF=${DEMO_CONF:-$HERE/demo.conf}
[ -f "$CONF" ] || { echo "설정 파일이 없어요: $CONF"; exit 2; }
# shellcheck source=/dev/null
. "$CONF"
mkdir -p "$LOG_DIR"

SITES=(interior supplement wine comics)
export COMPOSE_BAKE=false   # 이 컴퓨터의 docker 에서 compose build 가 bake 없이 되는 길
for f in common proc spike sites status check outage probe; do
  # shellcheck source=/dev/null
  . "$HERE/lib/$f.sh"
done

# ---------- 이름 고르기 ----------
pick() {  # 인자 → 사이트 목록 (spike 는 빼고). 이름이 틀리면 실패
  local a
  for a in "$@"; do
    case $a in spike) ;; interior|supplement|wine|comics|explain) echo "$a" ;; *) say "모르는 이름: $a" >&2; return 2 ;; esac
  done
}
choose() {  # 인자 → 전역 배열 sites. 이름이 틀리면 실패
  local n; n=$(pick "$@") || return 2
  read -ra sites <<<"${n//$'\n'/ }"
}

sites=()
cmd=${1:-}; shift || true
case $cmd in
  up)
    choose "$@" || exit 2
    [ $# -eq 0 ] && sites=("${SITES[@]}")
    spike_up || exit 1
    started=()
    for s in "${sites[@]}"; do say "$s 켜는 중"; start_one "$s" && started+=("$s"); done
    rc=0
    for s in "${started[@]}"; do wait_site "$s" || rc=1; done
    say ""; status; exit $rc ;;
  down)
    choose "$@" || exit 2
    if [ $# -eq 0 ]; then
      dc down > "$LOG_DIR/down.compose.log" 2>&1 || { warn "docker compose down 실패: $LOG_DIR/down.compose.log"; exit 1; }
      say "SPiKE 서버와 사이트 넷 꺼짐"
      proc_alive explain && stop_site explain
      rm -f "$BROKEN"
    else
      for s in "${sites[@]}"; do stop_site "$s"; done
      [[ " $* " == *" spike "* ]] && spike_down
    fi ;;
  status) status ;;
  check)  check ;;
  build)
    choose "$@" || exit 2
    [ $# -eq 0 ] && sites=(spike "${SITES[@]}")
    [[ " $* " == *" spike "* ]] && sites=(spike "${sites[@]}")
    rc=0; for s in "${sites[@]}"; do build_site "$s" || rc=1; done; exit $rc ;;
  logs)   logs "${1:-}" ;;
  break)  break_case "${1:-}" "${2:-}" ;;
  fix)    fix_case ;;
  probe)  choose "$@" || exit 2; probe "${sites[@]}" ;;
  drill)  choose "$@" || exit 2; drill "${sites[@]}" ;;
  *) sed -n '2,25p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
