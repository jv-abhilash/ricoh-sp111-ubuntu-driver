# Ricoh SP 111 DDST Printer Driver for Ubuntu 24.04

CUPS driver for the Ricoh Aficio SP 111 (and SP 100 series) DDST printers on Ubuntu 24.04 with Python 3 and CUPS 2.4.7.

Based on the original [Ricoh_Aficio_SP1XX_CUPS_driver](https://github.com/alysogorov/Ricoh_Aficio_SP1XX_CUPS_driver) by Serge V Shistarev (alys), with patches for Python 3 and modern CUPS compatibility.

## Quick Install

```bash
git clone https://github.com/jv-abhilash/ricoh-sp111-ubuntu-driver.git
cd ricoh-sp111-ubuntu-driver
sudo ./install.sh
```

The installer will:
- Install all required packages (CUPS, Ghostscript, netpbm, Python 3, poppler-utils, etc.)
- Copy the driver and CUPS filter files to their correct locations
- Configure MIME routing for the custom DDST format
- Set up AppArmor permissions
- Create the temp directory with correct ownership
- Auto-detect the printer on USB and add it to CUPS

## What This Driver Does

Ricoh SP 111 (and similar SP 1XX models) use a proprietary "DDST" page description language, not standard PostScript or PCL. This driver converts print jobs through the following pipeline:

```
PDF/PS/Text  -->  PostScript  -->  PBM raster  -->  JBIG compressed  -->  PJL/DDST output
              (pdf2ps/gs)       (ghostscript)      (pbmtojbg)           (this driver)
```

## CUPS Filter Chain (Ubuntu 24.04)

Ubuntu 24.04 uses CUPS 2.x with `cfFilterChain`, which bypasses traditional PPD `cupsFilter` routing. To work around this, the driver uses a custom MIME type with explicit conversion rules:

```
application/pdf            --> ricoh-sp1xx-wrapper  (via pdftops)
application/postscript     --> ricoh-sp1xx-wrapper  (passthrough)
application/vnd.cups-ps    --> ricoh-sp1xx-wrapper  (passthrough)
text/plain                 --> ricoh-sp1xx-wrapper  (via texttopdf)
```

The wrapper (`ricoh-sp1xx-wrapper`) handles the final conversion by calling the Python driver.

## Files

| File | Installed To | Purpose |
|------|-------------|---------|
| `ricoh-sp1xx-drv.py` | `/opt/ricoh_driver/` | Main Python driver - converts PS to DDST |
| `system-files/ricoh-sp1xx` | `/usr/lib/cups/filter/` | CUPS filter entry point |
| `system-files/ricoh-sp1xx-wrapper` | `/usr/lib/cups/filter/` | CUPS filter wrapper (PDF/PS to DDST pipeline) |
| `system-files/ricoh-sp1xx.convs` | `/usr/share/cups/mime/` | MIME conversion routing rules |
| `system-files/ricoh-sp1xx.types` | `/usr/share/cups/mime/` | Custom MIME type declaration |
| `system-files/SP-111-DDST.ppd` | `/usr/share/ppd/ricoh/` | PPD printer description file |
| `system-files/ricoh-sp1xx.conf` | `/etc/tmpfiles.d/` | tmpfiles.d config for temp directory |
| `system-files/apparmor-usr.sbin.cupsd` | `/etc/apparmor.d/local/` | AppArmor rules for CUPS |
| `install.sh` | - | Installer script |

## Python 3 Patches Applied

The original driver was written for Python 2. The following patches were applied for Python 3 compatibility:

1. **`getInput()`**: Was returning `" -"` (stdin flag) always. Fixed to return `sys.argv[6]` when a file path argument is provided.
2. **`sys.stdout.buffer`**: Python 3 stdout is text mode by default. Changed to `sys.stdout.buffer` for binary output.
3. **File open mode**: Changed `open(fn, "w")` to `open(fn, "wb")` for binary output files.
4. **`.encode("ascii")`**: Added `errors="replace"` to handle Unicode filenames without crashing.
5. **`parsePbmSize()`**: Was calling `.split(" ")` on bytes. Added `.decode("ascii")` before splitting.
6. **Loop condition**: `while inx < llast_page` skipped the last page (and single-page documents). Fixed to `while inx <= llast_page` in all loops (non-duplex and duplex).

## Requirements

- Ubuntu 24.04 (or compatible Debian-based distro with CUPS 2.x)
- Python 3
- Ghostscript
- netpbm (provides `pbmtojbg`)
- poppler-utils (provides `pdf2ps`)
- CUPS 2.x

All dependencies are installed automatically by `install.sh`.

## Manual Printer Setup

If the printer is not auto-detected during installation:

```bash
# 1. Connect printer via USB and turn it on
# 2. Find the printer URI
sudo lpinfo -v | grep -i ricoh

# 3. Add the printer (replace URI with the one found above)
sudo lpadmin -p Ricoh-SP-111 -v usb://Ricoh/SP%20111 -P /usr/share/ppd/ricoh/SP-111-DDST.ppd -E

# 4. Set as default (optional)
sudo lpadmin -d Ricoh-SP-111
```

Or use the CUPS web interface at `http://localhost:631`.

## Testing

```bash
# Print a test page
lp -d SP-111-DDST /usr/share/cups/data/default-testpage.pdf

# Check CUPS status
lpstat -p Ricoh-SP-111

# View debug logs
cat /tmp/ricoh_debug.log
cat /tmp/ricoh-wrapper.log
```

## Troubleshooting

**"Filter failed" error:**
- Check AppArmor: `sudo aa-status | grep cups`
- Check filter permissions: `ls -la /usr/lib/cups/filter/ricoh-sp1xx*`
- Check logs: `cat /tmp/ricoh-wrapper.log` and `cat /var/log/cups/error_log`

**Printer not detected:**
- Ensure the printer is on and connected via USB
- Run `lsusb | grep -i ricoh` to verify USB connection
- Run `sudo lpinfo -v` to see all detected printers

**Single page not printing (or last page missing in duplex):**
- Ensure the loop fix (`<=` instead of `<`) is applied. Run `install.sh` again.

**Permission errors on /tmp/ricoh_sp1xxx:**
- Run: `sudo mkdir -p /tmp/ricoh_sp1xxx && sudo chown lp:lp /tmp/ricoh_sp1xxx && sudo chmod 775 /tmp/ricoh_sp1xxx`

## Supported Paper Sizes

A4, A5, A6, Letter, Legal, B5, B6

## Supported Resolutions

600 DPI (default), 1200x600 DPI

## License

Based on the original work by Serge V Shistarev (alys). See the original repository for license terms.
