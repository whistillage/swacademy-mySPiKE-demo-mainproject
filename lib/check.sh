# shellcheck shell=bash
# shellcheck disable=SC2319  # 바로 앞 검사의 결과를 mark 가 곧바로 받는다
# demo.sh 가 불러 쓰는 파일: 시연 전 점검

# ---------- 시연 전 점검 (값은 보이지 않는다) ----------
ok=0; bad=0; warn=0
mark() { if [ "$1" = 0 ]; then say "  ✓ $2"; ok=$((ok + 1)); else say "  ✗ $2${3:+ → $3}"; bad=$((bad + 1)); fi; }
# 간편 로그인·결제 (선택): 없거나 어긋나면 그 기능만 꺼진다. 값은 읽어 맞는지만 보고, 보이지 않는다
login_checks() {
  python3 - "$INTERIOR_DIR/.env" "$INTERIOR_WEB_DIR/.env.local" "$WINE_DIR/.streamlit/secrets.toml" \
      "$INTERIOR_WEB_PORT" "$WINE_WEB_PORT" <<'PY'
import re, sys, tomllib
api_env, web_env, wine_secrets, interior_port, wine_port = sys.argv[1:]
def env(path):
    d = {}
    try:
        for line in open(path, encoding="utf-8"):
            m = re.match(r"\s*(?:export\s+)?([A-Za-z_]+)\s*=\s*(.*)", line)
            if m:
                d[m.group(1)] = m.group(2).split(" #")[0].strip().strip("\"'")
    except OSError:
        pass
    return d
api, web = env(api_env), env(web_env)
try:
    auth = tomllib.load(open(wine_secrets, "rb")).get("auth", {})
except (OSError, tomllib.TOMLDecodeError):
    auth = {}
def line(ok, label, hint):
    print(("OK|" if ok else "WARN|") + label + ("" if ok else "|" + hint))
# wine 구글 로그인 (st.login): 클라이언트 ID·시크릿, 돌아올 주소의 포트
line(auth.get("client_id") and auth.get("client_secret"), "wine 구글 로그인 키 (secrets.toml [auth])",
     "구글 클라우드 콘솔의 웹 클라이언트 ID·보안 비밀 (README '콘솔 등록')")
want = f"http://localhost:{wine_port}/oauth2callback"
line(auth.get("redirect_uri") == want, f"wine 구글 redirect_uri = {want}", "secrets.toml 의 redirect_uri 를 고치고, 콘솔의 리디렉션 URI 에도")
# interior 구글 로그인 (버튼): 웹(빌드에 들어감)과 서버가 같은 클라이언트 ID
gid = web.get("NEXT_PUBLIC_GOOGLE_CLIENT_ID", "")
line(bool(gid), "interior 구글 클라이언트 ID (interior-web/.env.local)", "NEXT_PUBLIC_GOOGLE_CLIENT_ID (바꾼 뒤 ./demo.sh build interior)")
line(bool(gid) and gid in [x.strip() for x in api.get("INTERIOR_GOOGLE_CLIENT_IDS", "").split(",")],
     "interior 구글: 서버(INTERIOR_GOOGLE_CLIENT_IDS)에 웹과 같은 ID", "interior-api/.env 의 INTERIOR_GOOGLE_CLIENT_IDS 에 같은 값")
# interior 카카오 로그인: 서버가 REST API 키로 로그인 주소를 만들고 코드를 토큰으로 바꾼다
line(api.get("INTERIOR_KAKAO_APP_ID") and api.get("INTERIOR_KAKAO_REST_API_KEY"), "interior 카카오 앱 ID·REST API 키",
     "카카오 developers 의 앱 (README '콘솔 등록')")
want = f"http://localhost:{interior_port}/auth/kakao/callback"
line(want in [x.strip() for x in api.get("INTERIOR_KAKAO_WEB_REDIRECT_URIS", "").split(",")],
     f"interior 카카오 돌아올 주소에 {want}", "INTERIOR_KAKAO_WEB_REDIRECT_URIS 에 더하고, 콘솔의 리다이렉트 URI 에도")
line(bool(api.get("INTERIOR_KAKAO_CLIENT_SECRET")), "interior 카카오 클라이언트 시크릿",
     "콘솔에서 시크릿을 켰다면 꼭 필요 (값이 다르면 KOE010)")
# interior 결제 (토스 테스트 키)
line(api.get("TOSS_SECRET_KEY") and web.get("NEXT_PUBLIC_TOSS_CLIENT_KEY"), "interior 결제 (토스 테스트 키 둘)",
     "interior-api/.env TOSS_SECRET_KEY, interior-web/.env.local NEXT_PUBLIC_TOSS_CLIENT_KEY")
PY
}
env_fresh() {  # .env 가 지금 키 파일들로 만든 것과 같은지 (값은 보이지 않는다)
  [ -f "$HERE/.env" ] && cmp -s <("$HERE/tools/make_env.sh" --stdout 2>/dev/null) "$HERE/.env"
}
has_var() { grep -Eq "^[[:space:]]*(export[[:space:]]+)?$2[[:space:]]*=[[:space:]]*[\"']?[^\"'[:space:]]" "$1" 2>/dev/null; }
check() {
  say "키·설정 파일"
  local s k
  command -v python3 > /dev/null; mark $? "python3 (키 파일을 읽는 데 쓴다)" "python3 를 설치"
  [ -d "$SPIKE_DATA_DIR" ]; mark $? "SPiKE 학습 묶음 폴더 ($SPIKE_DATA_DIR)" "데이터 zip 을 풀거나 demo.conf 의 SPIKE_DATA_DIR"
  [ -d "$COMICS_DIR/data" ]; mark $? "comics 데이터 (comics-web/data)" "데이터 zip 을 풀기"
  for s in "${SITES[@]}"; do
    k=$(site_key "$s"); [ -n "$k" ]; mark $? "SPiKE 키: $s" "mySPiKE-serving 에서 python tools/make_key.py"
  done
  k=$(site_key demo); [ -n "$k" ]; mark $? "SPiKE 키: demo (숫자 상세 화면)" \
      "mySPiKE-serving 에서 python tools/make_key.py demo comics interior_dining interior_room supplement wine"
  "$HERE/tools/sync_clients.sh" --check > /dev/null 2>&1; mark $? "SPiKE 클라이언트: 사이트 네 곳의 spike_client.py 가 원본과 같음" \
      "tools/sync_clients.sh 로 다시 복사"
  has_var "$ANTHROPIC_ENV" ANTHROPIC_API_KEY; mark $? "Claude 키 (에이전트·comics·wine·supplement)" "$ANTHROPIC_ENV 에 export ANTHROPIC_API_KEY=…"
  has_var "$ANTHROPIC_ENV" ANTHROPIC_WORKSPACE_ID; mark $? "Claude 작업 공간 ID" "$ANTHROPIC_ENV 에 export ANTHROPIC_WORKSPACE_ID=…"
  env_fresh; mark $? ".env (compose 가 읽는 키): 키 파일들과 같음" "tools/make_env.sh"
  for k in POSTGRES_PASSWORD ANTHROPIC_API_KEY INTERIOR_INTERNAL_TOKEN; do
    has_var "$INTERIOR_DIR/.env" "$k"; mark $? "interior-api/.env: $k" "팀 공유 시트(interior-env-keys)"
  done
  [ -f "$INTERIOR_WEB_DIR/.env.local" ]; mark $? "interior-web/.env.local (구글 로그인 등, 이미지 만들 때 들어감)" ".env.example 을 복사"
  [ -f "$WINE_DIR/.streamlit/secrets.toml" ]; mark $? "wine .streamlit/secrets.toml (구글 로그인)" "secrets.toml.example 을 복사"
  [ -d "$INTERIOR_DATA_DIR/out/backend" ]; mark $? "interior-data/out (상품·리뷰어 데이터)" "interior-api README '팀원 셋업'"
  say "간편 로그인·결제 (선택: 없으면 그 기능만 꺼진다)"
  local kind label hint
  while IFS='|' read -r kind label hint; do
    if [ "$kind" = OK ]; then say "  ✓ $label"; ok=$((ok + 1)); else say "  △ $label → $hint"; warn=$((warn + 1)); fi
  done < <(login_checks)
  say "docker"
  docker info > /dev/null 2>&1; mark $? "docker 엔진" "sudo service docker start"
  dc config -q > /dev/null 2>&1; mark $? "compose.yaml (폴더·설정)" "docker compose config 로 틀린 곳 보기"
  for k in myspike/serving myspike/comics interior-api-api interior-api-worker interior-api-web oni-api oni-web seollem-app; do
    if docker image inspect "$k" > /dev/null 2>&1; then say "  ✓ 이미지 $k"; ok=$((ok + 1))
    else say "  △ 이미지 $k 없음 → ./demo.sh up 이 처음에 만든다 (몇 분)"; warn=$((warn + 1)); fi
  done
  say "포트 (꺼져 있을 때 비어 있어야 한다)"
  local p
  for p in "$MCP_PORT" "$A2A_PORT" "$INTERIOR_WEB_PORT" "$INTERIOR_API_PORT" "$INTERIOR_DB_PORT" "$INTERIOR_REDIS_PORT" \
           "$SUPPLEMENT_WEB_PORT" "$SUPPLEMENT_API_PORT" "$WINE_WEB_PORT" "$WINE_DB_PORT" "$COMICS_WEB_PORT" "$EXPLAIN_PORT"; do
    if port_open "$p"; then say "  · $p 사용 중 (시연이 켜져 있으면 정상)"; else say "  · $p 비어 있음"; fi
  done
  say ""
  say "점검: 통과 $ok, 문제 $bad, 주의 $warn (문제 = 시연이 안 됨, 주의 = 그 기능만 꺼짐)"
  [ "$bad" = 0 ]
}

