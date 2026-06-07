#!/bin/bash
#
# Ricoh SP 111 DDST Printer Driver Installer for Ubuntu 24.04
# Installs the driver, CUPS filters, MIME routing, and configures the printer.
#
set -e

DRIVER_DIR="/opt/ricoh_driver"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

# --- Helpers ---
info()  { echo "[INFO]  $*"; }
error() { echo "[ERROR] $*" >&2; exit 1; }

# --- Root check ---
if [ "$(id -u)" -ne 0 ]; then
    error "This script must be run as root. Use: sudo ./install.sh"
fi

# --- Install required packages ---
info "Installing required packages..."
apt-get update -qq
apt-get install -y \
    cups \
    cups-filters \
    cups-bsd \
    cups-client \
    ghostscript \
    netpbm \
    python3 \
    poppler-utils \
    apparmor \
    apparmor-utils \
    || error "Failed to install required packages"

# --- Verify critical tools are available ---
info "Verifying required tools..."
for tool in gs python3 pdf2ps pbmtojbg; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        error "Required tool '$tool' not found after package install"
    fi
done
info "All required tools are available."

# --- Create driver directory ---
info "Installing driver to $DRIVER_DIR..."
mkdir -p "$DRIVER_DIR"

# Copy main driver
cp "$SCRIPT_DIR/ricoh-sp1xx-drv.py" "$DRIVER_DIR/ricoh-sp1xx-drv.py"
chmod 755 "$DRIVER_DIR/ricoh-sp1xx-drv.py"

# --- Apply Python 3 patches to the installed driver ---
# These patches ensure the driver works with Python 3 and modern CUPS.
# We apply them to the installed copy so the source repo stays as-is for reference.
info "Applying Python 3 compatibility patches..."

DRIVER_FILE="$DRIVER_DIR/ricoh-sp1xx-drv.py"

# Patch 1: Fix shebang for Python 3
sed -i '1s|^#!/usr/bin/python$|#!/usr/bin/python3|' "$DRIVER_FILE"

# Patch 2: Use sys.stdout.buffer for binary output (already in source, verify)
if ! grep -q 'sys.stdout.buffer' "$DRIVER_FILE"; then
    sed -i 's|__out = sys.stdout|__out = sys.stdout.buffer|' "$DRIVER_FILE"
fi

# Patch 3: Use "wb" mode for file output (already in source, verify)
if grep -q 'open(__out_fn,"w")' "$DRIVER_FILE"; then
    sed -i 's|open(__out_fn,"w")|open(__out_fn,"wb")|' "$DRIVER_FILE"
fi

# Patch 4: Use errors="replace" in encode (already in source, verify)
if grep -q 'encode("ascii")' "$DRIVER_FILE"; then
    sed -i 's|encode("ascii")|encode("ascii", errors="replace")|g' "$DRIVER_FILE"
fi

# Patch 5: Decode bytes in parsePbmSize (already in source, verify)
if ! grep -q '.decode("ascii")' "$DRIVER_FILE"; then
    sed -i '/ls = lrrr.split/i\    if isinstance(lrrr, bytes): lrrr = lrrr.decode("ascii")' "$DRIVER_FILE"
fi

# Patch 6: Fix loop condition <= for single-page documents
# Non-duplex loop
sed -i 's|while inx<llast_page:|while inx<=llast_page:|g' "$DRIVER_FILE"

# Patch 7: Fix exitDriver stdout comparison for buffer mode
sed -i 's|if __out!=sys.stdout:|if __out!=sys.stdout.buffer:|' "$DRIVER_FILE"

info "All patches applied."

# --- Install CUPS filter entry point ---
info "Installing CUPS filters..."
cp "$SCRIPT_DIR/system-files/ricoh-sp1xx" /usr/lib/cups/filter/ricoh-sp1xx
chmod 755 /usr/lib/cups/filter/ricoh-sp1xx
chown root:root /usr/lib/cups/filter/ricoh-sp1xx

# --- Install CUPS filter wrapper ---
cp "$SCRIPT_DIR/system-files/ricoh-sp1xx-wrapper" /usr/lib/cups/filter/ricoh-sp1xx-wrapper
chmod 755 /usr/lib/cups/filter/ricoh-sp1xx-wrapper
chown root:root /usr/lib/cups/filter/ricoh-sp1xx-wrapper

# --- Install MIME type and conversion rules ---
info "Installing MIME type and conversion rules..."
cp "$SCRIPT_DIR/system-files/ricoh-sp1xx.types" /usr/share/cups/mime/ricoh-sp1xx.types
chmod 644 /usr/share/cups/mime/ricoh-sp1xx.types

cp "$SCRIPT_DIR/system-files/ricoh-sp1xx.convs" /usr/share/cups/mime/ricoh-sp1xx.convs
chmod 644 /usr/share/cups/mime/ricoh-sp1xx.convs

