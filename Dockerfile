# syntax=docker/dockerfile:1@sha256:572cebbc2b15e6f84c077742952674889cb63cd5e9b80abdffcbe587b6f19183
# Images are pinned by digest (tags can be moved); Renovate keeps the digests current.
FROM python:3.15-slim@sha256:08a4c22c92b79ec821a7ad49768480039ee5b7accac3955228e75366e30abc8e AS build
COPY --from=ghcr.io/astral-sh/uv:0.13.5@sha256:32a7bb39b496babbd997b0a39a4d66c126bdaf5661b302bf6f06abda8deca6ff /uv /usr/local/bin/uv
ENV UV_COMPILE_BYTECODE=1 UV_LINK_MODE=copy UV_PYTHON_DOWNLOADS=never
WORKDIR /app
# Dependencies first, so code changes don't invalidate the dependency layer.
RUN --mount=type=cache,target=/root/.cache/uv \
    --mount=type=bind,source=uv.lock,target=uv.lock \
    --mount=type=bind,source=pyproject.toml,target=pyproject.toml \
    uv sync --locked --no-dev --no-install-project
COPY pyproject.toml uv.lock README.md ./
# begin: template-repo-only
COPY LICENSE ./
# end: template-repo-only
COPY src ./src
RUN --mount=type=cache,target=/root/.cache/uv uv sync --locked --no-dev --no-editable

FROM python:3.15-slim@sha256:08a4c22c92b79ec821a7ad49768480039ee5b7accac3955228e75366e30abc8e
# pip isn't needed at runtime, and its bundled libraries are a recurring source of CVEs.
RUN python -m pip uninstall --yes --quiet pip \
    && useradd --system --uid 10001 --no-create-home app
# Owned by root: the app can run its code but not change it.
COPY --from=build /app/.venv /app/.venv
ENV PATH="/app/.venv/bin:$PATH" \
    PYTHONUNBUFFERED=1 \
    STARTER_APP_HOST=0.0.0.0 \
    STARTER_APP_ENVIRONMENT=production
# begin: sqlite-only
# The database file lives on a volume; mount durable storage at /data.
RUN mkdir /data && chown app:app /data
ENV STARTER_APP_DATABASE_URL=sqlite:////data/starter_app.db
VOLUME /data
# end: sqlite-only
USER app
EXPOSE 8000
HEALTHCHECK --interval=30s --timeout=3s --start-period=10s CMD ["python", "-c", "import os, urllib.request; urllib.request.urlopen(f'http://127.0.0.1:{os.environ.get(\"STARTER_APP_PORT\", \"8000\")}/health')"]
# Run migrations as a separate one-off step before rolling out: `app db migrate`.
CMD ["app", "serve"]
