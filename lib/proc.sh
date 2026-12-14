# shellcheck shell=bash
# demo.sh 가 불러 쓰는 파일: 프로세스 (MCP, A2A, comics): 번호 파일로만 끈다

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

