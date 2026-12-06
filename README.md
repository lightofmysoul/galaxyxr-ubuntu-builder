# galaxyxr-ubuntu-builder

Builds a minimal Ubuntu 26.10 rescue image for the Samsung Galaxy XR.
Write it to a USB stick and the headset boots from it; internal storage
stays untouched.

## Requirements

- [XrBoot](https://gitlab.freedesktop.org/lightofmysoul/custom_toolsfv_drivers/-/blob/master/docs/XrBoot.md)
  installed on the headset
- a USB stick of 1 GB or more

## Install

Write the latest release to the stick (`/dev/sdX`, everything on it is
erased):

```
curl -s https://api.github.com/repos/rustedsword/galaxyxr-ubuntu-builder/releases/latest |
    grep -o 'https://[^"]*\.img\.xz' | xargs curl -sL | xzcat |
    sudo dd of=/dev/sdX bs=4M conv=fsync status=progress
```

Or download the image from
[Releases](https://github.com/rustedsword/galaxyxr-ubuntu-builder/releases/latest)
first. There is no need to unpack it:

```
xzcat ubuntu-galaxyxr-rescue-*.img.xz | sudo dd of=/dev/sdX bs=4M conv=fsync status=progress
```

Plug the stick into the headset and reboot. XrBoot prefers the `XRBOOT`
partition of a USB drive to the internal one.

## Usage

The headset starts a Wi-Fi access point. Connect to it and log in:

```
ssh lightofmysoul@192.168.50.1
```

| | |
|---|---|
| Wi-Fi network | `lightofmysoul` |
| Wi-Fi password | `lightofmysoul` |
| Address | `192.168.50.1` |
| User | `lightofmysoul` |
| Password | `lightofmysoul` |

`sudo` asks for no password. `wlan0` is free to join another network
with `nmtui`.

These credentials are public: anyone in Wi-Fi range can log in.

## Build

On an arm64 Ubuntu host:

```
sudo apt install mmdebstrap f2fs-tools dosfstools
./build-ubuntu-usb-rescue.sh
```

This writes `ubuntu-galaxyxr-rescue-26.10-<date>.img` and its `.xz` to
the current directory. The kernel comes from the
[gxr PPA](https://launchpad.net/~lightofmysoul/+archive/ubuntu/gxr).

CI builds the image on every push. Pushing a tag also publishes it as
a release:

```
tag=26.10-$(date -u +%Y%m%d)
git tag $tag && git push origin $tag
```
