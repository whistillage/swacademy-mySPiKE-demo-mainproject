# shellcheck shell=bash
# demo.sh 가 불러 쓰는 파일: docker compose (이 저장소의 compose.yaml), 사이트 → 서비스 이름, SPiKE 서버 켜기·끄기

# ---------- docker compose ----------
dc() {  # 이 저장소의 compose.yaml 로 docker compose 를 부른다. 저장소 폴더는 demo.conf 의 값을 넘긴다
  ( cd "$HERE" || exit 2
    export SERVING_DIR SPIKE_DATA_DIR INTERIOR_WEB_DIR INTERIOR_DATA_DIR SUPPLEMENT_DIR WINE_DIR COMICS_DIR
    export INTERIOR_API_DIR=$INTERIOR_DIR INTERIOR_DATA_OUT=$INTERIOR_DATA_DIR/out COMICS_DATA_DIR=$COMICS_DIR/data
    docker compose "$@" )
}
services_of() {  # 이름 → compose 서비스들
  case $1 in
    spike)      echo spike-mcp spike-a2a ;;
    interior)   echo interior-postgres interior-redis interior-api interior-worker interior-web ;;
    supplement) echo supplement-api supplement-web ;;
    wine)       echo wine-db wine-app ;;
    comics)     echo comics ;;
    explain)    echo explain ;;
  esac
}
app_service() {  # 사이트 → SPiKE 키와 Claude 키를 받는 서비스 (장애 연습은 이것만 다시 만든다)
  case $1 in interior) echo interior-api ;; supplement) echo supplement-api ;; wine) echo wine-app ;; comics) echo comics ;; esac
}
need_env() {  # compose 가 읽는 키 파일: keys/ 가 없으면 keys.json 에서 만들고, .env 가 없으면 알린다
  local s
  for s in "${SITES[@]}" demo; do
    [ -f "$HERE/keys/$s.env" ] && continue
    say "  keys/ 가 없어 만들어요 (tools/make_env.sh)"
    "$HERE/tools/make_env.sh" > /dev/null || { warn "keys/ 를 만들지 못했어요: 데이터 zip 을 풀었는지 보세요"; return 1; }
    break
  done
  [ -f "$HERE/.env" ] && return 0
  if [ -f "$ANTHROPIC_ENV" ]; then "$HERE/tools/make_env.sh" > /dev/null && return 0; fi
  warn ".env 가 없어요: cp .env.example .env 하고 Claude 키를 넣으세요"; return 1
}

# ---------- SPiKE 서버 ----------
spike_up() {
  say "SPiKE 서버"
  need_env || return 1
  # shellcheck disable=SC2046  # 서비스 이름은 낱말로 나눈다
  dc up -d $(services_of spike) > "$LOG_DIR/spike.compose.log" 2>&1 \
    || { warn "SPiKE 서버를 켜지 못했어요: $LOG_DIR/spike.compose.log"; tail -5 "$LOG_DIR/spike.compose.log" | mask; return 1; }
  wait_spike
}
wait_spike() {
  local i
  for ((i = 0; i < 120; i++)); do port_open "$MCP_PORT" && break; sleep 1; done
  port_open "$MCP_PORT" || { warn "MCP 가 켜지지 않았어요: ./demo.sh logs mcp"; return 1; }
  wait_http "http://127.0.0.1:$A2A_PORT/.well-known/agent-card.json" 60 \
      || { warn "A2A 에이전트가 켜지지 않았어요: ./demo.sh logs a2a"; return 1; }
  say "  MCP http://localhost:$MCP_PORT/mcp, A2A http://localhost:$A2A_PORT/ 켜짐"
}
# shellcheck disable=SC2046
spike_down() { dc stop $(services_of spike) > /dev/null 2>&1; say "SPiKE 서버 꺼짐"; }
