# The Python image and the Python package indexes are build arguments, so that a build can read
# them from a proxy. The defaults are the public sources.
ARG PYTHON_IMAGE=python:3.13.14-alpine3.24

# Build stage
FROM ${PYTHON_IMAGE} AS builder

ARG PIP_INDEX_URL=https://pypi.org/simple
ARG UV_DEFAULT_INDEX=https://pypi.org/simple

ENV UV_COMPILE_BYTECODE=1 \
    UV_LINK_MODE=copy

WORKDIR /build

# uv comes from the package index instead of a ghcr.io image
RUN pip install --no-cache-dir uv

# Copy project files
COPY pyproject.toml uv.lock README.md src/ ./

RUN uv sync --no-dev --frozen
RUN mkdir /dist
RUN uv export --frozen --no-editable --format requirements.txt | grep -v -e '^[[:space:]]*\.[[:space:]]*$' > /dist/requirements.txt
RUN uv build --wheel -o /dist


# Runtime stage
FROM ${PYTHON_IMAGE}

ARG PIP_INDEX_URL=https://pypi.org/simple

# Create non-root user (Alpine/busybox: adduser, not useradd)
RUN adduser -D -u 1001 appuser

WORKDIR /app

# Copy wheel from builder
COPY --from=builder /dist/*.whl /dist/requirements.txt /tmp/

# Install the wheel and dependencies. --only-binary=:all: fails the build
# loudly if a future dependency lacks a musllinux wheel, instead of silently
# compiling from source (and needing a C toolchain we don't install here).
RUN pip install --no-cache-dir --only-binary=:all: -r /tmp/requirements.txt
RUN pip install --no-cache-dir /tmp/dremioai*.whl
RUN rm /tmp/*.whl /tmp/requirements.txt

USER 1001

# Console script is now properly installed
CMD ["dremio-mcp-server", "run"]
