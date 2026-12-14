# shellcheck shell=bash
# shellcheck disable=SC1090  # 키 파일 경로는 설정에서 온다
# demo.sh 가 불러 쓰는 파일: 말하기, 작은 도구 (포트·HTTP 확인, 키 읽기, 가리기)

say()  { printf '%s\n' "$*"; }
warn() { printf '  ! %s\n' "$*"; }

# ---------- 작은 도구 ----------
port_open() { (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null; }
http_code() { curl -s -o /dev/null -m 5 -w '%{http_code}' "$1" 2>/dev/null || true; }
wait_http() {  # 주소 초: 200~399 가 올 때까지 기다린다
  local url=$1 n=$2 i c
  for ((i = 0; i < n; i += 2)); do
    c=$(http_code "$url"); [[ $c =~ ^[23] ]] && return 0
    sleep 2
  done
  return 1
}
load_anthropic() { [ -f "$ANTHROPIC_ENV" ] && { set -a; . "$ANTHROPIC_ENV"; set +a; }; }
site_key() {  # 사이트 이름 → SPiKE 키 (없으면 빈 줄). 출력은 변수로만 받는다
  (cd "$SERVING_DIR" && .venv/bin/python -c '
import sys
from serving.keys import read_keys
k = [s.key for s in read_keys().sites if s.site == sys.argv[1]]
print(k[0] if k else "")' "$1" 2>/dev/null)
}
mask() { sed -E 's/spk_[A-Za-z0-9_-]+/spk_***/g; s/sk-ant-[A-Za-z0-9_-]+/sk-ant-***/g'; }
commit_of() {  # 폴더 → "짧은커밋 [수정 있음] [안 올린 커밋 N]"
  local d=$1 h dirty ahead
  h=$(git -C "$d" log -1 --format=%h 2>/dev/null) || { echo "-"; return; }
  dirty=$(git -C "$d" status --porcelain 2>/dev/null | head -1)
  ahead=$(git -C "$d" rev-list --count '@{u}..HEAD' 2>/dev/null || echo "")
  printf '%s%s%s' "$h" "${dirty:+ [수정 있음]}" "$([ -n "$ahead" ] && [ "$ahead" != 0 ] && echo " [안 올린 커밋 $ahead]")"
}

