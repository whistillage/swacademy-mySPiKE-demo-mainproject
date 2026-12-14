#!/usr/bin/env bash
# 시연에 쓰는 저장소들을 이 저장소(mySPiKE-demo) 옆에 나란히 받는다. 이미 있는 폴더는 건너뛴다.
#   tools/clone_all.sh
# 받은 뒤: 같은 폴더에서 데이터 zip 을 풀고, README '새 컴퓨터에서' 를 따른다.
set -eu
HERE=$(cd "$(dirname "$0")/.." && pwd)
TOP=$(dirname "$HERE")
BASE=https://github.com/whistillage
REPOS="mySPiKE:swacademy-mySPiKE-mainproject
mySPiKE-serving:swacademy-mySPiKE-serving-mainproject
comics-web:swacademy-comics-web-mainproject
supplement-web:swacademy-supplement-web-mainproject
wine-web:swacademy-wine-web-mainproject
interior/interior-api:swacademy-interior-api-mainproject
interior/interior-data:swacademy-interior-data-mainproject
interior/interior-web:swacademy-interior-web-mainproject"

while IFS=: read -r dir repo; do
  if [ -d "$TOP/$dir" ]; then echo "있음: $dir"; continue; fi
  mkdir -p "$(dirname "$TOP/$dir")"
  git clone --quiet "$BASE/$repo.git" "$TOP/$dir" && echo "받음: $dir"
done <<< "$REPOS"
echo "저장소 폴더: $TOP"
