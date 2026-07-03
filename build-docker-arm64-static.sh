#!/usr/bin/env bash

set -Eeuo pipefail

OUTDIR=""
KEEP_IMAGE=0
KEEP_CONTAINER=0

usage() {
  cat <<'USAGE'
Usage: build-docker-arm64-static.sh <outdir> [options]

Builds a static version of nnn for arm64 using an ubuntu:noble Docker image on an amd64 host.

Arguments:
  <outdir>              Output directory on the host (required)

Options:
  --keep-image          Do not delete the built Docker image
  --keep-container      Do not delete the stopped Docker container
  -h, --help            Show this help
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --keep-image)
      KEEP_IMAGE=1
      shift
      ;;
    --keep-container)
      KEEP_CONTAINER=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    -*)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
    *)
      if [[ -z "$OUTDIR" ]]; then
        OUTDIR="$1"
        shift
      else
        echo "Unexpected argument: $1" >&2
        usage >&2
        exit 2
      fi
      ;;
  esac
done

if [[ -z "$OUTDIR" ]]; then
  echo "ERROR: <outdir> is required." >&2
  usage >&2
  exit 1
fi

# Ensure OUTDIR is an absolute path (handles Git Bash context correctly)
if [[ "$OUTDIR" != /* && "$OUTDIR" != [a-zA-Z]:* ]]; then
  OUTDIR="$PWD/$OUTDIR"
fi
mkdir -p "$OUTDIR"

# Ensure we operate from the directory where this script is located
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

if [[ ! -f "build-nnn-latest.sh" ]]; then
  echo "ERROR: build-nnn-latest.sh not found in $SCRIPT_DIR" >&2
  exit 1
fi

IMAGE_NAME="nnn-static-builder-arm64"
CONTAINER_NAME="nnn-static-builder-arm64-container-$$"

echo "Building Docker image: $IMAGE_NAME..."

docker build -t "$IMAGE_NAME" -f - . <<'EOF'
FROM ubuntu:noble

ENV DEBIAN_FRONTEND=noninteractive

# Configure apt for arm64 cross-compilation
RUN dpkg --add-architecture arm64 && \
    sed -i 's/^Types: deb/Types: deb\nArchitectures: amd64/' /etc/apt/sources.list.d/ubuntu.sources && \
    cat <<'INNER_EOF' > /etc/apt/sources.list.d/ubuntu-ports.sources
Types: deb
Architectures: arm64
URIs: http://ports.ubuntu.com/ubuntu-ports/
Suites: noble noble-updates noble-backports noble-security
Components: main restricted universe multiverse
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg
INNER_EOF

RUN apt-get update && apt-get install -y \
    build-essential \
    curl \
    tar \
    make \
    file \
    pkg-config \
    gcc-aarch64-linux-gnu \
    libc6-dev-arm64-cross \
    libncurses-dev:arm64 \
    libreadline-dev:arm64 \
    libgpm-dev:arm64 \
    git \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /src
COPY build-nnn-latest.sh /src/
RUN chmod +x /src/build-nnn-latest.sh

# Run the build script and store the output inside /out
CMD ["/src/build-nnn-latest.sh", "--outdir", "/out", "--log-file", "/out/build-nnn.log", "--prefer-static", "--target-arch", "arm64"]
EOF

echo "Running Docker container: $CONTAINER_NAME..."

DOCKER_LOG="$OUTDIR/docker-run.log"

set +e
# Run container and capture its standard output/error to a log file on the host
docker run --name "$CONTAINER_NAME" "$IMAGE_NAME" 2>&1 | tee "$DOCKER_LOG"
RUN_EXIT_CODE=${PIPESTATUS[0]}
set -e

if [[ $RUN_EXIT_CODE -ne 0 ]]; then
  echo "ERROR: Docker run failed with exit code $RUN_EXIT_CODE. See $DOCKER_LOG for details." >&2
else
  echo "Copying files from container to host..."
  # Use docker cp to copy all files in /out/ to OUTDIR
  docker cp "$CONTAINER_NAME:/out/." "$OUTDIR/"
  echo "Files copied successfully to $OUTDIR."
fi

# Cleanup
if [[ $KEEP_CONTAINER -eq 0 ]]; then
  echo "Removing container $CONTAINER_NAME..."
  docker rm "$CONTAINER_NAME" >/dev/null
else
  echo "Keeping container $CONTAINER_NAME."
fi

if [[ $KEEP_IMAGE -eq 0 ]]; then
  echo "Removing image $IMAGE_NAME..."
  docker rmi "$IMAGE_NAME" >/dev/null
else
  echo "Keeping image $IMAGE_NAME."
fi

if [[ $RUN_EXIT_CODE -ne 0 ]]; then
  exit $RUN_EXIT_CODE
fi

echo "Build and copy completed successfully!"
