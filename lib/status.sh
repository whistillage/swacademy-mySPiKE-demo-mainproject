# shellcheck shell=bash
# demo.sh 가 불러 쓰는 파일: 상태 표, 로그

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
  mcp=$(port_state "$MCP_PORT")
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

logs() {
  case ${1:-} in
    explain)    tail -n 40 "$LOG_DIR/explain.log" 2>/dev/null | mask || say "로그 없음" ;;
    mcp)        dc logs --tail 40 spike-mcp 2>&1 | mask ;;
    a2a)        dc logs --tail 40 spike-a2a 2>&1 | mask ;;
    comics)     dc logs --tail 40 comics 2>&1 | mask ;;
    interior)   dc logs --tail 40 interior-api interior-worker interior-web 2>&1 | mask ;;
    supplement) dc logs --tail 40 supplement-api supplement-web 2>&1 | mask ;;
    wine)       dc logs --tail 40 wine-app 2>&1 | mask ;;
    *) say "이름: mcp, a2a, comics, interior, supplement, wine, explain"; return 2 ;;
  esac
}

