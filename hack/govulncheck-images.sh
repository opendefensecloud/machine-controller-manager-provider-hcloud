#!/usr/bin/env bash
#
# Scans what an image actually ships: pulls each image (linux/amd64), copies its entrypoint
# binary out and runs `govulncheck -mode binary` on it through hack/govulncheck-filter.sh.
# The binaries are not stripped, so govulncheck sees which vulnerable symbols are linked in
# and the Go version they were built with.
#
# Usage: hack/govulncheck-images.sh <image> [<image>...]
#
# Exit status: 0 all clean, 1 at least one image has called vulnerabilities,
#              2 an image could not be scanned (and none was found vulnerable).
# Needs docker and govulncheck on PATH.

set -o errexit
set -o nounset
set -o pipefail

hack_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

vulnerable=0
failed=0
for image in "$@"; do
  echo "::group::$image"
  if ! docker pull -q --platform linux/amd64 "$image" >/dev/null; then
    echo "::warning::cannot pull $image"
    failed=1
    echo "::endgroup::"
    continue
  fi
  entrypoint=$(docker image inspect "$image" --format '{{index .Config.Entrypoint 0}}')
  container=$(docker create --platform linux/amd64 "$image")
  docker cp -q "$container:$entrypoint" "$work/binary"
  docker rm "$container" >/dev/null

  if govulncheck -mode binary -format json "$work/binary" | bash "$hack_dir/govulncheck-filter.sh"; then
    :
  else
    echo "::error::$image ships called vulnerabilities"
    vulnerable=1
  fi
  rm -f "$work/binary"
  echo "::endgroup::"
done

if ((vulnerable)); then
  exit 1
elif ((failed)); then
  exit 2
fi
