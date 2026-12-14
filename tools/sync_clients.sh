#!/usr/bin/env bash
# SPiKE 클라이언트(spike_client.py)를 원본(mySPiKE-serving/clients/)에서 파이썬 사이트 네 곳으로 그대로 복사한다.
# 사이트의 복사본은 고치지 않는다: 고칠 일이 있으면 원본을 고치고 (테스트: mySPiKE-serving/tests/test_spike_client.py)
# 이것으로 다시 복사한다.
#
#   tools/sync_clients.sh           복사 (다른 것만 덮어쓰고 무엇을 바꿨는지 알려 준다)
#   tools/sync_clients.sh --check   복사하지 않고 같은지만 본다 (다르면 종료 코드 1). ./demo.sh check 가 쓴다
#
# 폴더는 demo.conf (DEMO_CONF 로 다른 설정 파일).
set -u
HERE=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=../demo.conf
. "${DEMO_CONF:-$HERE/demo.conf}"

SRC="$SERVING_DIR/clients/spike_client.py"
TARGETS=("$COMICS_DIR/spike_client.py"
         "$WINE_DIR/lingering/spike_client.py"
         "$SUPPLEMENT_DIR/api/app/spike_client.py"
         "$HERE/explain_view/spike_client.py")
[ -f "$SRC" ] || { echo "원본이 없어요: $SRC"; exit 2; }

rc=0
for t in "${TARGETS[@]}"; do
  if cmp -s "$SRC" "$t"; then
    echo "  같음  $t"
  elif [ "${1:-}" = --check ]; then
    echo "  다름  $t"
    rc=1
  else
    cp "$SRC" "$t" && echo "  복사  $t"
  fi
done
exit $rc
