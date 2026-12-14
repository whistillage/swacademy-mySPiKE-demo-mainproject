#!/usr/bin/env bash
# shellcheck disable=SC1090  # 설정과 키 파일 경로는 설정에서 온다
# compose 가 읽는 키 파일을 이 컴퓨터의 키 파일들에서 만든다 (개발한 컴퓨터용. 값은 화면에 쓰지 않는다):
#   keys/<사이트>.env   SPIKE_KEY=… (mySPiKE-serving/configs/keys.json). interior 는 INTERIOR_INTERNAL_TOKEN 도
#                       (interior-api/.env 의 값, 없으면 지금 keys/interior.env 의 값, 그것도 없으면 새로 만든다)
#   .env                Claude 키 (demo.conf 의 ANTHROPIC_ENV). 그 파일이 없으면 .env 는 건드리지 않는다
#                       (새 컴퓨터에서는 .env.example 을 복사해 Claude 키를 직접 넣는다)
# 바뀌는 파일은 <이름>.bak 으로 옮기고 새로 쓴다.
#   tools/make_env.sh           만든다
#   tools/make_env.sh --check   keys/ 가 keys.json 과 같은지만 본다 (종료 코드 0 = 같음. demo.sh check 가 쓴다)
set -eu
HERE=$(cd "$(dirname "$0")/.." && pwd)
. "${DEMO_CONF:-$HERE/demo.conf}"
KEYS=$SERVING_DIR/configs/keys.json
[ -f "$KEYS" ] || { echo "키 파일이 없어요: $KEYS (데이터 zip 에 들어 있다)" >&2; exit 2; }

MODE=${1:-write}
CLAUDE=""
if [ -f "$ANTHROPIC_ENV" ]; then CLAUDE=yes; set -a; . "$ANTHROPIC_ENV"; set +a; fi
umask 077
python3 - "$MODE" "$KEYS" "$HERE" "$INTERIOR_DIR/.env" "$CLAUDE" <<'PY'
import json, os, re, secrets, shutil, sys
from pathlib import Path
mode, keys_file, here, interior_env, claude = sys.argv[1:]
here = Path(here)
keys = json.loads(Path(keys_file).read_text(encoding="utf-8"))["keys"]

def env_value(path, name):
    try:
        for line in Path(path).read_text(encoding="utf-8").splitlines():
            m = re.match(rf"\s*(?:export\s+)?{name}\s*=\s*(.*)", line)
            if m:
                return m.group(1).split(" #")[0].strip().strip("\"'")
    except OSError:
        pass
    return ""

files = {}
for site in ("interior", "supplement", "wine", "comics", "demo"):
    lines = [f"# {site} 의 SPiKE 사이트 키 (tools/make_env.sh 가 keys.json 에서 만듦. git 에 올리지 않는다)",
             f"SPIKE_KEY={keys.get(site, {}).get('key', '')}"]
    if site == "interior":
        token = (env_value(interior_env, "INTERIOR_INTERNAL_TOKEN")
                 or env_value(here / "keys" / "interior.env", "INTERIOR_INTERNAL_TOKEN") or secrets.token_hex(24))
        lines.append(f"INTERIOR_INTERNAL_TOKEN={token}")
    files[here / "keys" / f"{site}.env"] = "\n".join(lines) + "\n"

if mode == "--check":
    same = all(p.exists() and p.read_text(encoding="utf-8") == text for p, text in files.items())
    sys.exit(0 if same else 1)

if claude:
    files[here / ".env"] = ("# Claude 키 (tools/make_env.sh 가 만듦. git 에 올리지 않는다)\n"
                            f"ANTHROPIC_API_KEY={os.environ.get('ANTHROPIC_API_KEY', '')}\n"
                            f"ANTHROPIC_WORKSPACE_ID={os.environ.get('ANTHROPIC_WORKSPACE_ID', '')}\n")
(here / "keys").mkdir(exist_ok=True)
changed = []
for p, text in files.items():
    if p.exists() and p.read_text(encoding="utf-8") == text:
        continue
    if p.exists():
        shutil.move(p, p.with_name(p.name + ".bak"))
    p.write_text(text, encoding="utf-8")
    changed.append(str(p.relative_to(here)))
empty = [str(p.relative_to(here)) for p, t in files.items() if re.search(r"^[A-Z_]+=$", t, re.M)]
print("새로 씀: " + (", ".join(changed) or "없음 (모두 그대로)") + (f" / 빈 값이 있는 파일: {', '.join(empty)}" if empty else ""))
if not claude:
    print(".env 는 그대로 (Claude 키 파일이 없음): 없으면 .env.example 을 복사해 Claude 키를 넣는다")
PY
