#!/bin/bash
# Install omarchy-bootpick: link the CLI onto PATH and add its rows to the
# Omarchy menu. Safe to re-run; makes a timestamped backup of the menu file
# and validates the result before saving.
set -euo pipefail

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
bin_src="$repo/bin/omarchy-bootpick"
bin_dir="$HOME/.local/bin"
bin_dst="$bin_dir/omarchy-bootpick"
menu="$HOME/.config/omarchy/extensions/omarchy-menu.jsonc"

[[ -f $bin_src ]] || { echo "missing $bin_src" >&2; exit 1; }
chmod +x "$bin_src"
mkdir -p "$bin_dir"
ln -sfn "$bin_src" "$bin_dst"
echo "✓ linked  $bin_dst -> $bin_src"

if ! bash -lc 'command -v omarchy-bootpick' >/dev/null 2>&1; then
  echo "  note: $bin_dir is not on PATH in a login shell yet — add it, or log out/in."
fi

[[ -d /sys/firmware/efi ]] || echo "  warning: not booted in UEFI mode; boot targets will be unavailable."
command -v efibootmgr >/dev/null || echo "  warning: efibootmgr not found; install it (pacman -S efibootmgr)."

python3 - "$menu" <<'PY'
import json, pathlib, re, sys, time

menu_path = pathlib.Path(sys.argv[1])
START = "// >>> omarchy-bootpick"
END   = "// <<< omarchy-bootpick"

# A "Reboot Into…" submenu under System. Omarchy's menu card fits ~16
# characters, so the rows live under one short parent that carries the
# "reboot into" context and lets each child label stay terse.
# title (parent only): the menu header appends "…" to title-or-label, so the
# parent needs an ellipsis-free title or its header reads "Reboot Into……".
rows = [
    ("system.bootpick", chr(0xF0709), "Reboot Into…", "Reboot Into",
     ["reboot-into", "bootpick"], None, None),
    ("system.bootpick.uefi", chr(0xEA78), "UEFI", None,
     ["uefi", "bios", "firmware-setup"], None, "omarchy-bootpick firmware"),
    ("system.bootpick.menu", chr(0xF035C), "Bootloader", None,
     ["bootloader", "boot-menu"], None, "omarchy-bootpick menu"),
    ("system.bootpick.device", chr(0xF03A), "Another Device…", None,
     ["boot-device", "boot-drive"], None, "omarchy-bootpick device"),
    ("system.bootpick.cancel", chr(0xF0156), "Cancel Override", None,
     None, "omarchy-bootpick pending",
     "omarchy-launch-floating-terminal-with-presentation 'omarchy-bootpick cancel'"),
]

def line(key, icon, label, title, aliases, when, action):
    obj = {"icon": icon, "label": label}
    if title:
        obj["title"] = title
    if aliases:
        obj["aliases"] = aliases
    if when:
        obj["when"] = when
    if action:
        obj["action"] = action
    return '  %s: %s,' % (json.dumps(key), json.dumps(obj, ensure_ascii=False))

block = "\n".join(
    ["  " + START + " — managed by omarchy-bootpick/install.sh"]
    + [line(*r) for r in rows]
    + ["  " + END]
)

text = menu_path.read_text(encoding="utf-8") if menu_path.exists() else "{\n}\n"

# drop any previous managed block
out, skip = [], False
for ln in text.splitlines():
    if START in ln:
        skip = True
        continue
    if END in ln:
        skip = False
        continue
    if not skip:
        out.append(ln)
text = "\n".join(out).rstrip()

idx = text.rfind("}")
if idx == -1:
    sys.exit("menu file has no closing brace; refusing to edit")
new = text[:idx].rstrip() + "\n\n" + block + "\n" + text[idx:].strip() + "\n"

# --- validate: strip JSONC comments (string-aware), drop trailing commas, parse
def strip_jsonc(s):
    o, i, n, instr = [], 0, len(s), False
    while i < n:
        c = s[i]
        if instr:
            o.append(c)
            if c == "\\" and i + 1 < n:
                o.append(s[i + 1]); i += 2; continue
            if c == '"':
                instr = False
            i += 1; continue
        if c == '"':
            instr = True; o.append(c); i += 1; continue
        if c == "/" and i + 1 < n and s[i + 1] == "/":
            while i < n and s[i] != "\n":
                i += 1
            continue
        if c == "/" and i + 1 < n and s[i + 1] == "*":
            i += 2
            while i + 1 < n and not (s[i] == "*" and s[i + 1] == "/"):
                i += 1
            i += 2; continue
        o.append(c); i += 1
    return "".join(o)

try:
    json.loads(re.sub(r",(\s*[}\]])", r"\1", strip_jsonc(new)))
except Exception as e:
    sys.exit("generated menu file would be invalid JSONC (%s); no changes made" % e)

# keep at most 5 old backups around, whether or not we write this time
stale = sorted(menu_path.parent.glob(menu_path.name + ".bak.*"))[:-5]
for f in stale:
    f.unlink()

if menu_path.exists() and menu_path.read_text(encoding="utf-8") == new:
    print("· menu    already up to date")
    sys.exit(0)

menu_path.parent.mkdir(parents=True, exist_ok=True)
if menu_path.exists():
    bak = menu_path.with_name(menu_path.name + ".bak.%d" % int(time.time()))
    bak.write_text(menu_path.read_text(encoding="utf-8"), encoding="utf-8")
    print("✓ backup  %s" % bak)
menu_path.write_text(new, encoding="utf-8")
print("✓ menu    %s" % menu_path)
PY

if command -v omarchy-menu >/dev/null 2>&1; then
  omarchy menu refresh >/dev/null 2>&1 || true
  echo "✓ menu refreshed"
fi

cat <<'EOF'

Done. In the Omarchy menu, under System › Reboot Into…:
  • UEFI              → UEFI/BIOS setup screen (no password)
  • Bootloader        → the Limine menu (no password)
  • Another Device…   → pick a target, then reboot (asks for sudo)
  • Cancel Override   → shows only while an override is armed

CLI:  omarchy-bootpick list   (see what's detected, changes nothing)
EOF
