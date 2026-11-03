# The Python image, the uv image and the Python package indexes are build arguments, so that a
# build can read them from a proxy. The defaults are the public sources.
ARG PYTHON_IMAGE=python:3.13.18-alpine3.24
ARG UV_IMAGE=ghcr.io/astral-sh/uv:latest

# uv stage, so that the image reference can be a build argument
FROM ${UV_IMAGE} AS uv

# Build stage
FROM ${PYTHON_IMAGE} AS builder

ARG PIP_INDEX_URL=https://pypi.org/simple
ARG UV_DEFAULT_INDEX=https://pypi.org/simple

ENV UV_COMPILE_BYTECODE=1 \
    UV_LINK_MODE=copy

WORKDIR /build

COPY --from=uv /uv /uvx /bin/
RUN chmod +x /bin/uv /bin/uvx

# Copy project files
COPY pyproject.toml uv.lock README.md src/ ./

RUN uv sync --no-dev --frozen
COPY scripts/verify_trust_store.py /tmp/verify_trust_store.py
RUN uv run --no-sync python /tmp/verify_trust_store.py
RUN mkdir /dist
RUN uv export --frozen --no-editable --format requirements.txt | grep -v -e '^[[:space:]]*\.[[:space:]]*$' > /dist/requirements.txt
RUN uv build --wheel -o /dist


# Runtime stage
FROM ${PYTHON_IMAGE}

ARG PIP_INDEX_URL=https://pypi.org/simple

# Run as the unprivileged nobody user and group (65534), the same IDs the Dremio images use.
# Alpine already ships them, so no adduser is needed.
ARG GROUPID="65534"
ARG USERID="65534"

WORKDIR /app

# Copy wheel from builder
COPY --from=builder /dist/*.whl /dist/requirements.txt /tmp/
COPY scripts/verify_trust_store.py /tmp/verify_trust_store.py

# Install the wheel and dependencies. --only-binary=:all: fails the build
# loudly if a future dependency lacks a musllinux wheel, instead of silently
# compiling from source (and needing a C toolchain we don't install here).
RUN pip install --no-cache-dir --only-binary=:all: -r /tmp/requirements.txt
RUN pip install --no-cache-dir /tmp/dremioai*.whl
RUN python /tmp/verify_trust_store.py && rm /tmp/*.whl /tmp/requirements.txt /tmp/verify_trust_store.py

USER ${USERID}:${GROUPID}

# Console script is now properly installed
CMD ["dremio-mcp-server", "run"]
