# NoSleep

A tiny macOS menu bar app that turns system sleep off and on by running
`pmset -a disablesleep 1` or `0` as root.

- **Filled cup:** sleep is disabled
- **Moon:** sleep is allowed
- **⌘⇧S** toggles it from any app, or use the menu

## Before you use it

- **Heat and battery:** with sleep disabled, a MacBook can keep running with the
  lid closed. Don't put it in a bag like that.
- **Locking:** closing the lid may not lock the Mac. Lock it yourself with ⌃⌘Q.
- **The setting outlives the app:** quitting NoSleep doesn't turn sleep back on.
- **⌘⇧S is Save As in many apps.** NoSleep takes it over while running. To change
  it, edit `RegisterEventHotKey` and `toggleItem` in `main.swift`.
- **It launches at login by default.** Untick **Launch at Login** in the menu to
  stop that.

## Install

Requires macOS 13 or later and the Xcode Command Line Tools
(`xcode-select --install`). Developed on macOS 27 on Apple silicon; other
versions are untested.

```sh
git clone https://github.com/ivenger/nosleep.git
cd nosleep
./build.sh
open /Applications/NoSleep.app
```

`build.sh` asks for an admin password to install the app in `/Applications`,
owned by root, replacing any existing `NoSleep.app` there. Quit NoSleep before
rebuilding.

## Passwords and sudo

By default macOS asks for an admin password on each toggle. The optional
**Stop Asking for Password…** menu item adds `/etc/sudoers.d/nosleep`, which lets
your user run exactly these two commands without a password:

```
/usr/bin/pmset -a disablesleep 0
/usr/bin/pmset -a disablesleep 1
```

Any program running as you can then toggle sleep too. The rule stays until you
remove it, even if you delete the app.

## Uninstall

Untick **Launch at Login**, quit the app, then:

```sh
sudo pmset -a disablesleep 0
sudo rm -f /etc/sudoers.d/nosleep
sudo rm -rf /Applications/NoSleep.app
```

## License

[MIT](LICENSE)
