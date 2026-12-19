#!/usr/bin/env bash
# Hardware: 240x240 ST7789, SPI0 CE0, D/C GPIO25, backlight GPIO22.
set -Eeuo pipefail

REPO_URL='https://raw.githubusercontent.com/Maik-Wi/raspap-display/main/stats-240.py'
INSTALL_DIR='/opt/raspap-display'
VENV_DIR="$INSTALL_DIR/venv"
SCRIPT_PATH="$INSTALL_DIR/stats-240.py"
SERVICE_NAME='raspap-display.service'
SERVICE_PATH="/etc/systemd/system/$SERVICE_NAME"
SPI_CHANGED=0

log() { printf '\n[raspap-display] %s\n' "$*"; }
fail() { printf '\n[raspap-display] ERROR: %s\n' "$*" >&2; exit 1; }
trap 'printf "\n[raspap-display] Failed at line %s. Check the output above.\n" "$LINENO" >&2' ERR

(( EUID == 0 )) || fail 'Run with sudo: sudo bash install-raspap-display.sh'
[[ -f /etc/os-release ]] || fail 'Cannot identify operating system.'
# shellcheck source=/dev/null
. /etc/os-release
[[ "${ID:-}" == 'raspbian' || "${ID:-}" == 'debian' || "${ID_LIKE:-}" == *debian* ]] || fail 'Only Raspberry Pi OS / Debian-family systems are supported.'
[[ -e /proc/device-tree/model ]] || fail 'This script must run on a Raspberry Pi.'
if ! tr -d '\0' < /proc/device-tree/model | grep -qi 'Raspberry Pi'; then
  fail 'Raspberry Pi hardware was not detected.'
fi
command -v apt-get >/dev/null || fail 'apt-get is missing.'
command -v systemctl >/dev/null || fail 'systemd is required.'

if ! systemctl list-unit-files --no-legend 2>/dev/null | grep -Eq '^hostapd\.service|^raspap'; then
  log 'Note: could not verify an existing RaspAP / hostapd installation. The display will still be installed.'
fi

log 'Installing prerequisites ...'
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y --no-install-recommends \
  ca-certificates curl python3 python3-pip python3-venv python3-dev \
  python3-pil python3-numpy python3-libgpiod \
  fonts-dejavu-core vnstat libgpiod2 2>/dev/null || {
    # Debian Trixie may ship a renamed libgpiod package.
    apt-get install -y --no-install-recommends \
      ca-certificates curl python3 python3-pip python3-venv python3-dev \
      python3-pil python3-numpy fonts-dejavu-core vnstat
  }

log 'Enabling SPI in the Raspberry Pi boot configuration ...'
BOOT_CONFIG=''
if [[ -f /boot/firmware/config.txt ]]; then
  BOOT_CONFIG='/boot/firmware/config.txt'
elif [[ -f /boot/config.txt ]]; then
  BOOT_CONFIG='/boot/config.txt'
else
  fail 'Cannot find Raspberry Pi boot config (/boot/firmware/config.txt or /boot/config.txt).'
fi
cp -a "$BOOT_CONFIG" "${BOOT_CONFIG}.raspap-display.bak.$(date +%Y%m%d-%H%M%S)"
# Replace an existing disabled SPI directive; otherwise append a global setting.
# A config section can supersede global settings: warn if that happens.
if grep -Eq '^[[:space:]]*dtparam=spi=on([[:space:]]*(#.*)?)?$' "$BOOT_CONFIG"; then
  log 'SPI is already enabled in the boot configuration.'
elif grep -Eq '^[[:space:]]*dtparam=spi=off([[:space:]]*(#.*)?)?$' "$BOOT_CONFIG"; then
  sed -i -E 's/^[[:space:]]*dtparam=spi=off([[:space:]]*(#.*)?)?$/dtparam=spi=on/' "$BOOT_CONFIG"
  SPI_CHANGED=1
else
  printf '\n[all]\n# Enabled by raspap-display installer\ndtparam=spi=on\n' >> "$BOOT_CONFIG"
  SPI_CHANGED=1
fi
if grep -Eq '^\[[^]]+\]' "$BOOT_CONFIG"; then
  log 'Note: check for later model-specific SPI overrides in the boot config if SPI does not appear.'
fi

log 'Preparing Python virtual environment ...'
install -d -m 0755 "$INSTALL_DIR"
if [[ ! -x "$VENV_DIR/bin/python" ]]; then
  python3 -m venv --system-site-packages "$VENV_DIR"
