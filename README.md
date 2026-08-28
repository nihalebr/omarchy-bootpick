# Reboot Into — for Omarchy

A bar button that reboots straight into the **UEFI firmware setup**, the
**bootloader menu**, or a **drive you pick from a list**.

Everything it does is *one-shot*: it only changes the **next** boot, then the
firmware forgets it. Your normal boot order is never touched.

![The Reboot Into popup](docs/popup.png)

## What it does

A microchip icon sits in the bar. Click it (or bind a key — see below) and a
small popup opens:

| Row | What it does | Password? |
|-----|--------------|-----------|
| **UEFI** | Sets the one-shot "boot to firmware setup" flag and restarts — you land in the UEFI/BIOS setup screen. | none |
| **Bootloader** | Sets the one-shot "show the menu" flag and restarts — you land in the bootloader (Limine) menu, where Windows and Btrfs snapshots live. | none |
| **Another Device…** | Opens a picker of every UEFI boot entry (Windows, Limine, previously-seen USB sticks) plus any bootable removable drive plugged in right now. Pick one → it sets `BootNext` → restarts. | `sudo efibootmgr`, prompted in a floating terminal |
| **Cancel Override** | Clears a `BootNext` you armed but haven't used yet. Only appears while one is armed. | `sudo efibootmgr` |

**UEFI** and **Bootloader** restart immediately, so they ask you to confirm
first:

![The confirm step](docs/confirm.png)

**Another Device…** opens the boot-target picker — every registered UEFI entry
plus any bootable removable drive plugged in right now:

![The device picker](docs/device-picker.png)

**Keyboard:** `↑`/`↓` move, `Enter` activates, `1` / `2` / `3` jump to a row,
`c` cancels a pending override, `Esc` backs out or closes.

## How each path works

**UEFI setup / bootloader menu.** These go through `logind`
(`SetRebootToFirmwareSetup`, `SetRebootToBootLoaderMenu`). systemd's polkit
policy grants both to the *active* graphical session with no authentication, so
there is no password prompt and the plugin never writes an EFI variable
itself. The restart is handed to `omarchy-system-reboot`, so windows close
cleanly and you get the usual OSD.

The bootloader-menu wait defaults to **10 seconds** — the menu shows and still
boots if you don't touch it. Change it in the widget's settings (Setup →
Plugins → Reboot Into), or pass `0` to ask for an indefinite wait (honored by
bootloaders that read `0` that way; some read it as "no menu", which is why the
default is 10).

**Device picker.** The list is the union of:

1. **Registered UEFI entries** from `efibootmgr`, each tagged *ready* or *not
   connected* by matching the entry's GPT PARTUUID against attached disks — an
   entry can linger after its USB stick is unplugged.
2. **Attached removable drives with no entry yet** — a freshly-inserted USB
   the firmware hasn't registered, detected from `lsblk`.

Picking a registered entry sets `efibootmgr --bootnext <NNNN>` and restarts.
Picking an unregistered drive is **best-effort**: there's no entry to point
`BootNext` at, so it aims at the firmware's generic *"Removable Device"* entry
if one exists. Some firmware ignores that — if the next boot lands in your
normal OS, use **UEFI** and choose the drive from the firmware's own boot menu.
(Creating a real EFI entry for the stick with `efibootmgr --create` is
deliberately not done — Omarchy's own `omarchy-setup-direct-boot` refuses it on
American Megatrends firmware for the same reason.)

Everything the picker and `Cancel Override` do runs `sudo efibootmgr` inside an
Omarchy floating terminal, so you get one password prompt (matching
`omarchy-setup-direct-boot`). Turn on Omarchy's passwordless sudo, or add a
narrowly-scoped `sudoers` rule for `efibootmgr`, if you'd rather skip it.

## Install

The Omarchy shell loads plugins from `~/.config/omarchy/plugins/<id>/`.

```bash
omarchy plugin add https://github.com/nihalebr/omarchy-bootpick.git --yes
omarchy plugin enable nihalebr.bootpick --section right
```

`omarchy plugin add` clones the repo, validates the manifest, and lands the
plugin **disabled** so you can read the code first (`--enable` skips that
review step). `omarchy plugin enable` turns it on and drops the icon into the
right-hand section of the bar. Nothing runs an install script — it's a plain
git checkout, updated with `omarchy plugin update nihalebr.bootpick`.

Manual install works too:

```bash
git clone https://github.com/nihalebr/omarchy-bootpick.git ~/src/omarchy-bootpick
ln -s ~/src/omarchy-bootpick ~/.config/omarchy/plugins/nihalebr.bootpick
omarchy restart shell
omarchy plugin enable nihalebr.bootpick --section right
```

Move the icon like any widget with `omarchy bar move nihalebr.bootpick`.

### Summon it with a keybind

The popup also toggles over IPC, so you can bind a key in
`~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + CTRL + B", "Reboot Into", "omarchy-shell nihalebr.bootpick.ui toggle")
```

## Remove

```bash
omarchy plugin disable nihalebr.bootpick
omarchy plugin remove nihalebr.bootpick --yes
```

(or delete `~/.config/omarchy/plugins/nihalebr.bootpick` and
`omarchy restart shell`). The plugin creates no state files and no config
outside the bar layout.

### Migrating from the pre-plugin version

Older versions of this project were a menu extension: an `install.sh` that
added `system.*` rows to `~/.config/omarchy/extensions/omarchy-menu.jsonc`. If
you ran that, delete the managed block (everything between the
`// >>> omarchy-bootpick` and `// <<< omarchy-bootpick` markers) from that file
and run `omarchy menu refresh`. Also remove `~/.local/bin/omarchy-bootpick` if
the old installer linked it there.

## The CLI

`bin/omarchy-bootpick` is the engine the plugin shells out to, and it works on
its own. Symlink it onto `PATH` if you want it:

```bash
ln -s ~/.config/omarchy/plugins/nihalebr.bootpick/bin/omarchy-bootpick ~/.local/bin/
```

```
omarchy-bootpick firmware       # restart into the UEFI setup
omarchy-bootpick menu [secs]    # restart into the bootloader menu
omarchy-bootpick device         # the picker (opens a floating terminal)
omarchy-bootpick cancel         # clear a pending BootNext
omarchy-bootpick pending        # exit 0 if a BootNext is armed
omarchy-bootpick list           # print the boot-target table; changes nothing
```

## Dependencies

All present on a stock Omarchy install:

- **Omarchy shell** (Quickshell) — hosts the plugin; `omarchy-menu-select`,
  `omarchy-launch-floating-terminal-with-presentation`, `omarchy-system-reboot`,
  `omarchy-notification-send`
- **`efibootmgr`** — reads/sets boot entries (the `device` and `cancel` paths)
- **`gum`** — the confirmation prompts inside the floating terminal
- **`busctl`** (systemd) — the logind calls for firmware setup / bootloader menu
- **`lsblk`** (util-linux) — drive detection
- A **UEFI** boot. Without one, only **Bootloader** is offered.
- **`bash`**

It never touches `/etc`, `/usr`, sudoers, or polkit.

## Limitations

- `BootNext` to a not-connected entry, or to a generic removable target, is
  only as reliable as your firmware. Named entries on connected disks (Windows,
  Limine) are solid.
- Presence detection matches **GPT** PARTUUIDs. MBR / El-Torito entries show
  without a ready / not-connected tag.
- Tested on Omarchy 4.x (Quattro), Limine, systemd 261.

## License

MIT © Ebrahim Nihal. See [LICENSE](LICENSE).
