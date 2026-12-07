#!/usr/bin/env bash
# Builds a Fedora RPM from Anthropic's official Claude Desktop .deb.
# Anthropic publishes Linux packages for Debian and Ubuntu only.
# This script checks the apt repo signature and the .deb checksum,
# then wraps the same files in an RPM. Run it again to update.
#
# Usage: build.sh
# Needs: rpm-build, dpkg (for dpkg-deb), gnupg2, curl.
# Then:  sudo dnf install <printed path>
set -euo pipefail

FPR=31DDDE24DDFAB679F42D7BD2BAA929FF1A7ECACE
REPO=https://downloads.claude.ai/claude-desktop/apt/stable
KEY=https://downloads.claude.ai/claude-desktop/key.asc
INDEX=main/binary-amd64/Packages
WORK=${XDG_CACHE_HOME:-$HOME/.cache}/claude-desktop-rpm

for t in rpmbuild dpkg-deb gpg curl; do
  command -v $t >/dev/null || { echo "missing: $t" >&2; exit 1; }
done

rm -rf "$WORK"
mkdir -p "$WORK"
cd "$WORK"
export GNUPGHOME=$WORK/gnupg
mkdir -m 700 "$GNUPGHOME"

curl -fsSLo key.asc "$KEY"
got=$(gpg --show-keys --with-colons key.asc | awk -F: '/^fpr/{print $10}')
[ "$got" = "$FPR" ] || { echo "key fingerprint mismatch: $got" >&2; exit 1; }
gpg -q --import key.asc

curl -fsSLO "$REPO/dists/stable/InRelease"
gpg --status-fd 1 --verify InRelease 2>/dev/null | grep -q "VALIDSIG $FPR" \
  || { echo "InRelease signature check failed" >&2; exit 1; }

curl -fsSLo Packages "$REPO/dists/stable/$INDEX"
want=$(awk -v f="$INDEX" '/^SHA256:/{s=1;next} /^[^ ]/{s=0}
  s && $3==f {print $1}' InRelease)
[ "$(sha256sum Packages | cut -d' ' -f1)" = "$want" ] \
  || { echo "Packages checksum mismatch" >&2; exit 1; }

# Newest claude-desktop entry: version, file, checksum.
read -r VER FILE SUM < <(awk '
  /^Package:/  {p=$2} /^Version:/ {v=$2}
  /^Filename:/ {f=$2} /^SHA256:/  {s=$2}
  /^$/ {if (p=="claude-desktop") print v, f, s; p=""}
  END  {if (p=="claude-desktop") print v, f, s}' Packages | sort -V | tail -1)

curl -fsSLo claude-desktop.deb "$REPO/$FILE"
echo "$SUM  claude-desktop.deb" | sha256sum -c --quiet

dpkg-deb -x claude-desktop.deb root
rm -rf root/usr/share/lintian

cat > claude-desktop.spec <<EOF
%global debug_package %{nil}
%global __os_install_post %{nil}
%define _build_id_links none

Name:          claude-desktop
Version:       $VER
Release:       1.repack%{?dist}
Summary:       Claude Desktop, Anthropic's Linux build repackaged as RPM
License:       Proprietary
URL:           https://claude.com/download
ExclusiveArch: x86_64
AutoReqProv:   no
Requires:      gtk3 libnotify nss xdg-utils at-spi2-core libdrm mesa-libgbm
Requires:      libxcb libsecret glib2 libXtst libuuid pipewire-libs
Requires:      xdg-desktop-portal

%description
Files from Anthropic's claude-desktop_${VER}_amd64.deb, unchanged.
The GNOME search provider and MIME types that the .deb registers in
its postinst script are shipped here as regular package files.

%install
cp -a $WORK/root/. %{buildroot}/
R=%{buildroot}/usr/lib/claude-desktop/resources
install -Dm644 \$R/gnome-search-provider/com.anthropic.Claude.search-provider.ini \
  %{buildroot}/usr/share/gnome-shell/search-providers/com.anthropic.Claude.search-provider.ini
install -Dm644 \$R/gnome-search-provider/com.anthropic.Claude.SearchProvider.service \
  %{buildroot}/usr/share/dbus-1/services/com.anthropic.Claude.SearchProvider.service
install -Dm644 \$R/linux-mime/com.anthropic.Claude.xml \
  %{buildroot}/usr/share/mime/packages/com.anthropic.Claude.xml

%files
%defattr(-,root,root,-)
/usr/bin/claude-desktop
/usr/lib/claude-desktop
%attr(4755,root,root) /usr/lib/claude-desktop/chrome-sandbox
/usr/share/applications/com.anthropic.Claude.desktop
/usr/share/icons/hicolor/*/apps/claude-desktop.png
/usr/share/doc/claude-desktop
/usr/share/gnome-shell/search-providers/com.anthropic.Claude.search-provider.ini
/usr/share/dbus-1/services/com.anthropic.Claude.SearchProvider.service
/usr/share/mime/packages/com.anthropic.Claude.xml
EOF

rpmbuild -bb --quiet --define "_topdir $WORK/rpmbuild" claude-desktop.spec
ls "$WORK"/rpmbuild/RPMS/x86_64/claude-desktop-*.rpm