fi
"$VENV_DIR/bin/python" -m pip install --upgrade pip
"$VENV_DIR/bin/python" -m pip install --upgrade \
  adafruit-blinka adafruit-circuitpython-rgb-display spidev pillow

log 'Downloading the upstream display program ...'
curl --fail --location --silent --show-error --retry 3 "$REPO_URL" -o "${SCRIPT_PATH}.download"
[[ -s "${SCRIPT_PATH}.download" ]] || fail 'Display program download is empty.'
install -m 0644 "${SCRIPT_PATH}.download" "$SCRIPT_PATH"
rm -f "${SCRIPT_PATH}.download"

log 'Applying minimal compatibility fixes ...'
"$VENV_DIR/bin/python" - "$SCRIPT_PATH" <<'PY'
import pathlib
import sys
p = pathlib.Path(sys.argv[1])
s = p.read_text()
# Pillow >= 10 removed FreeTypeFont.getsize(). Compute the height from getbbox().
s = s.replace('font.getsize(IP)[1]', '(font.getbbox(IP)[3] - font.getbbox(IP)[1])')
s = s.replace('font.getsize(Hostapd)[1]', '(font.getbbox(Hostapd)[3] - font.getbbox(Hostapd)[1])')
s = s.replace('font.getsize(DataTx)[1]', '(font.getbbox(DataTx)[3] - font.getbbox(DataTx)[1])')
s = s.replace('font.getsize(MemUsage)[1]', '(font.getbbox(MemUsage)[3] - font.getbbox(MemUsage)[1])')
s = s.replace('font.getsize(Disk)[1]', '(font.getbbox(Disk)[3] - font.getbbox(Disk)[1])')
# Upstream command uses locale-dependent 'vnstat -i wlan0' text output.
# Keep original display format but tolerate missing/renamed WLAN device or vnstat data.
s = s.replace(
    'DataTx = subprocess.check_output(cmd, shell=True).decode("utf-8")',
    'try:\n'
    '        DataTx = subprocess.check_output(cmd, shell=True).decode("utf-8")\n'
    '    except (OSError, subprocess.CalledProcessError):\n'
    '        DataTx = "Data Tx: n/a"\n'
    '    if not DataTx.strip():\n'
    '        DataTx = "Data Tx: n/a"'
)
# Remove the newline in the upstream IP output so text positioning is deterministic.
s = s.replace('IP = "IP: "+subprocess.check_output(cmd, shell=True).decode("utf-8")',
              'IP = "IP: " + subprocess.check_output(cmd, shell=True).decode("utf-8").strip()')
p.write_text(s)
PY
"$VENV_DIR/bin/python" -m py_compile "$SCRIPT_PATH"

log 'Creating systemd service ...'
cat > "$SERVICE_PATH" <<UNIT
[Unit]
Description=RaspAP 240x240 ST7789 statistics display
After=network.target
Wants=network.target
ConditionPathExists=/dev/spidev0.0

[Service]
Type=simple
User=root
WorkingDirectory=$INSTALL_DIR
ExecStart=$VENV_DIR/bin/python -u $SCRIPT_PATH
Environment=PYTHONUNBUFFERED=1
Restart=on-failure
RestartSec=5
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
systemctl enable "$SERVICE_NAME"
systemctl enable --now vnstat.service 2>/dev/null || log 'vnstat.service could not be enabled (statistics may be unavailable).'

if [[ -e /dev/spidev0.0 ]]; then
  log 'SPI device found; starting the display service ...'
  systemctl restart "$SERVICE_NAME"
  sleep 2
  if systemctl is-active --quiet "$SERVICE_NAME"; then
    log 'Display service is active.'
  else
    log 'Display service did not remain active. View the logs with: sudo journalctl -u raspap-display -n 60 --no-pager'
  fi
else
  log 'SPI device /dev/spidev0.0 is not available yet. Service will start after reboot if SPI initializes.'
fi

printf '\nInstallation completed.\n'
printf 'Service status: sudo systemctl status raspap-display\n'
printf 'View logs:      sudo journalctl -u raspap-display -f\n'
if (( SPI_CHANGED )); then
  printf '\nIMPORTANT: SPI boot configuration changed. Reboot now: sudo reboot\n'
elif [[ ! -e /dev/spidev0.0 ]]; then
  printf '\nIMPORTANT: reboot to make SPI available: sudo reboot\n'
fi
printf '\nIf your 240x240 module uses different GPIO pins or offsets, adjust %s.\n' "$SCRIPT_PATH"
