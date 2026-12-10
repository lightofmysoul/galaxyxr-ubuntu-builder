#!/bin/bash
# Build an Ubuntu image for the Galaxy XR: one ext4 filesystem, kept as a
# file on Android's /data.
#
# usage: build-ubuntu.sh [name] [size]
#
# The result is <name>.tar.xz, an archive of the directory <name>:
#   <image>.img  the image, 4G by default
#   xrboot/      the kernel, a UKI, and its boot entry, laid out as on the
#                headset's XRBOOT partition
# ROOTIMG is the image's place on the headset: it names the image, and the
# entry boots it from there. <name> is the image's name without .img by default.
# The names under xrboot/ start with the entry token, ubuntu-<start of the
# filesystem UUID>, so images that share an XRBOOT keep their kernels apart.
#
# Steps:
#   1. create the directory and the image, format it
#   2. mount it, a temporary XRBOOT and tmpfs for apt and dracut, write the hostname, the kernel options and the entry token
#   3. install a minimal Ubuntu, the Galaxy XR kernel and the rest with mmdebstrap
#   4. check the boot entry, copy it and the kernel from the temporary XRBOOT
#   5. set the locale, add the hostname to /etc/hosts
#   6. enable ssh at boot, disable networkd: NetworkManager runs the network
#   7. create the user
#   8. allow the user passwordless sudo
#   9. write fstab
#  10. remove ssh host keys, generate them on any boot that lacks them
#  11. unmount
#  12. add the image's place on the headset to the boot entry
#  13. pack the archive
#
# Any failure stops the script. Nothing is repaired or worked around.

set -euo pipefail
trap 'echo "FAILED (line $LINENO): $BASH_COMMAND" >&2' ERR

MP=/mnt/ubuntu-galaxyxr
SUITE=stonking
RELEASE=26.10
SOURCES=$(dirname "$(readlink -f "$0")")/sources
PACKAGES=(
    systemd-sysv udev dbus systemd-resolved systemd-timesyncd openssh-server sudo
    iproute2 iputils-ping procps less vim-tiny ca-certificates netbase bash-completion
    network-manager network-manager-tui wpasupplicant wireless-regdb
    linux-image-galaxyxr galaxyxr-usb-gadget-ncm
)
HOST_NAME=gxr
USERNAME=lightofmysoul
PASSWORD=lightofmysoul

# the image's place on the headset: it names the image, the boot entry boots it from there
ROOTIMG=/data/local/tmp/ubuntu-galaxyxr-$RELEASE-$(date +%Y%m%d).img

[ "$(id -u)" -eq 0 ] || exec sudo -- "$0" "$@"
# the mounts would otherwise leak into running services' mount namespaces and pin the loop device
[ -n "${BUILD_UNSHARED:-}" ] ||
    exec env BUILD_UNSHARED=1 unshare --mount --propagation private -- "$0" "$@"

OUT=${1:-$(basename "$ROOTIMG" .img)}
SIZE=${2:-4G}
IMAGE=$OUT/$(basename "$ROOTIMG")
ARCHIVE=$OUT.tar.xz

step() { echo; echo "=== $*"; }
die()  { echo "ERROR: $*" >&2; exit 1; }

chroot_run() {
    chroot "$MP" /usr/bin/env -i PATH=/usr/sbin:/usr/bin LC_ALL=C.UTF-8 "$@"
}

# --- checks -------------------------------------------------------------------
for tool in mmdebstrap mkfs.ext4 mkfs.vfat blkid xz; do
    command -v "$tool" >/dev/null || die "$tool not found"
done
for f in "$OUT" "$ARCHIVE"; do
    [ ! -e "$f" ] || die "$f already exists"
done
[ -f "$SOURCES/ubuntu.sources" ] || die "$SOURCES/ubuntu.sources not found"
[ -f "$SOURCES/gxr.sources" ] || die "$SOURCES/gxr.sources not found"
mkdir -p "$MP"
if mountpoint -q "$MP"; then die "$MP is already a mount point"; fi
[ -z "$(ls -A "$MP")" ] || die "$MP is not empty"

# --- 1. image -----------------------------------------------------------------
step "1. create $IMAGE ($SIZE), format it as ext4"
mkdir "$OUT"
truncate -s "$SIZE" "$IMAGE"
mkfs.ext4 -F "$IMAGE"
root_uuid=$(blkid -p -s UUID -o value "$IMAGE")
[ -n "$root_uuid" ] || die "no filesystem UUID in $IMAGE"
entry_token=ubuntu-${root_uuid%%-*}

# --- 2. mount and kernel options ----------------------------------------------
step "2. mount $IMAGE on $MP and a temporary XRBOOT on $MP/boot/xrboot, hostname $HOST_NAME, root=UUID=$root_uuid, entry token $entry_token"
mount -o loop "$IMAGE" "$MP"
# apt's downloads, lists and caches and dracut's work dir stay out of the image;
# it keeps the empty directories
mkdir -p "$MP/var/cache/apt/archives" "$MP/var/lib/apt/lists"
install -d -m 1777 "$MP/var/tmp"
for m in var/cache/apt var/lib/apt/lists var/tmp; do
    mount -t tmpfs tmpfs "$MP/$m"
