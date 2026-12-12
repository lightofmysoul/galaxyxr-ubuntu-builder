# galaxyxr-ubuntu-builder

Builds Ubuntu images for the Samsung Galaxy XR. To boot them, the headset
needs [XrBoot](https://github.com/lightofmysoul/custom_toolsfv_drivers/blob/master/docs/XrBoot.md).

- [Ubuntu image](#ubuntu-image): lives on the Android filesystem
- [Rescue image](#rescue-image): boots from a USB stick

Ready-made images are on the
[releases page](https://github.com/lightofmysoul/galaxyxr-ubuntu-builder/releases).

## Ubuntu image

A minimal Ubuntu 26.10 ext4 image that lives on the Android filesystem.

Download and unpack:

```
tar -xf ubuntu-galaxyxr-26.10-*.tar.xz
cd ubuntu-galaxyxr-26.10-*/
```

Copy the image and the `XRBOOT` directory to the headset:

```
adb push ubuntu-galaxyxr-26.10-*.img XRBOOT /data/local/tmp/
```

The files in the `XRBOOT` directory should be copied to the `XRBOOT`
partition (this requires a root console):

```
mkdir /mnt/xrboot
mount $(blkid -t LABEL=XRBOOT -o device) /mnt/xrboot
cp -r /data/local/tmp/XRBOOT/* /mnt/xrboot/
umount /mnt/xrboot
```

NOTE: You can change the `rd.galaxyxr.rootimg` parameter in
`loader/entries/*.conf` if you copy the image somewhere else.

Reboot the headset. It will be available via USB at `10.66.0.2`.
The username and the password are both `lightofmysoul`:

```
sudo ip addr add 10.66.0.1/24 dev <interface>
ssh lightofmysoul@10.66.0.2
```

## Rescue image

A minimal Ubuntu 26.10 that boots from a USB stick and gives you a shell
on the headset over Wi-Fi.

Write the image to a USB stick of 1 GB or more. Everything on the stick
will be lost:

```
xzcat ubuntu-galaxyxr-rescue-*.img.xz | sudo dd of=/dev/sdX bs=4M conv=fsync
```

Plug the stick into the headset and reboot. While the stick is plugged
in, XrBoot boots from it instead of the internal storage.

Once it is up, the headset creates a Wi-Fi network named `lightofmysoul`.
Join it and log in over SSH. The Wi-Fi password, the user name and the
user's password are all `lightofmysoul`:

```
ssh lightofmysoul@192.168.50.1
```

`sudo` does not ask for a password. To get the headset online, connect
it to your own Wi-Fi with `sudo nmtui`.

`nmtui` shows two Wi-Fi interfaces. Use `wlan0` only: connecting with
`ap0` would shut down the `lightofmysoul` network.

## Building

On an arm64 machine running Ubuntu:

```
sudo apt install mmdebstrap f2fs-tools dosfstools
./build-ubuntu.sh
./build-ubuntu-usb-rescue.sh
```
