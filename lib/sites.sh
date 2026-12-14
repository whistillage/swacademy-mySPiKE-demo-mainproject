# shellcheck shell=bash
# demo.sh 가 불러 쓰는 파일: 사이트 켜기·기다리기·끄기·이미지 만들기

# ---------- 사이트: 켜기 (기다리지 않음) ----------
start_site() {  # docker 사이트: compose 가 켠다 (이미지가 없으면 처음에 만든다: 몇 분)
  local s=$1
  need_env || return 1
  # shellcheck disable=SC2046
  dc up -d $(services_of "$s") > "$LOG_DIR/$s.compose.log" 2>&1 \
    || { warn "$s: docker compose up 실패: $LOG_DIR/$s.compose.log"; tail -5 "$LOG_DIR/$s.compose.log" | mask; return 1; }
}
start_explain() {  # 추천 이유 숫자 상세 화면: 이 컴퓨터에서 바로 켠다. venv 가 없으면 먼저 만든다
  local dir="$HERE/explain_view"
  if [ ! -x "$dir/.venv/bin/streamlit" ]; then
    say "  explain: 처음이라 $dir/.venv 를 만들어요 (1분쯤)"
    (cd "$dir" && python3 -m venv .venv && .venv/bin/pip install -q -r requirements.txt) > "$LOG_DIR/explain.setup.log" 2>&1 \
      || { warn "explain: venv 를 만들지 못했어요 ($LOG_DIR/explain.setup.log)"; return 1; }
  fi
  ( SPIKE_KEY=$(site_key demo); export SPIKE_KEY
    export SPIKE_MCP_URL="http://127.0.0.1:$MCP_PORT/mcp"
    start_proc_checked explain "$EXPLAIN_PORT" "$dir" .venv/bin/streamlit run app.py \
        --server.port "$EXPLAIN_PORT" --server.headless true )
}
start_one() { if [ "$1" = explain ]; then start_explain; else start_site "$1"; fi; }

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
  if [ "$1" = explain ]; then proc_stop explain
  else
    # shellcheck disable=SC2046
    dc stop $(services_of "$1") > /dev/null 2>&1
  fi
  say "$1 꺼짐"
}

build_site() {  # 이름 → 그 이미지를 다시 만든다 (spike = SPiKE 서버 이미지)
  if [ "$1" = explain ]; then say "  explain 은 docker 이미지가 없어요 (건너뜀)"; return 0; fi
  say "$1 이미지 만들기 (로그 $LOG_DIR/$1.build.log)"
  # shellcheck disable=SC2046
  dc build $(services_of "$1") > "$LOG_DIR/$1.build.log" 2>&1 && say "  끝" \
    || { warn "실패: $LOG_DIR/$1.build.log"; tail -5 "$LOG_DIR/$1.build.log" | mask; return 1; }
}
