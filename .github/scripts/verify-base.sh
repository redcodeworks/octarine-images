#!/usr/bin/env bash
# Verify the pinned base image of an image directory before it is built, failing closed.
#   verify-base.sh <image dir>
# Only an image whose directory has base-verify.env (BASE_KEY=<public key file, relative to the directory>) is checked;
# every other image is skipped with exit 0. The digest comes from the pinned FROM line (`...@sha256:<64 hex>`) of
# <dir>/Containerfile; a missing key, a FROM without a digest or a failed `cosign verify --key` stops the build.
# REPO_ROOT overrides the repository root (tests).
set -euo pipefail

root="${REPO_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
dir=${1:?usage: verify-base.sh <image dir>}
cfg="${root}/${dir}/base-verify.env"
if [[ ! -f "${cfg}" ]]; then
	echo "no base-verify.env in ${dir}: base not verified (by design for this image)"
	exit 0
fi

key=$(sed -n 's/^BASE_KEY=//p' "${cfg}" | tr -d "\"'" | head -n1)
[[ -n "${key}" && -f "${root}/${dir}/${key}" ]] || {
	echo "::error::${dir}/base-verify.env: BASE_KEY missing or the key file does not exist"
	exit 1
}

# the last FROM line is the base of the final stage (the first stage is the build-context stage)
from=$(grep -E '^FROM ' "${root}/${dir}/Containerfile" | grep -v ' AS ctx$' | tail -n1 | awk '{print $2}')
if [[ ! "${from}" =~ ^([^@]+)@(sha256:[0-9a-f]{64})$ ]]; then
	echo "::error::${dir}/Containerfile: the base '${from}' is not pinned by digest, cannot verify it"
	exit 1
fi
repo=${BASH_REMATCH[1]%:*}
digest=${BASH_REMATCH[2]}
# a repository with a port would have its colon cut: the tag is only dropped when it follows the last slash
[[ "${BASH_REMATCH[1]##*/}" == *:* ]] || repo=${BASH_REMATCH[1]}

echo "Verifying ${repo}@${digest} against ${dir}/${key}"
cosign verify --key "${root}/${dir}/${key}" "${repo}@${digest}" >/dev/null
echo "base verified: ${repo}@${digest}"
