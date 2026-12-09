FROM python:3.13-slim-bookworm

ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
WORKDIR /app

COPY requirements.txt ./
RUN python -m pip install --no-cache-dir --require-hashes --only-binary=:all: -r requirements.txt

COPY server/pandora_sign_in.py ./server/
COPY helpers/native_pandora.py helpers/native_pandora_pulse.py helpers/native_pandora_session.py ./helpers/

USER 65532:65532
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=4s --start-period=10s \
  CMD ["python", "-c", "from urllib.request import urlopen; urlopen('http://127.0.0.1:8080/healthz', timeout=3).close()"]

CMD ["waitress-serve", "--listen=0.0.0.0:8080", "--threads=4", "--connection-limit=32", \
     "--cleanup-interval=5", "--channel-timeout=15", "--max-request-header-size=16384", \
     "--max-request-body-size=17408", "--no-expose-tracebacks", "--call", \
     "server.pandora_sign_in:configured_application"]
