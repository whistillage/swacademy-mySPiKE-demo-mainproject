# shellcheck shell=bash
# demo.sh 가 불러 쓰는 파일: SPiKE 서버 켜기·끄기, 장애 연습 스위치, 키를 사이트에 넘기기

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

