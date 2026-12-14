# shellcheck shell=bash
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
recreate_site() {  # 사이트 [덧씌우기 파일]: 그 사이트의 앱 서비스만 지금 환경 변수(와 덧씌우기)로 다시 만들고 기다린다
  local s=$1 files=(-f compose.yaml)
  [ -n "${2:-}" ] && files+=(-f "$2")
  dc "${files[@]}" up -d --no-deps --force-recreate "$(app_service "$s")" > "$LOG_DIR/$s.compose.log" 2>&1 \
    || { warn "$s: 다시 켜지 못했어요: $LOG_DIR/$s.compose.log"; return 1; }
  wait_site "$s" > /dev/null
}
wrong_key_override() {  # 사이트 → $LOG_DIR/wrong-key.yml: 그 사이트에만 틀린 SPiKE 키를 주는 덧씌우기
  printf 'services:\n  %s:\n    environment:\n      SPIKE_KEY: spk_%s_wrong0000000000000000000000\n' \
      "$(app_service "$1")" "$1" > "$LOG_DIR/wrong-key.yml"
}
recreate_agent() {  # A2A 에이전트를 지금 환경 변수로 다시 만들고 기다린다
  dc up -d --no-deps --force-recreate spike-a2a > "$LOG_DIR/spike.compose.log" 2>&1 \
    || { warn "A2A 에이전트를 다시 켜지 못했어요: $LOG_DIR/spike.compose.log"; return 1; }
  wait_http "http://127.0.0.1:$A2A_PORT/.well-known/agent-card.json" 60 || { warn "A2A 에이전트가 켜지지 않았어요"; return 1; }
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
    mcp)          dc stop spike-mcp > /dev/null 2>&1 ;;
    agent)        dc stop spike-a2a > /dev/null 2>&1 ;;
    # 에이전트만 Claude 키 없이 (켜지지만 추천하지 못한다고 답한다)
    agent-claude) ( export ANTHROPIC_API_KEY="" ANTHROPIC_WORKSPACE_ID=""; recreate_agent ) || return 1 ;;
    # 그 사이트의 SPiKE 키만 틀린 값으로 (keys/ 보다 덧씌우기의 environment 가 먼저다)
    key)          wrong_key_override "$s" && recreate_site "$s" "$LOG_DIR/wrong-key.yml" || return 1 ;;
    # 그 사이트의 Claude 키를 비우는 덧씌우기 (overrides/)
    site-claude)  recreate_site "$s" "overrides/$s-no-claude.yml" || return 1 ;;
  esac
  say "장애: $(case_name "$c")${s:+ ($s)}. 되돌리기: ./demo.sh fix"
}
fix_case() {
  local c s
  read -r c s < <(broken_now) || { say "장애 연습 중이 아니에요"; return 0; }
  case $c in
    mcp|agent)       spike_up > /dev/null || return 1 ;;
    agent-claude)    recreate_agent || return 1 ;;
    key|site-claude) recreate_site "$s" || return 1 ;;
  esac
  rm -f "$BROKEN"
  say "되돌림: $(case_name "$c")${s:+ ($s)}"
}
