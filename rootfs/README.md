# initramfs rootfs

- `init` — PID 1 script: mounts proc/sys/devtmpfs, prints a banner, drops to a shell.
- busybox must be a **static ARM (EABI5)** build. Build it with:

```sh
# in a debian container with build-essential + gcc-arm-linux-gnueabihf
wget https://busybox.net/downloads/busybox-1.36.1.tar.bz2
tar xf busybox-1.36.1.tar.bz2 && cd busybox-1.36.1
make defconfig
sed -i 's/# CONFIG_STATIC is not set/CONFIG_STATIC=y/;s/CONFIG_TC=y/# CONFIG_TC is not set/' .config
make ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf- oldconfig
make ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf- -j"$(nproc)"
```

Then build the cpio with `scripts/make-initramfs.sh`.
