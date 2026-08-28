#!/bin/bash
# Remove omarchy-bootpick: unlink the CLI and strip its rows from the menu.
set -euo pipefail

bin_dst="$HOME/.local/bin/omarchy-bootpick"
menu="$HOME/.config/omarchy/extensions/omarchy-menu.jsonc"

if [[ -L $bin_dst ]]; then
  rm -f "$bin_dst"
  echo "✓ removed $bin_dst"
fi

if [[ -f $menu ]]; then
  python3 - "$menu" <<'PY'
import pathlib, re, sys, time
p = pathlib.Path(sys.argv[1])
START, END = "// >>> omarchy-bootpick", "// <<< omarchy-bootpick"
text = p.read_text(encoding="utf-8")
out, skip = [], False
for ln in text.splitlines():
    if START in ln: skip = True; continue
    if END in ln:   skip = False; continue
    if not skip:    out.append(ln)
new = "\n".join(out)
new = re.sub(r"\n[ \t]*\n(\s*})\s*$", r"\n\1\n", new)  # drop the blank line we inserted
if not new.endswith("\n"):
    new += "\n"
if new != text:
    p.with_name(p.name + ".bak.%d" % int(time.time())).write_text(text, encoding="utf-8")
    p.write_text(new, encoding="utf-8")
    print("✓ menu rows removed from", p)
else:
    print("  no omarchy-bootpick rows in", p)
PY
fi

command -v omarchy-menu >/dev/null 2>&1 && omarchy menu refresh >/dev/null 2>&1 || true

echo
echo "Note: any one-shot boot override you armed is cleared automatically after"
echo "the next boot. To clear one now:  sudo efibootmgr --delete-bootnext"
