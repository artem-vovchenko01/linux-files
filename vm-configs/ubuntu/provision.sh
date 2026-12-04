#!/usr/bin/env bash
# Turn the fresh Ubuntu Server install into the EPAM desktop VM.
# Run on the host after `vm.sh up ubuntu`. Safe to re-run.
# It does not install the OPSWAT agent: see README.md next to this file.
set -euo pipefail

VM=~/linux-files/scripts/vm/vm.sh

"$VM" ssh ubuntu sudo bash -s -- "$USER" <<'GUEST'
set -euo pipefail
user=$1
export DEBIAN_FRONTEND=noninteractive

apt-get update
apt-get -y full-upgrade

# Desktop: Xfce (Xubuntu core) idles near 1 GB; GNOME needs 2-3 GB.
apt-get -y install xubuntu-core
mkdir -p /etc/lightdm/lightdm.conf.d
cat > /etc/lightdm/lightdm.conf.d/50-autologin.conf <<EOF
[Seat:*]
autologin-user=$user
EOF
systemctl set-default graphical.target
# Autologin never unlocks a keyring, so Chrome would ask for a keyring
# password at each start. Without the keyring it keeps cookies in its own
# store, on the LUKS disk.
apt-get -y purge gnome-keyring

# Chrome from Google's own apt repository, so it updates with the system.
if ! command -v google-chrome >/dev/null; then
  curl -fsSLo /tmp/chrome.deb https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb
  apt-get -y install /tmp/chrome.deb
  rm -f /tmp/chrome.deb
fi

# What OPSWAT checks: anti-malware with fresh definitions and real-time
# protection, a firewall, current patches. Also work and GUI-control CLIs.
apt-get -y install clamav clamav-freshclam clamav-daemon clamdscan ufw unattended-upgrades \
  xclip xdotool wmctrl ripgrep fd-find sqlite3 python3-pip python3-venv unzip poppler-utils
systemctl enable --now clamav-freshclam
ufw allow 22/tcp
ufw --force enable

# Real-time protection: clamonacc blocks access to infected files under
# /home, /tmp and /var/tmp. It starts only after clamd answers a scan;
# started earlier, it blocks every file open, SSH and the desktop included.
install -d -o clamav -g clamav -m 700 /var/lib/clamav/tmp
set_clamd() {
  sed -i "/^$1 /d" /etc/clamav/clamd.conf
  echo "$1 $2" >> /etc/clamav/clamd.conf
}
set_clamd LocalSocketMode 660
set_clamd EnableReloadCommand true
set_clamd OnAccessMaxFileSize 5M
set_clamd OnAccessExcludeUname clamav
set_clamd OnAccessPrevention yes
set_clamd TemporaryDirectory /var/lib/clamav/tmp
sed -i "/^OnAccessIncludePath /d" /etc/clamav/clamd.conf
printf 'OnAccessIncludePath %s\n' /home /tmp /var/tmp >> /etc/clamav/clamd.conf
mkdir -p /etc/systemd/system/clamav-clamonacc.service.d
cat > /etc/systemd/system/clamav-clamonacc.service.d/override.conf <<EOF
[Unit]
BindsTo=clamav-daemon.service

[Service]
ExecStartPre=
ExecStartPre=/usr/bin/clamdscan --wait --ping=60:1 --fdpass /etc/hostname
ExecStart=
ExecStart=/usr/sbin/clamonacc -F --fdpass --wait --ping=60:1 --log=/var/log/clamav/clamonacc.log
Restart=on-failure
RestartSec=5
EOF
systemctl daemon-reload
systemctl enable clamav-daemon clamav-clamonacc
systemctl restart clamav-daemon
systemctl restart clamav-clamonacc

# No screen saver and no idle lock: no one sits at this desktop, and a
# locked screen stops the agents that drive it.
xml=/home/$user/.config/xfce4/xfconf/xfce-perchannel-xml
install -d -o "$user" -g "$user" /home/$user/.config /home/$user/.config/xfce4 \
  /home/$user/.config/xfce4/xfconf "$xml"
cat > "$xml/xfce4-screensaver.xml" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfce4-screensaver" version="1.0">
  <property name="saver" type="empty">
    <property name="enabled" type="bool" value="false"/>
  </property>
  <property name="lock" type="empty">
    <property name="enabled" type="bool" value="false"/>
  </property>
</channel>
EOF
# The display never sleeps: a sleeping display shows agents a black screen.
cat > "$xml/xfce4-power-manager.xml" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfce4-power-manager" version="1.0">
  <property name="xfce4-power-manager" type="empty">
    <property name="dpms-enabled" type="bool" value="false"/>
    <property name="blank-on-ac" type="int" value="0"/>
    <property name="dpms-on-ac-sleep" type="int" value="0"/>
    <property name="dpms-on-ac-off" type="int" value="0"/>
  </property>
</channel>
EOF
chown "$user:$user" "$xml/xfce4-screensaver.xml" "$xml/xfce4-power-manager.xml"
GUEST
echo "Provisioned. Restart the guest to enter the desktop: vm.sh off ubuntu; vm.sh up ubuntu"
