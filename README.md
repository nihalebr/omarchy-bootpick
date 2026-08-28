# omarchy-bootpick

Reboot straight into the **UEFI firmware setup**, the **bootloader menu**, or a
**drive you pick from a list** — all from the Omarchy menu, under
*System › Reboot Into…*.

Everything it does is *one-shot*: it only changes the **next** boot, then the
firmware forgets it. Nothing about your normal boot order is touched.

## Menu rows

All four live under **System › Reboot Into…** (one submenu row — Omarchy's
menu card only fits ~16 characters, so the parent carries the "reboot into"
context and each child label stays short).

| Row | What it does | Privilege |
|-----|--------------|-----------|
| **UEFI** | Sets the "boot to firmware setup" flag and reboots. Lands you in the UEFI/BIOS setup screen. | none — logind lets the active session ask for this |
| **Bootloader** | Sets the one-shot "show the menu" flag and reboots. Lands you in the Limine menu (where Windows and Btrfs snapshots live). | none |
| **Another Device…** | Shows a picker of every UEFI boot entry (Windows, Limine, previously-seen USB sticks…) plus any bootable removable drive plugged in right now. Pick one → it sets `BootNext` → reboots. | `sudo efibootmgr` (prompts in a floating terminal) |
| **Cancel Override** | Clears a `BootNext` you armed but haven't used yet. Only shows while one is armed. | `sudo efibootmgr` |

## Install

```bash
git clone https://github.com/nihalebr/omarchy-bootpick.git ~/Work/omarchy-bootpick
~/Work/omarchy-bootpick/install.sh
```

`install.sh`:

- symlinks `bin/omarchy-bootpick` into `~/.local/bin/`
- adds a `system.bootpick` submenu (four `system.bootpick.*` rows) to
  `~/.config/omarchy/extensions/omarchy-menu.jsonc` (timestamped backup first,
  and it validates the result before saving)
- runs `omarchy menu refresh`

It never touches `/etc`, `/usr`, sudoers, or polkit.

Re-run it after `git pull` to pick up menu changes. `./uninstall.sh` reverses
everything.

## CLI

```
omarchy-bootpick list        # show every detected target; changes nothing
omarchy-bootpick firmware    # reboot into firmware setup
omarchy-bootpick menu        # reboot into the bootloader menu
omarchy-bootpick device      # the picker (same as the menu row)
omarchy-bootpick cancel      # clear a pending BootNext
omarchy-bootpick pending     # exit 0 if a BootNext is armed (used by the menu)
```

`omarchy menu summon reboot-into` opens the submenu; `omarchy menu summon uefi`
(or `bios`, `bootloader`, `boot-menu`, `boot-device`) runs that action straight
away.

## How each piece works

**Firmware setup / bootloader menu.** These go through `logind`
(`SetRebootToFirmwareSetup`, `SetRebootToBootLoaderMenu`). systemd's polkit
policy grants both to the *active* graphical session with no authentication, so
there is no password prompt and we never write an EFI variable ourselves. The
reboot itself is handed to `omarchy-system-reboot`, so windows close cleanly
and you get the usual OSD.

The bootloader-menu timeout defaults to **10 seconds** — the menu shows and
still boots if you don't touch it. `BOOTPICK_MENU_TIMEOUT=0 omarchy-bootpick menu`
asks for an indefinite wait instead (honored by bootloaders that read `0` that
way; some read it as "no menu", which is why 10 is the default).

**Device picker.** The list is the union of:

1. **Registered UEFI entries** from `efibootmgr`, each tagged *ready* or *not
   connected* by matching the entry's GPT PARTUUID against attached disks. An
   entry can linger after its USB stick is unplugged — that's why the tag
   matters.
2. **Attached removable drives with no entry yet** — a freshly-inserted USB
   that the firmware hasn't registered. Detected from `lsblk` (removable +
   FAT/ESP partition).

Picking a registered entry sets `efibootmgr --bootnext <NNNN>` and reboots.

Picking an unregistered drive is **best-effort**: there is no entry to point
`BootNext` at, so it aims at the firmware's generic *"Removable Device"* entry
if one exists. **Some firmware ignores that** — this machine reports *American
Megatrends*, which is hit-or-miss. If the next boot lands in your normal OS,
use **Reboot Into… › UEFI** and choose the drive from the firmware's own boot
menu. (Creating a real EFI entry for the stick with `efibootmgr --create`
is deliberately not done — Omarchy's own `omarchy-setup-direct-boot` refuses it
on AMI firmware for the same reason.)

## Undoing a pick

`BootNext` is consumed by one boot and then gone. Before that boot you can
clear it from the menu (**Reboot Into… › Cancel Override**) or with
`sudo efibootmgr --delete-bootnext`.

## Optional: skip the password prompt

The picker runs `sudo efibootmgr` in a floating terminal, so you get one
password prompt (matching `omarchy-setup-direct-boot`). If you'd rather it be
one click, either turn on Omarchy's passwordless sudo
(*Menu → Setup → Security → Passwordless Sudo*), or add a narrowly-scoped rule:

```
# /etc/sudoers.d/omarchy-bootpick   (visudo -f)
<you> ALL=(root) NOPASSWD: /usr/bin/efibootmgr -n [0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f], /usr/bin/efibootmgr --bootnext [0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f], /usr/bin/efibootmgr -N, /usr/bin/efibootmgr --delete-bootnext
```

## Requirements

Omarchy (Quickshell menu + `omarchy-menu-select` + `omarchy-system-reboot`),
a UEFI boot, `efibootmgr`, `gum`, `python3`. All present on a stock Omarchy
install.

## Limitations

- `BootNext` to a non-connected entry, or to a generic removable target, is
  only as reliable as your firmware. Named entries on connected disks (Windows,
  Limine) are solid.
- Presence detection matches **GPT** PARTUUIDs. MBR/El-Torito entries show
  without a ready/not-connected tag.
- Not tested against every firmware. Tested target: Omarchy 4.x, Limine,
  systemd 261.

## License

MIT © Ebrahim Nihal
