# mySPiKE 시연 묶음

SPiKE 추천 서버 둘과 사이트 넷, 추천 이유 숫자 상세 화면을 docker 로 한 번에 켜고 끈다. 모두 이 컴퓨터 안에서만 돈다.
이 저장소의 [compose.yaml](compose.yaml) 하나가 전부를 켠다 (`docker compose up -d`). [demo.sh](demo.sh) 는 그 위에
기다리기, 상태 표, 시연 전 점검, 장애 연습을 더한다.

> 새 컴퓨터에서 처음 켜는 순서는 아래 [새 컴퓨터에서](#새-컴퓨터에서-처음-한-번): 저장소와 데이터 zip 을 받고, Claude 키
> 한 줄을 넣고, `docker compose up -d`.

```
사이트 (docker)                               SPiKE (mySPiKE-serving, docker)
  interior · supplement · wine · comics  ──▶  spike-mcp 9301   페이지 추천 (recommend, score_items …)
     └ 사이트의 챗봇(사이트의 Claude) ───────▶  spike-a2a 9302 → (에이전트의 Claude) → spike-mcp
```

| 이름 | 주소 | 저장소 (`~/Github_Projects/`) | compose 서비스 |
|---|---|---|---|
| SPiKE MCP 서버 | http://localhost:9301/mcp | `mySPiKE-serving` (+ 학습 묶음 `mySPiKE/data`) | `spike-mcp` |
| SPiKE A2A 에이전트 | http://localhost:9302/ | `mySPiKE-serving` | `spike-a2a` |
| interior (룸메이트) | http://localhost:8101 (API 8102, DB 8103, Redis 8104) | `interior/interior-api` (+ `interior-web`, `interior-data`) | `interior-*` 다섯 |
| supplement (oni) | http://localhost:8201 (API 8202) | `supplement-web` | `supplement-api`, `supplement-web` |
| wine (설렘과 기다림) | http://localhost:8301 (DB 8302) | `wine-web/lingering` | `wine-db`, `wine-app` |
| comics (코믹픽) | http://localhost:8401 | `comics-web` (+ 데이터 `comics-web/data`) | `comics` |
| 추천 이유 숫자 상세 화면 | http://localhost:8501 | 이 저장소 `explain_view/` | `explain` |

- 저장소들은 이 저장소 옆에 나란히 둔다. compose 는 그 자리를 기본값으로 쓰고, demo.sh 는 [demo.conf](demo.conf) 의 폴더를 넘긴다.
- 사이트의 서비스는 각 사이트 저장소의 compose 파일과 같은 설정이다. 이름만 앞에 사이트 이름을 붙였다 (interior 와
  supplement 가 둘 다 `api`, `web` 이라). 사이트마다 따로 둔 네트워크 안에서는 원래 이름(`api`, `db` …)으로 부른다.
- 사이트는 SPiKE 를 서비스 이름(`spike-mcp`, `spike-a2a`)으로 부른다. DB·redis 와 SPiKE 포트는 이 컴퓨터에서만 열린다.

## 시연 날

```bash
cd ~/Github_Projects/mySPiKE-demo
./demo.sh check      # 키·설정 파일, docker, 이미지, 포트 (아래 '키 점검표'). 문제 0 이면 된다
./demo.sh up         # 전부 켜기 (1분쯤, 이미지가 없으면 처음에 몇 분. 일부만: ./demo.sh up wine comics)
./demo.sh status     # 무엇이 켜져 있는지, 주소, 각 저장소의 커밋
./demo.sh probe      # (선택) 사이트마다 페이지 추천 하나 + 챗봇 한 마디로 SPiKE 까지 닿는지 (Claude 를 부른다)
./demo.sh down       # 끝나면 전부 끄기
```

demo.sh 없이 `docker compose up -d` / `docker compose down` 만으로도 같다 (키는 `.env`, 아래 '처음 한 번 준비').

`demo.sh` 는 명령을 고르는 부분만 있고, 실제 일은 `lib/` 의 파일이 한다 (common 작은 도구,
spike docker compose·SPiKE 서버, sites 사이트 켜기·끄기, status 상태·로그, check 시연 전 점검, outage 장애 연습,
probe 점검·drill).

브라우저에서 들어갈 계정 (비밀번호는 README 에 적지 않는다. 적힌 파일만):

| 사이트 | 학습 데이터 속 사람으로 보기 | 비밀번호가 있는 곳 |
|---|---|---|
| interior | 이메일 로그인: 시연 회원 20명 (리뷰어가 연결됨) | `interior/interior-data/out/backend/demo_accounts.csv` |
| supplement | 로그인 화면의 '데이터셋(아마존) 사용자로 로그인'에서 고르기 (amazon1~3) | `supplement-web/api/data/amazon/demo_users.json` |
| wine | 아이디 = 데이터셋 사용자 ID (예: USR_1000004) | `wine-web/lingering/docker-compose.yml` 머리말 (공용 시연 비밀번호) |
| comics | 로그인 → '데이터 속 실제 독자로 체험' | 없음 |

## 추천 이유 숫자 상세 화면 (http://localhost:8501)

사이트 챗봇의 추천 카드에는 "왜 이 상품인지" 한두 문장이 붙는다. 이 화면은 그 이유가 지어낸 말이 아니라 모델이 계산한
점수를 나눈 몫에서 나왔다는 것을 숫자로 보여 준다. SPiKE 의 추천 점수는 손님 벡터와 상품 벡터의 내적이고, 이 점수는
"손님 자신", "손님이 좋아한 상품의 기록", "그 상품들의 속성" 같은 부분의 합으로 정확히 나뉜다 (몫을 모두 더하면 점수와 같다).
카드의 이유는 그중 큰 몫을 말로 옮긴 것이다.

**켜기**: 다른 서비스와 함께 켜진다 (`docker compose up -d` 또는 `./demo.sh up`). 이것만 켜려면
`docker compose up -d explain` (또는 `./demo.sh up explain`). SPiKE MCP 서버가 먼저 켜져야 하고 (compose 가 기다린다),
Claude 키는 쓰지 않는다. 끄기: `docker compose stop explain`.

**쓰는 법**

1. http://localhost:8501 을 연다.
2. 왼쪽 '손님'에서 고른다.
   - 도메인: `comics`, `interior_dining`, `interior_room`, `supplement`, `wine`
   - 기준: 학습된 손님 (사용자 ID) / 상품 목록 (새 손님: 상품 ID 를 쉼표로) / 보고 있는 상품 (상품 ID 하나)
   - 값: 도메인과 기준마다 예시 값이 미리 들어 있다 (사이트 챗봇 시험에서 쓴 손님·상품). 그대로 두어도 된다.
   - 상품 수: 1 ~ 20 (기본 6)
3. '추천과 이유 보기'를 누른다. 위에 추천 목록의 요약이 나온다.
4. '자세히 볼 상품'에서 상품을 고른다 (순위 · 이름 · 카드 이유의 종류).

**상품 하나를 고르면 보이는 것**

| 칸 | 내용 |
|---|---|
| ① 카드의 추천 이유는 어디서 왔나 | 카드 문장을 조각으로 나눠 출처를 색으로 보인다. 회색 = 운영 규칙 (후처리 명세의 규칙이 이 상품을 올린 사실, 모델 밖), 파랑 = 모델 근거 (점수의 몫), 초록 = 상품 설명 구절 (근거를 사람의 말로 풀어 줌. 점수의 몫이 아님) |
| ② 추천 점수는 이렇게 계산됐어요 | 추천 점수와 그 부분: 손님 고유, 좋아한 상품의 기록 (그중 상품 설명 글의 몫), 좋아한 상품의 속성 (그중 속성 설명 글의 몫), 2단계 (속성에 이어진 다른 상품·속성). 합은 100% 이고 음수도 있다. ★ = 가장 큰 부분 |
| ③ 어떤 근거가 가장 컸나 | 왼쪽: 좋아한 상품마다의 몫 (점선 = 상품 하나만으로 이유를 쓰는 기준 10%). 오른쪽: 좋아한 상품과 함께 가진 속성마다의 몫 (점선 = 같은 속성으로 쓰는 기준 5%). 파랑 = 카드에 쓴 근거, 회색 = 쓰지 않은 후보 |
| ④ 카드 이유는 이 순서로 골랐어요 | 같은 속성 (몫 5% 이상) → 가까운 상품 하나 (10% 이상) → 가까운 상품 둘 (합 15% 이상) → 요청 맥락만. 처음으로 기준을 넘은 것을 카드에 쓴다. 이번 상품의 값과 ✓ / ✗ 가 나온다 |
| 펼치기: 몫 자세히 | 여섯 몫의 막대와 표: 손님 고유, 기록 · 상품 고유, 기록 · 상품 글, 속성 · 고유, 속성 · 글, 2단계 |
| 펼치기: 경로 | 좋아한 상품 → 거친 노드 (속성), 관계, 그 경로의 몫 |
| 펼치기: 인용 구절의 원문 | 카드에 인용한 상품 설명 구절의 한국어와 영어 원문, 출처 (상품 정보 / 후기) |

맨 아래 '추천 목록 전체'에는 모든 상품의 순위, 근거 종류, 카드 이유가 있다.

- 주소로 바로 열기: `http://localhost:8501/?domain=comics&basis=user_id&value=<사용자 ID>&item=1` (item = 볼 상품의 순위).
- 동작: SPiKE MCP 서버의 `recommend` 를 `explain: "detail"` 로 부른다 (사이트의 카드는 `explain: "card"`). 키는 모든 도메인을
  부를 수 있는 시연 키 `demo` (`keys/demo.env`, 데이터 zip). 서버 주소는 환경 변수 `SPIKE_MCP_URL` (compose 가 넘긴다).
- MCP 서버에 닿지 않으면 화면에 "MCP 서버에 닿지 않아요"가 나온다: `./demo.sh status` 로 `spike-mcp` 가 켜졌는지, `./demo.sh check`
  로 demo 키가 있는지 본다.
- 테스트 (가짜 SPiKE MCP 서버로, 실제 서버 없이. 화면 전체는 Streamlit `AppTest`. 이 컴퓨터의 파이썬으로):
  `cd explain_view && python3 -m venv .venv && .venv/bin/pip install -r requirements-dev.txt && .venv/bin/python -m pytest`

## 새 컴퓨터에서 (처음 한 번)

필요한 것: docker (Docker Desktop 또는 docker 엔진 + compose), git, 인터넷, Claude API 키 하나 (작업 공간에 묶이지 않은 키면 작업 공간 ID 도).

1. 이 저장소를 받고, 나머지 저장소를 그 옆에 나란히 받는다.
   ```bash
   mkdir -p ~/Github_Projects && cd ~/Github_Projects
   git clone https://github.com/whistillage/swacademy-mySPiKE-demo-mainproject.git mySPiKE-demo
   mySPiKE-demo/tools/clone_all.sh        # mySPiKE, mySPiKE-serving, comics-web, supplement-web, wine-web, interior/…
   ```
2. 데이터 zip 을 받아 같은 폴더(`~/Github_Projects`)에서 푼다. 각 저장소의 제자리에 들어간다: SPiKE 학습 묶음
   (`mySPiKE/data`), SPiKE 키 (`mySPiKE-serving/configs/keys.json`, `mySPiKE-demo/keys/`), comics·interior 데이터.
3. Claude 키를 넣는다.
   ```bash
   cd mySPiKE-demo && cp .env.example .env    # .env 에 ANTHROPIC_API_KEY (키가 작업 공간에 묶이지 않았으면 ANTHROPIC_WORKSPACE_ID 도)
   ```
4. 켠다. 처음에는 이미지를 만들고 (몇 분), supplement 가 리뷰 원본을 받느라 더 걸린다.
   ```bash
   docker compose up -d        # 또는 ./demo.sh up (기다렸다가 주소와 상태 표를 보여 준다)
   ```
5. 브라우저: interior http://localhost:8101, supplement http://localhost:8201, wine http://localhost:8301,
   comics http://localhost:8401. 추천 이유가 점수의 어느 몫에서 왔는지는 숫자 상세 화면 http://localhost:8501
   (쓰는 법은 위 [추천 이유 숫자 상세 화면](#추천-이유-숫자-상세-화면-httplocalhost8501)). 끄기: `docker compose down` (DB 의 데이터는 남는다).

간편 로그인(구글·카카오), interior 결제, wine 와인 소식은 키 파일이 없으면 그 기능만 꺼진다. 시연 계정 로그인은 된다 (위 표).

## 개발한 컴퓨터에서 키가 바뀌었을 때

- SPiKE 키를 새로 만들었으면 (`mySPiKE-serving` 의 `python tools/make_key.py`): `tools/make_env.sh` 로 `keys/` 를 다시 만든다.
  Claude 키 파일(`demo.conf` 의 `ANTHROPIC_ENV`)이 있으면 `.env` 도 그것으로 다시 만든다. 값은 화면에 쓰지 않는다.
- 데이터 zip 다시 만들기: `tools/make_data_zip.sh 출력.zip` (이미 있는 파일에는 쓰지 않는다. Claude 키는 넣지 않는다).
- 사이트 코드나 interior-web 의 `.env.local` 을 바꾼 뒤: `./demo.sh build 사이트` 뒤 `./demo.sh up 사이트`.

## 키 점검표

`./demo.sh check` 가 아래를 본다. 값은 보이지 않고 있는지·맞는지만 본다. ✗ 는 시연이 안 되는 것, △ 는 그 기능만 꺼지는 것.

| 무엇 | 어디 | 누가 쓰나 | 없으면 |
|---|---|---|---|
| Claude 키 | 이 저장소의 `.env` 의 `ANTHROPIC_API_KEY` (+ 작업 공간에 묶이지 않은 키면 `ANTHROPIC_WORKSPACE_ID`) | 에이전트, 사이트 넷의 챗봇, interior 사진 분석 | ✗ 챗봇·에이전트가 추천하지 못한다 |
| SPiKE 키 목록 | `mySPiKE-serving/configs/keys.json` (데이터 zip) | SPiKE 서버 | ✗ 사이트가 SPiKE 없이 뜬다 (대체 목록) |
| 사이트마다 SPiKE 키 | 이 저장소의 `keys/*.env` (데이터 zip, 위와 같은 키. [keys/README.md](keys/README.md)) | 그 사이트 (interior 는 내부 토큰도) | ✗ compose 가 켜지지 않는다 |
| SPiKE 키 `demo` (모든 도메인) | `keys.json` 의 `demo` | 숫자 상세 화면 | ✗ 숫자 상세 화면이 MCP 에 닿지 않는다 |
| 데이터 | `mySPiKE/data`, `comics-web/data`, `interior/interior-data/out/`, `interior/interior-api/data/` (데이터 zip) | SPiKE 서버, comics, interior | ✗ |
| interior 서버 키들 | `interior/interior-api/.env` (팀 공유 시트) | interior 간편 로그인·결제 | △ |
| interior 웹 설정 | `interior/interior-web/.env.local` (빌드할 때 들어감) | interior 구글 로그인 버튼, 개발용 로그인 | △ |
| wine 설정 | `wine-web/lingering/.streamlit/secrets.toml` | wine 구글 로그인 | △ 아이디 로그인만 |
| wine 구글 로그인 | `secrets.toml` 의 `[auth]` (client_id, client_secret, `redirect_uri = http://localhost:8301/oauth2callback`) | wine | △ 아이디 로그인만 |
| interior 구글 로그인 | `.env.local` `NEXT_PUBLIC_GOOGLE_CLIENT_ID` = `interior-api/.env` `INTERIOR_GOOGLE_CLIENT_IDS` (같은 값) | interior | △ |
| interior 카카오 로그인 | `interior-api/.env` `INTERIOR_KAKAO_APP_ID`, `INTERIOR_KAKAO_REST_API_KEY`, `INTERIOR_KAKAO_CLIENT_SECRET`, `INTERIOR_KAKAO_ADMIN_KEY`, `INTERIOR_KAKAO_WEB_REDIRECT_URIS` (`http://localhost:8101/auth/kakao/callback` 포함) | interior | △ |
| interior 결제 (토스 테스트 키) | `interior-api/.env` `TOSS_SECRET_KEY`, `.env.local` `NEXT_PUBLIC_TOSS_CLIENT_KEY` | interior | △ |

키가 화면·로그에 나오지 않게: 키 파일을 만들 때와 켤 때 값을 화면에 쓰지 않고, compose 가 그 키를 쓰는 컨테이너에만
넘긴다. `./demo.sh logs` 는 키 모양 글자를 가린다. 비밀 값은 채팅·문서에 붙여 넣지 않는다. Claude 키는 git 에도 데이터
zip 에도 넣지 않는다. SPiKE 키는 데이터 zip 에만 있다 (각자 자기 컴퓨터에서 켠 SPiKE 서버에만 통한다).

## 콘솔 등록 (간편 로그인)

구글·카카오 콘솔에 이 컴퓨터의 주소를 등록해야 간편 로그인이 된다. 예전 주소(:8501, :3000)는 지우지 않아도 된다.

**구글 클라우드 콘솔** (wine 과 interior 가 같은 웹 클라이언트를 쓴다)

- API 및 서비스 → 사용자 인증 정보 (새 화면: Google 인증 플랫폼 → 클라이언트) → 웹 클라이언트
  - 승인된 리디렉션 URI: `http://localhost:8301/oauth2callback` (wine: 구글 화면으로 갔다가 돌아오는 방식)
  - 승인된 자바스크립트 원본: `http://localhost:8101`, `http://localhost:3000` (interior: 화면 안의 구글 버튼, 3000 은 `npm run dev`)
- 동의 화면이 "테스트" 상태면 로그인할 구글 계정을 테스트 사용자에 넣는다. 로그인 창의 앱 이름은 프로젝트의 동의 화면 이름.
- 저장 뒤 적용까지 몇 분 걸릴 수 있다.

**카카오 developers** (interior. 2025-12-03 에 콘솔이 개편되어 예전 안내의 메뉴 위치가 다르다)

- 앱 → 플랫폼 키 → **REST API 키** 상세: 리다이렉트 URI `http://localhost:8101/auth/kakao/callback`,
  `http://localhost:3000/auth/kakao/callback`. 클라이언트 시크릿을 켰다면 `.env` 에 같은 값 (다르면 KOE010).
- 카카오 로그인: 사용 ON. 동의항목: 닉네임(필수), 프로필 사진(선택). 동의 목적 예: "서비스 내 회원 이름(닉네임)으로 표시하기
  위해 사용합니다", "서비스 내 회원 프로필 사진으로 표시하기 위해 사용합니다".
- "JavaScript SDK 도메인"(예전 '플랫폼 → Web 사이트 도메인')은 필요 없다. interior 는 카카오 JavaScript SDK 를 쓰지 않고,
  서버가 REST API 키로 로그인 주소를 만든다.
- 카카오 앱마다 사용자 번호가 달라서, 다른 앱으로 연결했던 카카오 회원은 새 회원으로 잡힌다.

## 장애 연습

SPiKE 쪽이나 사이트의 Claude 가 꺼졌을 때 사이트가 어떻게 버티는지 미리 본다. 한 번에 하나만.

```bash
./demo.sh break mcp      # mcp | agent | agent-claude | key 사이트 | site-claude 사이트
./demo.sh probe          # 지금 상태 보기
./demo.sh fix            # 되돌리기
./demo.sh drill          # 정상 + 5가지 경우를 차례로 → 결과표 (약 8분, Claude 를 부른다)
```

## 문제가 생기면

| 보이는 것 | 할 일 |
|---|---|
| `포트 … 를 다른 프로그램이 쓰고 있어요` | `./demo.sh status` 로 무엇이 켜져 있는지 보고 `./demo.sh down`. 다른 프로그램이면 그것을 끈다 |
| 코드를 고쳤는데 화면이 그대로 | `./demo.sh build 사이트` 뒤 `./demo.sh up 사이트` |
| `interior api 가 아직이에요` | 처음 켤 때는 카탈로그를 읽느라 3분쯤 걸린다. `./demo.sh up interior` 를 다시 하거나 `./demo.sh logs interior` |
| 사이트에 '대체 목록'·"맞춤 추천을 쓸 수 없어서" | SPiKE 쪽이 꺼졌거나 키가 틀림: `./demo.sh status`, `./demo.sh check`, `./demo.sh logs mcp` |
| 구글 `redirect_uri_mismatch` / `origin_mismatch` | 콘솔에 위 주소를 등록했는지, 몇 분 기다렸는지. 테스트 사용자인지 |
| 카카오 KOE006 | 콘솔의 REST API 키 리다이렉트 URI 가 다르다 |
| 카카오 "로그인 정보를 확인할 수 없습니다" (KOE010) | 클라이언트 시크릿 값이 다르다 (콘솔에서 다시 복사). interior 서버 로그에는 카카오 오류 코드가 남지 않는다 |
| 카카오 KOE101 | REST API 키 값이 다르다 |
| 키를 고쳤는데 그대로 | `.env` 나 `keys/` 를 고친 뒤 `./demo.sh up` (바뀐 컨테이너를 다시 만든다). interior-web `.env.local` 은 `./demo.sh build interior` 뒤 |
| 로그 보기 | `./demo.sh logs mcp` (a2a, comics, interior, supplement, wine, explain). docker 밖의 기록은 `/tmp/mySPiKE-demo` |

## 명령 한눈에

`./demo.sh` (인자 없이) 가 사용법을 보여 준다: `up`, `down`, `status`, `check`, `build`, `logs`, `break`, `fix`, `probe`, `drill`.

**SPiKE 클라이언트 맞추기**: 파이썬 사이트 네 곳(comics, wine, supplement, 숫자 상세 화면)의 `spike_client.py` 는
mySPiKE-serving 의 `clients/spike_client.py` 를 그대로 복사한 것이다. 원본을 고친 뒤 `tools/sync_clients.sh` 로 다시
복사한다 (`--check` 는 같은지만 보고, `./demo.sh check` 도 본다). 사이트의 복사본은 고치지 않는다.
