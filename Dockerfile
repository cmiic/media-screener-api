# uv comes in as a stage because Dependabot only updates FROM lines, not
# COPY --from=<image>.
FROM ghcr.io/astral-sh/uv:0.13.15@sha256:9e1afff0fa28872489c48436636abdb8b81f1a7cb4ad2052e73cb28b834f0027 AS uv

FROM python:3.14.10-slim-trixie@sha256:f57c4c23b985d95deea5bc5249e2f9c8a512b4cc9d5d3fd31900cbd2f5f0a604

ARG SOURCE_REVISION=""

LABEL org.opencontainers.image.source="https://github.com/cmiic/media-screener-api" \
    org.opencontainers.image.licenses="AGPL-3.0-or-later" \
    org.opencontainers.image.revision="$SOURCE_REVISION"

WORKDIR /app

COPY --from=uv /uv /uvx /bin/
ENV PATH="/app/.venv/bin:$PATH" \
    MODEL_PATH="/models/640m.onnx" \
    SOURCE_REVISION="$SOURCE_REVISION" \
    UV_COMPILE_BYTECODE=1 \
    UV_LINK_MODE=copy

# Install dependencies for opencv and curl
RUN apt-get update && apt-get install -y --no-install-recommends \
    curl \
    libgl1 \
    libglib2.0-0 \
    && rm -rf /var/lib/apt/lists/*

# Create non-root user
RUN groupadd -r screener && useradd -r -g screener screener

COPY pyproject.toml uv.lock ./
RUN uv sync --locked --no-build --no-dev \
    && find /app/.venv -type f -name '*.onnx' -delete \
    && rm -rf /root/.cache/uv

COPY LICENSES /app/LICENSES
COPY scripts/collect_python_licenses.py /app/scripts/collect_python_licenses.py
RUN /app/.venv/bin/python /app/scripts/collect_python_licenses.py

COPY app.py .
COPY LICENSE /app/LICENSE
COPY model.env /app/model.env
COPY --chmod=755 scripts/container-entrypoint.sh /app/scripts/container-entrypoint.sh

# Set by the release workflow from the git tag (without its leading "v"); local
# and CI builds keep "dev". Declared after the dependency and license layers so
# a new version does not invalidate their cache.
ARG APP_VERSION=dev
ENV APP_VERSION=${APP_VERSION}
LABEL org.opencontainers.image.version="${APP_VERSION}"

# Run as non-root user. Everything under /app stays root-owned and read-only to
# it; the service writes nothing outside /tmp, and the mounted model only has to
# be world-readable, as provision-model.sh leaves it (0644).
USER screener

EXPOSE 8080

HEALTHCHECK --interval=5s --timeout=3s --start-period=10s --retries=12 \
    CMD curl -fsS http://localhost:8080/health || exit 1

ENTRYPOINT ["/app/scripts/container-entrypoint.sh"]
CMD ["uvicorn", "app:app", "--host", "0.0.0.0", "--port", "8080"]
