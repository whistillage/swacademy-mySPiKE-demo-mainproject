# keys/

사이트마다 SPiKE 사이트 키를 담는 곳. compose 가 사이트의 컨테이너에 넘긴다. 파일은 git 에 올리지 않는다.

| 파일 | 내용 | 쓰는 곳 |
|---|---|---|
| `interior.env` | `SPIKE_KEY`, `INTERIOR_INTERNAL_TOKEN` (서버와 사진 분석 워커가 같은 값) | interior-api, interior-worker |
| `supplement.env` | `SPIKE_KEY` | supplement-api |
| `wine.env` | `SPIKE_KEY` | wine-app |
| `comics.env` | `SPIKE_KEY` | comics |
| `demo.env` | `SPIKE_KEY` (모든 도메인) | 숫자 상세 화면 (참고용. demo.sh 는 keys.json 에서 읽는다) |

- 새 컴퓨터: 데이터 zip 에 들어 있다 (`mySPiKE-serving/configs/keys.json` 과 같은 키). 따로 만들지 않는다.
- 개발한 컴퓨터: `tools/make_env.sh` 가 `keys.json` 에서 만든다. `./demo.sh check` 가 둘이 같은지 본다.
- SPiKE 키는 각자 자기 컴퓨터에서 켠 SPiKE 서버에만 통한다 (서버 포트는 그 컴퓨터 안에서만 열린다).