# --- Install PPD file ---
info "Installing PPD file..."
mkdir -p /usr/share/ppd/ricoh
cp "$SCRIPT_DIR/system-files/SP-111-DDST.ppd" /usr/share/ppd/ricoh/SP-111-DDST.ppd
chmod 644 /usr/share/ppd/ricoh/SP-111-DDST.ppd

# --- Configure tmpfiles.d for temp directory ---
info "Configuring temp directory..."
cp "$SCRIPT_DIR/system-files/ricoh-sp1xx.conf" /etc/tmpfiles.d/ricoh-sp1xx.conf
chmod 644 /etc/tmpfiles.d/ricoh-sp1xx.conf

# Create temp directory immediately (tmpfiles.d applies on reboot)
mkdir -p /tmp/ricoh_sp1xxx
chown lp:lp /tmp/ricoh_sp1xxx
chmod 775 /tmp/ricoh_sp1xxx

# --- Configure AppArmor ---
info "Configuring AppArmor for CUPS..."
APPARMOR_PROFILE="/etc/apparmor.d/usr.sbin.cupsd"
APPARMOR_LOCAL="/etc/apparmor.d/local/usr.sbin.cupsd"

if [ -f "$APPARMOR_PROFILE" ]; then
    # Use the local override file (preferred method)
    mkdir -p /etc/apparmor.d/local
    cp "$SCRIPT_DIR/system-files/apparmor-usr.sbin.cupsd" "$APPARMOR_LOCAL"
    chmod 644 "$APPARMOR_LOCAL"

    # Ensure the local include exists in the main profile
    if ! grep -q '#include <local/usr.sbin.cupsd>' "$APPARMOR_PROFILE" && \
       ! grep -q 'include <local/usr.sbin.cupsd>' "$APPARMOR_PROFILE"; then
        # Add include before the closing brace
        sed -i '/^}/i\  #include <local/usr.sbin.cupsd>' "$APPARMOR_PROFILE"
        info "Added local include to AppArmor CUPS profile."
    fi

    # Reload AppArmor profile
    if command -v apparmor_parser >/dev/null 2>&1; then
        apparmor_parser -r "$APPARMOR_PROFILE" 2>/dev/null || true
        info "AppArmor profile reloaded."
    fi
else
    info "AppArmor CUPS profile not found, skipping AppArmor configuration."
fi

# --- Restart CUPS ---
info "Restarting CUPS..."
systemctl restart cups || error "Failed to restart CUPS"

# --- Auto-detect and add printer ---
info "Detecting Ricoh SP 111 printer..."
sleep 2  # Give CUPS a moment to detect USB devices

PRINTER_URI=""
# Try to find the printer via lpinfo
if command -v lpinfo >/dev/null 2>&1; then
    PRINTER_URI=$(lpinfo -v 2>/dev/null | grep -i -E 'usb://Ricoh|usb://ricoh' | head -1 | awk '{print $2}')
fi

if [ -n "$PRINTER_URI" ]; then
    info "Found printer at: $PRINTER_URI"
    PRINTER_NAME="Ricoh-SP-111"

    # Remove existing printer if present
    lpadmin -x "$PRINTER_NAME" 2>/dev/null || true

    # Add printer
    lpadmin -p "$PRINTER_NAME" \
        -v "$PRINTER_URI" \
        -P /usr/share/ppd/ricoh/SP-111-DDST.ppd \
        -E \
        || error "Failed to add printer to CUPS"

    # Set as default
    lpadmin -d "$PRINTER_NAME" 2>/dev/null || true

    info "Printer '$PRINTER_NAME' added and enabled."
else
    info "Printer not detected on USB. You can add it manually:"
    info "  1. Connect the printer and turn it on"
    info "  2. Run: sudo lpinfo -v | grep -i ricoh"
    info "  3. Run: sudo lpadmin -p Ricoh-SP-111 -v <URI> -P /usr/share/ppd/ricoh/SP-111-DDST.ppd -E"
    info "  Or use the CUPS web interface at http://localhost:631"
fi

# --- Final verification ---
info ""
info "=== Installation Complete ==="
info "Driver installed to: $DRIVER_DIR/ricoh-sp1xx-drv.py"
info "CUPS filters:        /usr/lib/cups/filter/ricoh-sp1xx{,-wrapper}"
info "MIME rules:           /usr/share/cups/mime/ricoh-sp1xx.{types,convs}"
info "PPD file:             /usr/share/ppd/ricoh/SP-111-DDST.ppd"
info "Temp directory:       /tmp/ricoh_sp1xxx (owner: lp:lp)"
info ""
info "To test printing: lp -d Ricoh-SP-111 /path/to/test.pdf"
info "CUPS web interface:   http://localhost:631"
info "Debug log:            /tmp/ricoh_debug.log"
info "Wrapper log:          /tmp/ricoh-wrapper.log"
