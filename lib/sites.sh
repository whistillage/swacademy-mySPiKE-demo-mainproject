# shellcheck shell=bash
# demo.sh 가 불러 쓰는 파일: 사이트 켜기·기다리기·끄기·이미지 만들기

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

