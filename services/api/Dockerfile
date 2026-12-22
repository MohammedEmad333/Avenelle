# Avenelle API image. Builds for the host architecture (arm64 on the Oracle
# server); every dependency ships prebuilt wheels, so no compiler is needed.
FROM python:3.12-slim-bookworm

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1

WORKDIR /app
COPY requirements.txt ./
RUN pip install --only-binary=:all: -r requirements.txt

COPY alembic.ini ./
COPY migrations ./migrations
COPY avenelle ./avenelle

RUN useradd --system --uid 10001 --no-create-home --shell /usr/sbin/nologin avenelle
USER 10001

EXPOSE 8000
HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
    CMD ["python", "-c", "import sys, urllib.request; sys.exit(urllib.request.urlopen('http://127.0.0.1:8000/health/live', timeout=3).status != 200)"]

# Access logs stay off: URLs can carry one-time OAuth codes. Forwarded headers
# are trusted only from FORWARDED_ALLOW_IPS, set by the deployment.
CMD ["uvicorn", "avenelle.main:app", "--host", "0.0.0.0", "--port", "8000", \
     "--no-access-log", "--proxy-headers"]
