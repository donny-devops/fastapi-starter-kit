# syntax=docker/dockerfile:1

# ---- Build stage: resolve production dependencies into a virtualenv ----
FROM python:3.12-slim-bookworm AS builder

ENV PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1

WORKDIR /build
COPY requirements.txt .
# Strip dev/test packages before pip sees them
RUN python -m venv /opt/venv \
    && sed '/^\s*#/d; /^\s*$/d; /pytest/d; /ruff/d' requirements.txt > requirements.prod.txt \
    && /opt/venv/bin/pip install -r requirements.prod.txt

# ---- Runtime stage: no build tooling, non-root user ----
FROM python:3.12-slim-bookworm AS runtime

ENV PATH="/opt/venv/bin:$PATH" \
    PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    SQLITE_PATH=/app/data/app.db

RUN groupadd --system --gid 10001 appuser \
    && useradd --system --uid 10001 --gid appuser --no-create-home appuser

WORKDIR /app
COPY --from=builder /opt/venv /opt/venv
COPY --chown=appuser:appuser . .
# /app/data holds the SQLite file (mounted as a volume in Compose). /app itself
# must be writable too: models.py defaults DATABASE_URL to sqlite:///./app.db.
RUN mkdir -p /app/data && chown appuser:appuser /app /app/data

USER appuser

EXPOSE 8000

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
    CMD ["python", "-c", "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/health', timeout=4)"]

CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8000"]
