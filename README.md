# Update Mikrotik RouterOS

This repository contains scripts to update RouterOS and RouterBOOT firmware on MikroTik devices over SSH.

## Usage

Updating the system (RouterOS):

```bash
./update-router-os.sh                                   # check + download
./update-router-os.sh --host 192.168.88.1 --key ~/.ssh/mikrotik
./update-router-os.sh --reboot                          # download, then reboot
```

Updating the firmware:

```bash
./update-routerboard.sh                                 # stage firmware
./update-routerboard.sh --reboot                        # stage, then reboot
```

## Options

| Option | Default | Meaning |
| --- | --- | --- |
| `--host HOST` | `192.168.0.1` | router address |
| `--user USER` | `admin` | SSH user |
| `--port PORT` | `22` | SSH port |
| `--key FILE` | ssh agent / `~/.ssh` | SSH private key |
| `--reboot` | off | reboot after downloading, and wait for the router to come back |
| `-h, --help` | | show help |

Only minor updates are downloaded: if the offered version has a different major
number than the installed one (e.g. 7.x -> 8.x), the script stops and asks you
to upgrade manually.

## Router user

The script logs in as `admin` by default. That works out of the box, but
`admin` has full rights. For regular use, create a dedicated group and pass
`--user my_user`:

```routeros
/user group add name=updater policy=ssh,read,write,policy,reboot
/user add name=my_user group=updater
/user ssh-keys import public-key-file=my_user.pub user=my_user
/user set my_user address=192.168.0.0/24
```

Why each policy:

| Policy | Needed for |
| --- | --- |
| `ssh` | logging in over SSH |
| `read` | `/system resource print`, `/system package update print` |
| `write` | `check-for-updates`, `download` (`write` does not imply `read`) |
| `policy` | `/system package update` requires it — see caveat below |
| `reboot` | `/system reboot` |

## Reboot

`reboot-router.sh` is dedicated script that just reboots the device: connect, `/system reboot`, exit. It
does not wait for the router to come back.

```bash
./reboot-router.sh
./reboot-router.sh --host 192.168.88.1 --key ~/.ssh/mikrotik
```

Takes the same `--host`, `--user`, `--port` and `--key` options. `--reboot` is
accepted so the same argument list works for all three scripts, but it has no
effect here.
