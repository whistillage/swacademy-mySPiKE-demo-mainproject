# shellcheck shell=bash
# demo.sh 가 불러 쓰는 파일: 점검(probe)과 장애 연습 전체(drill)

# ---------- 점검: 사이트마다 페이지 추천 하나 + 챗봇 한 마디 (Claude 를 부른다) ----------
log_lines() { if [ -f "$1" ]; then wc -l < "$1"; else echo 0; fi; }
spike_calls() {  # 점검 전 MCP·A2A 로그 줄 수 → 그 뒤에 들어온 요청 (HTTP 상태별 횟수, 에이전트의 답 종류)
  local m a st
  m=$(tail -n +$(($1 + 1)) "$LOG_DIR/mcp.log" 2>/dev/null | grep -oE '"POST /mcp HTTP/1.1" [0-9]+' \
      | awk '{print $NF}' | sort | uniq -c | awk '{printf "%s×%s ", $2, $1}')
  a=$(tail -n +$(($2 + 1)) "$LOG_DIR/a2a.log" 2>/dev/null | grep -oE '"POST / HTTP/1.1" [0-9]+' \
      | awk '{print $NF}' | sort | uniq -c | awk '{printf "%s×%s ", $2, $1}')
  st=$(tail -n +$(($2 + 1)) "$LOG_DIR/a2a.log" 2>/dev/null | grep -oE '요청 [^ ]+ 대화 [^ ]+ 작업 [^ :]+: [A-Za-z_]+( [A-Za-z_]+)?' \
      | sed -E 's/.*: //' | sort | uniq -c | awk '{c=$1; $1=""; printf "%s×%s, ", substr($0, 2), c}')
  printf 'MCP %s· A2A %s%s' "${m:-0 }" "${a:-0 }" "${st:+(${st%, })}"
}
probe_one() {  # 사이트 → 화면에 몇 줄, $PROBE_OUT 에 JSON 한 줄 (경우 = $PROBE_CASE)
  local s=$1 m0 a0 json envs err="$LOG_DIR/probe-$1.err"
  if ! [[ $(http_code "$(health_url "$s")") =~ ^[23] ]]; then warn "$s: 꺼져 있어 건너뜀"; return 1; fi
  m0=$(log_lines "$LOG_DIR/mcp.log"); a0=$(log_lines "$LOG_DIR/a2a.log")
  case $s in
    comics)  # 켜진 comics 프로세스와 같은 SPiKE·Claude 환경 변수로 사이트 코드를 부른다 (값은 보이지 않는다)
      mapfile -t envs < <(tr '\0' '\n' < "/proc/$(proc_pid comics)/environ" | grep -E '^(SPIKE_|ANTHROPIC_)')
      json=$(cd "$COMICS_DIR" && env -i HOME="$HOME" PATH="$PATH" LANG=C.UTF-8 "${envs[@]}" \
             .venv/bin/python "$HERE/probe/comics.py" 2> "$err") ;;
    wine)       json=$(cd "$WINE_DIR" && docker compose exec -T app python - < "$HERE/probe/wine.py" 2> "$err") ;;
    supplement) json=$(cd "$SUPPLEMENT_DIR" && docker compose exec -T api python - < "$HERE/probe/supplement.py" 2> "$err") ;;
    interior)   json=$(python3 "$HERE/probe/interior.py" "http://127.0.0.1:$INTERIOR_API_PORT" \
                       "$INTERIOR_DATA_DIR/out/backend" 2> "$err") ;;
  esac
  json=$(printf '%s\n' "$json" | grep '^{' | tail -1)
  [ -n "$json" ] || { warn "$s: 점검 스크립트가 실패했어요 ($err)"; json="{\"site\": \"$s\", \"error\": true}"; }
  python3 - "$json" "$(spike_calls "$m0" "$a0")" "${PROBE_CASE:-none}" "$(case_name "${PROBE_CASE:-none}")" \
      "${PROBE_OUT:-$LOG_DIR/probe.jsonl}" <<'PY'
import json, sys
r, calls, case, case_name, out = json.loads(sys.argv[1]), sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5]
r.update(case=case, case_name=case_name, calls=calls)
with open(out, "a", encoding="utf-8") as f:
    f.write(json.dumps(r, ensure_ascii=False) + "\n")
p, c = r.get("page") or {}, r.get("chat") or {}
print(f"[{r['site']}] 페이지: {'SPiKE' if p.get('spike') else '대체'} ({p.get('note', '점검 실패')})")
if c:
    print(f"    챗봇: {c['by']} · SPiKE 도구: {c['spike_tool']} · 카드 {c['cards']} · {c['s']}초")
    print(f"    답: {' '.join(str(c['reply']).split())[:90]}")
print(f"    SPiKE 쪽 기록: {calls}")
PY
}
probe() {
  local s sites=("$@"); [ $# -eq 0 ] && sites=("${SITES[@]}")
  [ -n "$(broken_now)" ] && say "(장애 연습 중: $(broken_now))"
  for s in "${sites[@]}"; do probe_one "$s"; done
}

# ---------- 장애 연습 전체: 정상 + 5가지 경우, 결과표 ----------
drill_table() {  # jsonl → 마크다운 표
  python3 - "$1" <<'PY'
import json, sys
rows = [json.loads(l) for l in open(sys.argv[1], encoding="utf-8") if l.strip()]
print("| 경우 | 사이트 | 페이지 추천 | 챗봇 | SPiKE 도구 결과 | 카드 | 시간 | SPiKE 쪽 기록 | 챗봇의 답 (앞부분) |")
print("|---|---|---|---|---|---|---|---|---|")
for r in rows:
    p, c = r.get("page") or {}, r.get("chat") or {}
    cell = lambda x: str(x).replace("|", "/").replace("\n", " ")
    print("| " + " | ".join(cell(x) for x in [
        r["case_name"], r["site"], ("SPiKE · " if p.get("spike") else "대체 · ") + p.get("note", "점검 실패"),
        c.get("by", "-"), c.get("spike_tool", "-"), c.get("cards", "-"), f"{c['s']}초" if c else "-", r["calls"],
        " ".join(str(c.get("reply", "")).split())[:70]]) + " |")
PY
}
drill() {
  local s c sites=("$@") out
  [ $# -eq 0 ] && sites=("${SITES[@]}")
  [ -z "$(broken_now)" ] || { warn "장애 연습 중이에요: 먼저 ./demo.sh fix"; return 1; }
  for s in "${sites[@]}"; do
    [[ $(http_code "$(health_url "$s")") =~ ^[23] ]] || { warn "$s 가 꺼져 있어요: 먼저 ./demo.sh up"; return 1; }
  done
  out="$LOG_DIR/drill-$(date +%Y%m%d-%H%M%S)"; export PROBE_OUT="$out.jsonl"; : > "$PROBE_OUT"
  say "== 정상"; PROBE_CASE=none probe "${sites[@]}"
  for c in mcp agent agent-claude; do
    say "== $(case_name "$c")"; break_case "$c" || return 1
    PROBE_CASE=$c probe "${sites[@]}"
    fix_case || return 1
    say "  (사이트가 SPiKE 를 '꺼짐'으로 기억하는 시간 30초를 기다림)"; sleep 35
  done
  for c in key site-claude; do
    for s in "${sites[@]}"; do
      say "== $(case_name "$c"): $s"; break_case "$c" "$s" || return 1
      PROBE_CASE=$c probe_one "$s"
      fix_case || return 1
    done
  done
  drill_table "$PROBE_OUT" > "$out.md"
  say ""; say "결과표: $out.md"
}

