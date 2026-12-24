# My Dotfiles

Hello Friend! You know how this works..

## Overview

If you want to install my dotfiles, just run this:

```sh
git clone https://github.com/mpratt/dotfiles.git ~/.dotfiles
cd ~/.dotfiles
make setup
```

This links (or copies) everything listed in `install/manifest` into your home directory.
Anything already in the way is backed up to `~/dotfiles_backup` first, and running it
again only touches what changed. Everything is configured and tweaked within `~/.dotfiles`.

The directories are self-explanatory: bash has the bash configuration files, nvim has my
Neovim setup, etc etc. To add a new file, put it in the repo and add a line to the manifest.

## Backups

`hoard` mirrors my important folders to `/mnt/backup`, and from there to the external drive.
Run it alone for a menu, or see `hoard --help`. Its daily timer for `/mnt/backup` is installed but off,
and the external drive is only copied on demand with `hoard external`. To turn the timer on:

```sh
systemctl --user enable --now hoard-local.timer
```

Home config is copied on demand with `hoard config`, in groups. Each file in `~/.config/hoard/groups/`
is a group, named after the file:

```
# ~/.config/hoard/groups/app
secret
.app
!.app/cache
```

A line is a path inside home and `!` leaves something out. With `secret` the group only reaches the
external drive encrypted, through `hoard secrets`, and no other group copies its files. The groups in
this repo are linked by `make setup`; files created only in `~/.config` stay private.

## Uninstall

To uninstall you can run:

```sh
cd ~/.dotfiles
make uninstall
```

There is another script used to configure my arch setup. (Yeah, ARCH BTW..)

```sh
cd ~/.dotfiles
make environment
```

It asks whether to install `env/arch_packages.essential.list` (what I actually use) or
`env/arch_packages.list` (everything I had explicitly installed), then installs the npm,
yarn, uv, gem and installer-script tools in `env/tools.list`.

Both short lists are generated from real usage on the current machine: when each program
last ran, the bash history and KDE's activity log.

```sh
package-usage essential > env/arch_packages.essential.list
package-usage tools > env/tools.list
package-usage report   # every package and tool, with its verdict and why
```

## Checks

```sh
make test   # setup/uninstall, bashrc and git helpers, against throwaway homes and repos
make lint   # shellcheck on every shell script (sudo pacman -S shellcheck)
```
