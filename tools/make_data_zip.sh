#!/usr/bin/env bash
# shellcheck disable=SC1090  # 설정 파일 경로는 설정에서 온다
# 데이터 zip 을 만든다: 시연에 필요한데 git 에 없는 파일. 저장소들을 둔 폴더(예: ~/Github_Projects)에서 풀면 제자리에 들어간다.
#   tools/make_data_zip.sh 출력.zip     (이미 있는 파일에는 쓰지 않는다)
# 넣는 것:
#   mySPiKE/data/…                     SPiKE 학습 묶음 (serve.json 의 도메인마다 export/, 곁의 explain/·phrases/, 추가 상품)
#   mySPiKE-serving/configs/keys.json  SPiKE 서버가 받는 키 목록
#   mySPiKE-demo/keys/*.env            사이트마다 SPiKE 키 (+ interior 내부 토큰)
#   comics-web/data/                   comics 데이터 (새 아이디 기록 users.json 은 빼고)
#   interior/interior-data/out/        interior 상품·임베딩·리뷰어·시연 계정
#   interior/interior-api/data/        interior DB 덤프 (처음 켤 때 복원)와 올린 사진
# 넣지 않는 것: Claude 키 (.env), 간편 로그인·결제 키, supplement 리뷰 원본 (처음 켤 때 compose 가 받는다)
set -eu
HERE=$(cd "$(dirname "$0")/.." && pwd)
. "${DEMO_CONF:-$HERE/demo.conf}"
OUT=${1:?"출력 zip 경로를 주세요 (예: tools/make_data_zip.sh ~/mySPiKE-data.zip)"}
[ -e "$OUT" ] && { echo "이미 있어요 (덮어쓰지 않음): $OUT" >&2; exit 2; }
"$HERE/tools/make_env.sh" --check || { echo "keys/ 가 keys.json 과 달라요: tools/make_env.sh 를 먼저" >&2; exit 2; }

python3 - "$OUT" "$ROOT" "$SERVING_DIR" "$SPIKE_DATA_DIR" "$HERE" "$COMICS_DIR" "$INTERIOR_DATA_DIR" "$INTERIOR_DIR" <<'PY'
import json, sys, zipfile
from pathlib import Path
out, root, serving, data_root, demo, comics, interior_data, interior_api = map(Path, sys.argv[1:])
root = root.resolve()

conf = json.loads((serving / "configs" / "serve.json").read_text(encoding="utf-8"))
dirs = []
for name, d in conf["domains"].items():
    bundle = (data_root / d["bundle"]).resolve()
    dirs.append(bundle)
    for side in ("explain", "phrases"):          # 추천 이유 자료: 묶음 곁
        if (bundle.parent / side).is_dir():
            dirs.append(bundle.parent / side)
    if d.get("extra_items"):
        dirs.append((data_root / d["extra_items"]).resolve())
dirs += [comics / "data", interior_data / "out", interior_api / "data"]
files = [serving / "configs" / "keys.json"] + sorted((demo / "keys").glob("*.env"))

def rel(p):
    return p.resolve().relative_to(root)      # 저장소들을 둔 폴더 기준 (나란히 두지 않았으면 여기서 멈춘다)

count, size = 0, 0
with zipfile.ZipFile(out, "x", zipfile.ZIP_DEFLATED, compresslevel=6) as z:
    for d in dirs:
        if not d.is_dir():
            sys.exit(f"폴더가 없어요: {d}")
        for p in sorted(d.rglob("*")):
            if p.is_file() and p.name != "users.json" and "__pycache__" not in p.parts:
                z.write(p, rel(p)); count += 1; size += p.stat().st_size
    for p in files:
        z.write(p, rel(p)); count += 1; size += p.stat().st_size
    z.writestr("DATA_README.txt",
               "mySPiKE 시연 데이터. 저장소들을 둔 폴더에서 풀면 제자리에 들어간다 (mySPiKE-demo/README.md '새 컴퓨터에서').\n"
               "keys.json 과 keys/ 는 시연용 SPiKE 사이트 키다. 각자 자기 컴퓨터에서 켠 SPiKE 서버에만 통한다.\n")
print(f"만듦: {out} (파일 {count}개, 원래 크기 {size / 2**20:.0f}MB, zip {out.stat().st_size / 2**20:.0f}MB)")
for d in dirs:
    print("  " + str(rel(d)))
PY
