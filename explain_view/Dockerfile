# 추천 이유 숫자 상세 화면 이미지 (Streamlit). SPiKE MCP 서버를 부른다.
# 주소와 키는 환경 변수로 받는다: SPIKE_MCP_URL, SPIKE_KEY (모든 도메인 키 "demo"). 켜는 법은 이 저장소의 compose.yaml.
FROM python:3.12-slim

ENV PYTHONUNBUFFERED=1 PIP_NO_CACHE_DIR=1
WORKDIR /app

COPY requirements.txt .
RUN pip install -r requirements.txt

COPY . .
RUN useradd --create-home explain
USER explain

EXPOSE 8501
CMD ["streamlit", "run", "app.py", "--server.port", "8501", "--server.address", "0.0.0.0", "--server.headless", "true"]
