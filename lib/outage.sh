# shellcheck shell=bash
# shellcheck disable=SC2034  # WRONG_KEY_SITE·NO_CLAUDE_SITE 는 spike.sh 가 읽는다
# demo.sh 가 불러 쓰는 파일: 장애 연습: 한 번에 하나만 깨고 되돌린다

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

