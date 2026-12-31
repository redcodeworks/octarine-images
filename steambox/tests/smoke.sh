#!/usr/bin/bash
# Smoke test, run INSIDE the built image:
#   podman run --rm -v ./tests/smoke.sh:/smoke.sh:ro <image> bash /smoke.sh
# Collects every failure and exits non-zero at the end listing each one, so one run shows everything.
set -uo pipefail

failures=()
fail() {
	echo "SMOKE FAIL: $*" >&2
	failures+=("$*")
}

# build residue must not ship
for f in /root/.ssh /root/.viminfo /root/.cache /root/.local/share/wget; do
	[ ! -e "$f" ] || fail "residue in the image: $f"
done
[ -z "$(find /var/cache/pacman/pkg -type f 2>/dev/null | head -n1)" ] || fail "pacman package cache shipped in the image"
echo "checked: no pacman cache or root residue"

# our additions and the Steam core
for p in gamescope gamemode lib32-gamemode vulkan-radeon steam mangohud lib32-mangohud; do
	pacman -Q "$p" >/dev/null 2>&1 || fail "package missing: $p"
done
command -v steam >/dev/null || fail "steam binary not found"
if command -v gamescope >/dev/null; then
	gamescope --help >/dev/null 2>&1 || gamescope --version >/dev/null 2>&1 || fail "gamescope does not start"
else
	fail "gamescope binary not found"
fi
echo "checked: steam, gamescope, gamemode, vulkan-radeon"

# does a library load: no unresolved dependency (ldd also handles 32-bit ELF when the lib32 loader is installed)
elf_ok() { # <file>
	local f=$1 out
	[ -f "$f" ] || return 1
	[ "$(head -c4 "$f" | tr -d '\0')" = $'\x7f'ELF ] || return 1
	out=$(ldd "$f" 2>&1) || {
		fail "ldd failed on $f: $out"
		return 0
	}
	if grep -q 'not found' <<<"$out"; then
		fail "$f has unresolved dependencies: $(grep 'not found' <<<"$out" | tr -s ' \t\n' ' ')"
	fi
	return 0
}

# Vulkan: Arch ships ONE radeon_icd.json for both architectures; the 32-bit driver is /usr/lib32/libvulkan_radeon.so
[ -f /usr/share/vulkan/icd.d/radeon_icd.json ] || fail "no RADV ICD file /usr/share/vulkan/icd.d/radeon_icd.json"
[ -f /usr/lib/libvulkan_radeon.so ] || fail "no 64-bit RADV driver /usr/lib/libvulkan_radeon.so"
if [ -f /usr/lib32/libvulkan_radeon.so ]; then
	elf_ok /usr/lib32/libvulkan_radeon.so || fail "/usr/lib32/libvulkan_radeon.so is not an ELF file"
else
	fail "no 32-bit RADV driver /usr/lib32/libvulkan_radeon.so"
fi
m64=$(pacman -Q mesa 2>/dev/null | awk '{print $2}')
m32=$(pacman -Q lib32-mesa 2>/dev/null | awk '{print $2}')
{ [ -n "$m64" ] && [ "$m64" = "$m32" ]; } || fail "mesa '$m64' and lib32-mesa '$m32' differ or are missing"
echo "checked: RADV ICD and drivers for both architectures, mesa and lib32-mesa ($m64)"

# AUR-built libraries of the base are not rebuilt by the system upgrade: every one must still load
# (no unresolved dependency). A package may be named with or without the -git suffix.
checked=0
check_libs() { # <name> [<alternative name> ...]
	local p found="" f n=0
	for p in "$@"; do
		if pacman -Q "$p" >/dev/null 2>&1; then
			found=$p
			break
		fi
	done
	if [ -z "$found" ]; then
		fail "AUR-built package not installed (looked for: $*)"
		return 0
	fi
	while IFS= read -r f; do
		[ -f "$f" ] || continue
		elf_ok "$f" || continue
		n=$((n + 1))
	done < <(pacman -Qlq "$found" | grep -E '\.so(\.[0-9]+)*$')
	checked=$((checked + n))
	[ "$n" -gt 0 ] || fail "$found: no shared library found to check"
	echo "checked: $found ($n libraries)"
}
check_libs lib32-openal
check_libs vkbasalt
check_libs lib32-vkbasalt
check_libs obs-vkcapture-git obs-vkcapture
check_libs lib32-obs-vkcapture-git lib32-obs-vkcapture
echo "checked: $checked libraries load-checked"

# the one desktop entry
d=/usr/share/applications/steamos-exit.desktop
if [ -f "$d" ]; then
	grep -qx 'Exec=/usr/bin/steam -shutdown' "$d" || fail "Exit SteamOS entry has the wrong Exec"
	grep -qx 'Name=Exit SteamOS' "$d" || fail "Exit SteamOS entry has the wrong Name"
else
	fail "desktop entry missing: $d"
fi
for f in /usr/share/applications/*ghostty* /usr/share/applications/*irefox*; do
	[ ! -e "$f" ] || fail "unexpected desktop entry: $f"
done
echo "checked: Exit SteamOS desktop entry"

# versions, for comparison with the host
if [ -s /usr/share/steambox/VERSIONS ]; then cat /usr/share/steambox/VERSIONS; else fail "/usr/share/steambox/VERSIONS missing"; fi
pacman -Q gamescope steam mesa 2>/dev/null || true
echo "image size (usr, MiB): $(du -sxm /usr | cut -f1)"

# a distrobox shares the user's home at runtime: the image must carry nothing user-specific
if [ -d /home ] && [ -n "$(find /home -mindepth 1 -maxdepth 2 2>/dev/null | head -n1)" ]; then
	fail "/home is not empty: $(find /home -mindepth 1 -maxdepth 2 | head -n5 | tr '\n' ' ')"
fi
extra=$(awk -F: '$3 >= 1000 && $3 < 65534 {print $1}' /etc/passwd | tr '\n' ' ')
[ -z "$extra" ] || fail "image defines regular users: $extra"
echo "checked: no user-specific content in /home or /etc/passwd"

if [ "${#failures[@]}" -gt 0 ]; then
	echo "SMOKE FAILED: ${#failures[@]} problem(s):" >&2
	printf '  - %s\n' "${failures[@]}" >&2
	exit 1
fi
echo "SMOKE PASS"
