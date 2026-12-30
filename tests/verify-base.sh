#!/usr/bin/env bash
# Tests for .github/scripts/verify-base.sh with a stub cosign (no network). Run: tests/verify-base.sh
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
script="${here}/../.github/scripts/verify-base.sh"
pass=0
failn=0
ok() { pass=$((pass + 1)); echo "ok   $1"; }
bad() { failn=$((failn + 1)); echo "FAIL $1"; }

tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
mkdir -p "${tmp}/bin" "${tmp}/repo/a" "${tmp}/repo/b"
# stub: records its arguments, fails when STUB_FAIL=1
cat >"${tmp}/bin/cosign" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"${STUB_LOG}"
[[ "${STUB_FAIL:-0}" != 1 ]]
STUB
chmod +x "${tmp}/bin/cosign"
export STUB_LOG="${tmp}/log" PATH="${tmp}/bin:${PATH}" REPO_ROOT="${tmp}/repo"
d=sha256:aedb5571d398ca0368f273efc28ef70dd5553c88c6eb6d0c72e6990d66af488c

# image without base-verify.env: skipped, cosign not called
printf 'FROM ghcr.io/x/y:latest\n' >"${tmp}/repo/b/Containerfile"
: >"${STUB_LOG}"
if "${script}" b >/dev/null 2>&1 && [[ ! -s "${STUB_LOG}" ]]; then ok "no base-verify.env: skipped"; else bad "no base-verify.env: skipped"; fi

printf 'FROM scratch AS ctx\nFROM ghcr.io/x/y:latest@%s\n' "${d}" >"${tmp}/repo/a/Containerfile"
echo KEY >"${tmp}/repo/a/k.pub"
echo 'BASE_KEY=k.pub' >"${tmp}/repo/a/base-verify.env"
: >"${STUB_LOG}"
if "${script}" a >/dev/null 2>&1 && grep -q "ghcr.io/x/y@${d}" "${STUB_LOG}" && grep -q -- "--key ${tmp}/repo/a/k.pub" "${STUB_LOG}"; then ok "verifies repo@digest with the key"; else bad "verifies repo@digest with the key"; fi

if STUB_FAIL=1 "${script}" a >/dev/null 2>&1; then bad "failed verification stops the build"; else ok "failed verification stops the build"; fi

printf 'FROM ghcr.io/x/y:latest\n' >"${tmp}/repo/a/Containerfile"
if "${script}" a >/dev/null 2>&1; then bad "base without digest is refused"; else ok "base without digest is refused"; fi

printf 'FROM ghcr.io/x/y@%s\n' "${d}" >"${tmp}/repo/a/Containerfile"
echo 'BASE_KEY=missing.pub' >"${tmp}/repo/a/base-verify.env"
if "${script}" a >/dev/null 2>&1; then bad "missing key file is refused"; else ok "missing key file is refused"; fi

echo
echo "${pass} passed, ${failn} failed"
((failn == 0))
