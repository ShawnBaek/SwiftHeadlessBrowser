#!/bin/bash
# Runs the tests on Linux, in Apple's container tool: https://github.com/apple/container
#
#   Scripts/test-linux.sh                       run every test
#   Scripts/test-linux.sh --filter BrowserTests pass arguments on to `swift test`
#   SANDBOX=1 Scripts/test-linux.sh             allow WebKit's sandbox, which containers block
set -euo pipefail
cd "$(dirname "$0")/.."

container system status >/dev/null 2>&1 || {
    echo "Start the container service first: container system start" >&2
    exit 1
}

# The image is named after the Containerfile's contents, so it is built again only when that changes.
file=Tests/Linux/Containerfile
image=swift-headless-browser-test:$(shasum -a 256 $file | cut -c1-12)
container image inspect $image >/dev/null 2>&1 ||
    container build --cpus 4 --memory 4g --tag $image --file $file Tests/Linux

volume=swift-headless-browser-build
# The Linux build goes in a volume, apart from the Mac's .build folder, so that
# later runs are quick.
container volume inspect $volume >/dev/null 2>&1 || container volume create $volume >/dev/null
# The container is a virtual machine of its own, so these give no access to the Mac.
capabilities=()
[[ ${SANDBOX:-0} == 1 ]] && capabilities=(--cap-add CAP_SYS_ADMIN --cap-add CAP_NET_ADMIN)
exec container run --rm --init --cpus 4 --memory 6g ${capabilities[@]+"${capabilities[@]}"} \
    --env LIVE_SITES="${LIVE_SITES:-0}" \
    --volume "$PWD:/package:ro" --volume $volume:/build --workdir /package \
    $image swift test --scratch-path /build --force-resolved-versions "$@"
