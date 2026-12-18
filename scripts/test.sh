#!/bin/sh
# Portable Core tests (no macOS APIs) in Docker, without network.
set -eu
cd "$(dirname "$0")/.."
docker run --rm --network none --user "$(id -u):$(id -g)" -e HOME=/tmp -v "$PWD:/src:ro" -w /src swift:6.0 \
  sh -c 'swiftc -swift-version 5 -module-cache-path /tmp/mc Sources/Core/*.swift Tests/main.swift -o /tmp/picobiner-tests && /tmp/picobiner-tests'