done
# the kernel's hooks put it on XRBOOT, a FAT filesystem on /boot/xrboot. The headset's
# is out of reach here: a temporary one stands in, step 4 copies the kernel and its entry from it
mkdir -p "$MP/boot/xrboot" "$MP/etc/kernel"
truncate -s 128M "$MP/var/tmp/xrboot"
mkfs.vfat "$MP/var/tmp/xrboot"
mount -o loop "$MP/var/tmp/xrboot" "$MP/boot/xrboot"
# dracut copies it into the initramfs
echo "$HOST_NAME" > "$MP/etc/hostname"
# kernel-install reads the rest when mmdebstrap installs the kernel
echo "root=UUID=$root_uuid" > "$MP/etc/kernel/cmdline"
echo "$entry_token" > "$MP/etc/kernel/entry-token"

# --- 3. mmdebstrap ------------------------------------------------------------
step "3. install Ubuntu $SUITE: ${PACKAGES[*]}"
LC_ALL=C.UTF-8 mmdebstrap --verbose --mode=root --variant=minbase --skip=check/empty --include="${PACKAGES[*]}" \
    "$SUITE" "$MP" "$SOURCES/ubuntu.sources" "$SOURCES/gxr.sources"
umount "$MP/var/cache/apt" "$MP/var/lib/apt/lists"
mount -t proc proc "$MP/proc"

# --- 4. boot entry ------------------------------------------------------------
step "4. check the boot entry, copy it and the kernel to $OUT/xrboot"
xrboot=$MP/boot/xrboot
entries=("$xrboot/loader/entries/$entry_token"-*.conf)
ukis=("$xrboot/$entry_token"/*/uki.efi)
[ ${#entries[@]} -eq 1 ] && [ -f "${entries[0]}" ] || die "need one $entry_token-*.conf entry on XRBOOT"
[ ${#ukis[@]} -eq 1 ] && [ -f "${ukis[0]}" ] || die "need one $entry_token/*/uki.efi on XRBOOT"
grep -qF "root=UUID=$root_uuid" "${entries[0]}" || die "${entries[0]} does not boot UUID=$root_uuid"
entry=$OUT/xrboot/${entries[0]#"$xrboot/"}
install -D -m 644 "${ukis[0]}" "$OUT/xrboot/${ukis[0]#"$xrboot/"}"
install -D -m 644 "${entries[0]}" "$entry"
umount "$MP/boot/xrboot" "$MP/var/tmp"

# --- 5. locale and hosts ------------------------------------------------------
step "5. locale C.UTF-8, $HOST_NAME in /etc/hosts"
echo LANG=C.UTF-8 > "$MP/etc/default/locale"
printf '127.0.1.1\t%s\n' "$HOST_NAME" >> "$MP/etc/hosts"

# --- 6. services --------------------------------------------------------------
step "6. enable ssh at boot, disable networkd"
# ssh is socket-activated; sshd-keygen.service creates host keys on first start
chroot_run systemctl enable ssh.socket
chroot_run systemctl disable systemd-networkd.service
chroot_run systemctl is-enabled NetworkManager.service
# the kernel has no audit support
printf '[logging]\naudit=false\n' > "$MP/etc/NetworkManager/conf.d/no-audit.conf"

# --- 7. user ------------------------------------------------------------------
step "7. create user $USERNAME"
# useradd prints nothing on success. It can return 0 after a failed
# /etc/skel copy, so any output counts as failure.
err=$(chroot_run useradd -m -s /bin/bash -G sudo "$USERNAME" 2>&1) || die "useradd: $err"
[ -z "$err" ] || die "useradd: $err"
chroot_run chpasswd <<<"$USERNAME:$PASSWORD"
chroot_run id "$USERNAME"

# --- 8. sudo ------------------------------------------------------------------
step "8. passwordless sudo for $USERNAME"
install -m 0440 -o root -g root /dev/stdin "$MP/etc/sudoers.d/$USERNAME" \
    <<<"$USERNAME ALL=(ALL) NOPASSWD: ALL"
chroot_run visudo -cf "/etc/sudoers.d/$USERNAME"

# --- 9. fstab -----------------------------------------------------------------
step "9. write fstab"
printf 'UUID=%s\t/\text4\terrors=remount-ro\t0 1\n' "$root_uuid" > "$MP/etc/fstab"
cat "$MP/etc/fstab"

# --- 10. cleanup --------------------------------------------------------------
step "10. remove ssh host keys, generate them on any boot that lacks them"
rm -f "$MP"/etc/ssh/ssh_host_*
# not only on the first boot: a forced power-off loses keys that were not yet written
mkdir -p "$MP/etc/systemd/system/sshd-keygen.service.d"
printf '[Unit]\nConditionFirstBoot=\nConditionPathExists=!/etc/ssh/ssh_host_ed25519_key\n' \
    > "$MP/etc/systemd/system/sshd-keygen.service.d/missing-keys.conf"

# --- 11. unmount --------------------------------------------------------------
step "11. unmount"
df -h "$MP"
umount "$MP/proc" "$MP"

# --- 12. image path -----------------------------------------------------------
step "12. add $ROOTIMG to the boot entry"
# before root=: the place the kernel's hooks give it on the headset, so they regenerate the same entry
sed -i "/^options *root=UUID=$root_uuid/i options    rd.galaxyxr.rootimg=$ROOTIMG" "$entry"
grep -qxF "options    rd.galaxyxr.rootimg=$ROOTIMG" "$entry" || die "$entry does not boot $ROOTIMG"
cat "$entry"

# --- 13. pack -----------------------------------------------------------------
step "13. pack $OUT into $ARCHIVE"
dir=$(basename "$OUT")
tar -C "$(dirname "$OUT")" -cf - "$dir/xrboot" "$dir/$(basename "$IMAGE")" | xz -T0 > "$ARCHIVE"
find "$OUT" -type f -exec ls -l {} +
ls -l "$ARCHIVE"

step "done"
