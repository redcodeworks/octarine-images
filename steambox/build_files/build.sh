#!/usr/bin/bash
# Runs once inside the build (RUN in the Containerfile, /ctx mounted). Official Arch packages only.
set -eoux pipefail

# Full upgrade first, then our additions, in one transaction. The AUR-built packages of the base
# (vkbasalt, obs-vkcapture, lib32-*, protontricks-git, steamcmd) are NOT rebuilt by this: tests/smoke.sh
# load-checks their libraries against the upgraded system.
mapfile -t pkgs < <(sed -e 's/[[:space:]]*#.*$//' -e '/^[[:space:]]*$/d' /ctx/packages/required-arch.txt)
pacman -Syu --noconfirm --needed "${pkgs[@]}"

# What this image ships, for comparison with the host (gamescope, Steam, Mesa)
install -d /usr/share/steambox
{
	echo "# Versions in this image (pacman -Q)"
	pacman -Q gamescope steam mesa lib32-mesa vulkan-radeon lib32-vulkan-radeon gamemode
	echo "built: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
} >/usr/share/steambox/VERSIONS
cat /usr/share/steambox/VERSIONS

# The one desktop entry of the image (Exit SteamOS)
cp -a /ctx/files/usr/. /usr/
chmod 0644 /usr/share/applications/steamos-exit.desktop

# Build residue that must not ship
pacman -Scc --noconfirm
rm -rf /var/cache/pacman/pkg/* /tmp/* /root/.cache /root/.ssh /root/.viminfo /root/.local/share/wget 2>/dev/null || true
