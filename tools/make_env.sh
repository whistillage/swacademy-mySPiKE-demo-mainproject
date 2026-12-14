#!/usr/bin/env bash
# shellcheck disable=SC1090  # 설정과 키 파일 경로는 설정에서 온다
# compose 가 읽는 .env 를 만든다: SPiKE 사이트 키 (mySPiKE-serving/configs/keys.json)와 Claude 키 (demo.conf 의
# ANTHROPIC_ENV). 값은 화면에 쓰지 않는다. 이미 있는 .env 는 .env.bak 으로 옮기고 새로 쓴다.
#   tools/make_env.sh            .env 를 만든다
#   tools/make_env.sh --stdout   만들 내용을 내보내기만 한다 (demo.sh check 가 .env 와 같은지 볼 때)
set -eu
HERE=$(cd "$(dirname "$0")/.." && pwd)
. "${DEMO_CONF:-$HERE/demo.conf}"
KEYS=$SERVING_DIR/configs/keys.json
OUT=$HERE/.env
[ -f "$KEYS" ] || { echo "키 파일이 없어요: $KEYS (mySPiKE-serving 에서 python tools/make_key.py)" >&2; exit 2; }

content() {
  # Claude 키: 파일이 있으면 읽는다 (없으면 빈 값: 챗봇과 에이전트가 Claude 없이 켜진다)
  if [ -f "$ANTHROPIC_ENV" ]; then set -a; . "$ANTHROPIC_ENV"; set +a; fi
  python3 - "$KEYS" <<'PY'
import json, os, sys
keys = json.load(open(sys.argv[1], encoding="utf-8"))["keys"]
print("# tools/make_env.sh 가 만듦. git 에 올리지 않는다")
print(f"ANTHROPIC_API_KEY={os.environ.get('ANTHROPIC_API_KEY', '')}")
print(f"ANTHROPIC_WORKSPACE_ID={os.environ.get('ANTHROPIC_WORKSPACE_ID', '')}")
for site in ("interior", "supplement", "wine", "comics", "demo"):
    print(f"SPIKE_KEY_{site.upper()}={keys.get(site, {}).get('key', '')}")
PY
}

if [ "${1:-}" = --stdout ]; then (content); exit 0; fi
[ -f "$OUT" ] && mv "$OUT" "$OUT.bak"
umask 077
(content) > "$OUT"
echo "만듦: $OUT ($(grep -c '=.' "$OUT") 개 값, 비어 있는 것: $(grep -E '^[A-Z_]+=$' "$OUT" | cut -d= -f1 | tr '\n' ' '))"
