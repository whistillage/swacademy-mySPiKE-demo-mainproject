# mySPiKE 시연 묶음

SPiKE 추천 서버(MCP 9301)와 추천 에이전트(A2A 9302), 사이트 넷(interior, supplement, wine, comics)을
이 컴퓨터(WSL)에서 한 번에 켜고 끈다.

```bash
./demo.sh check          # 시연 전 점검 (키·설정 파일, docker, 이미지, 포트)
./demo.sh up             # 전부 켜기 (일부만: ./demo.sh up wine comics)
./demo.sh status         # 무엇이 켜져 있는지, 주소, 각 저장소 커밋
./demo.sh down           # 전부 끄기 (일부만: ./demo.sh down wine)
```

장애 연습 (한 번에 하나):

```bash
./demo.sh break mcp      # mcp | agent | agent-claude | key 사이트 | site-claude 사이트
./demo.sh probe          # 사이트마다 페이지 추천 하나 + 챗봇 한 마디로 지금 상태 보기 (Claude 를 부름)
./demo.sh fix            # 되돌리기
./demo.sh drill          # 정상 + 5가지 경우를 차례로 → 결과표 (약 8분)
```

결과: [docs/outage-drill.md](docs/outage-drill.md). 폴더와 포트는 [demo.conf](demo.conf). 자세한 사용법은 `./demo.sh` (인자 없이).
