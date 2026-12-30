#!/usr/bin/bash
# Smoke test, run INSIDE the built image:
#   podman run --rm -v ./tests/smoke.sh:/smoke.sh:ro <image> bash /smoke.sh
# Fails on the first missing piece.
set -euo pipefail

fail() {
	echo "SMOKE FAIL: $*" >&2
	exit 1
}

# build residue must not ship
for f in /root/.ssh /root/.viminfo /root/.cache /root/.local/share/wget; do
	[ ! -e "$f" ] || fail "residue in the image: $f"
done
[ -z "$(find /var/cache/pacman/pkg -type f 2>/dev/null | head -n1)" ] || fail "pacman package cache shipped in the image"
echo "ok: no pacman cache or root residue"

# our additions and the Steam core
for p in gamescope gamemode lib32-gamemode vulkan-radeon steam mangohud lib32-mangohud; do
	pacman -Q "$p" >/dev/null 2>&1 || fail "package missing: $p"
done
command -v steam >/dev/null || fail "steam binary not found"
command -v gamescope >/dev/null || fail "gamescope binary not found"
gamescope --help >/dev/null 2>&1 || gamescope --version >/dev/null 2>&1 || fail "gamescope does not start"
echo "ok: steam, gamescope, gamemode, vulkan-radeon present"

# Vulkan: RADV for both architectures, Mesa versions of the 64 and 32-bit builds agree
ls /usr/share/vulkan/icd.d/radeon_icd*.json >/dev/null 2>&1 || fail "no 64-bit RADV ICD file"
ls /usr/share/vulkan/icd.d/radeon_icd*i686*.json >/dev/null 2>&1 || fail "no 32-bit RADV ICD file"
m64=$(pacman -Q mesa | awk '{print $2}')
m32=$(pacman -Q lib32-mesa | awk '{print $2}')
[ "$m64" = "$m32" ] || fail "mesa $m64 and lib32-mesa $m32 differ"
echo "ok: RADV ICDs for both architectures, mesa and lib32-mesa are $m64"

# AUR-built libraries of the base are not rebuilt by the system upgrade: every one must still load
# (no unresolved dependency). A package may be named with or without the -git suffix.
checked=0
check_libs() { # <name> [<alternative name> ...]
	local p found="" f missing
	for p in "$@"; do
		pacman -Q "$p" >/dev/null 2>&1 && found=$p && break
	done
	[ -n "$found" ] || fail "AUR-built package not installed (looked for: $*)"
	while IFS= read -r f; do
		[ -f "$f" ] || continue
		[ "$(head -c4 "$f" | tr -d '\0')" = $'\x7f'ELF ] || continue
		missing=$(ldd "$f" 2>&1 | grep -E 'not found|version .* not found' || true)
		[ -z "$missing" ] || fail "$found: $f has unresolved dependencies: $missing"
		checked=$((checked + 1))
	done < <(pacman -Qlq "$found" | grep -E '\.so(\.[0-9]+)*$')
	echo "ok: $found loads"
}
check_libs lib32-openal
check_libs vkbasalt
check_libs lib32-vkbasalt
check_libs obs-vkcapture-git obs-vkcapture
check_libs lib32-obs-vkcapture-git lib32-obs-vkcapture
[ "$checked" -gt 0 ] || fail "no library was load-checked"
echo "ok: $checked libraries load-checked"

# the one desktop entry
grep -qx 'Exec=/usr/bin/steam -shutdown' /usr/share/applications/steamos-exit.desktop || fail "Exit SteamOS entry missing or wrong"
for f in /usr/share/applications/*ghostty* /usr/share/applications/*irefox*; do
	[ ! -e "$f" ] || fail "unexpected desktop entry: $f"
done
echo "ok: Exit SteamOS desktop entry"

# versions, for comparison with the host
[ -s /usr/share/steambox/VERSIONS ] || fail "/usr/share/steambox/VERSIONS missing"
cat /usr/share/steambox/VERSIONS
echo "image size (usr, MiB): $(du -sxm /usr | cut -f1)"

# a distrobox shares the user's home at runtime: the image must carry nothing user-specific
if [ -d /home ] && [ -n "$(find /home -mindepth 1 -maxdepth 2 2>/dev/null | head -n1)" ]; then
	fail "/home is not empty: $(find /home -mindepth 1 -maxdepth 2 | head -n5 | tr '\n' ' ')"
fi
extra=$(awk -F: '$3 >= 1000 && $3 < 65534 {print $1}' /etc/passwd | tr '\n' ' ')
[ -z "$extra" ] || fail "image defines regular users: $extra"
echo "ok: no user-specific content in /home or /etc/passwd"

echo "SMOKE PASS"
