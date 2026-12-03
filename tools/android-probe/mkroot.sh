#!/system/bin/sh
# Decision 1103. Runs ON the Android device (emulator, as root): builds a
# chroot, /data/local/tmp/hostroot, that has the device's system, apex, dev,
# proc and sys mounts and an empty directory tree for the host's checkout
# path. The test binaries find their fixtures with #filePath, an absolute
# host path (/Users/... on a Mac, /home/runner/... on CI), which Android's
# read-only root cannot hold; inside the chroot it can.
#
# usage: mkroot.sh HOST_CHECKOUT_PATH
set -e
host="${1:?usage: mkroot.sh HOST_CHECKOUT_PATH}"
R=/data/local/tmp/hostroot
mkdir -p "$R$host" "$R/data/local/tmp"
# Toybox mount has no --rbind, so the top directories are bound first (on a
# system-as-root image /system is a plain directory, not a mount), then every
# mount under them one by one (the apex packages are mounts of their own).
for d in system system_ext vendor product odm apex dev proc sys linkerconfig; do
  [ -d "/$d" ] || continue
  mkdir -p "$R/$d"
  grep -q " $R/$d " /proc/mounts || mount --bind "/$d" "$R/$d"
done
grep -E ' /(system|system_ext|vendor|product|odm|apex|dev|proc|sys|linkerconfig)(/| )' /proc/mounts \
  | awk '{print $2}' | sort -u | while read -r m; do
  mkdir -p "$R$m" 2>/dev/null || true
  grep -q " $R$m " /proc/mounts || mount --bind "$m" "$R$m" 2>/dev/null || true
done
grep -q " $R/data/local/tmp " /proc/mounts || mount --bind /data/local/tmp "$R/data/local/tmp"
for l in bin etc; do [ -e "$R/$l" ] || ln -s "/system/$l" "$R/$l"; done
echo "hostroot ready: $R$host"
