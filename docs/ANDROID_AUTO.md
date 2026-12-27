# Android Auto (wired / AOAP) on the Leaf QY8 head unit

Status: the open-source head-unit stack builds and runs for the Leaf's armhf, and does the **entire**
Android Auto session with a real phone — everything except the video stream, which a modern phone
withholds from an uncertified head unit (see "The wall" below).

## Stack
- **aasdk** (openDsh fork) — the AA protocol SDK. Only patch needed for modern toolchains:
  drop the removed OpenSSL-3 `FIPS_mode_set` calls (bookworm/OpenSSL 3). The f1xpl original does **not**
  build on modern Boost (`io_context::strand::get_io_service` removed ≥1.70); use the openDsh fork.
- **openauto** (openDsh fork) — the head-unit app (`autoapp`, Qt5). Extra deps: `qtdeclarative5-dev`,
  `qtquickcontrols2-5-dev`, and `libh264bitstream` (built from source — not in Debian).
- Built in an `arm32v7/debian:bookworm` container (`--platform linux/arm/v7`), installed into a Debian
  armhf rootfs that boots on the emulator over USB mass storage. See `scripts/android-auto/`.

## What works (validated in qemu-clarion with a real Pixel 10 passed through)
Phone → tower USB → qemu `-device usb-host` → emulated EHCI → guest libusb → openauto:
1. **AOAP accessory switch** — openauto switches the phone `18d1:4ee7` → `18d1:2d01` (AA accessory mode)
2. **SSL handshake**, **service discovery**
3. Service channels opened: **audio (media/speech/system), media-status, input, sensor, navigation, video**
4. **Audio + video focus** granted, driving-status (unrestricted) + night-mode sent
5. **`VideoService start indication`** — the head unit is ready and asks the phone to project

## The wall: no video stream
After "start indication," the phone sends **zero video frames** (`QtVideoOutput::write()` never fires).
This is consistent across many clean sessions and is **not** an emulator artifact, an audio problem,
or a decode/GPU problem (software decode `gstreamer avdec_h264` + `linuxfb` render are both in place).
It is the modern **Android Auto head-unit certification** policy: recent Android completes the whole
session with an open-source/uncertified head unit but declines to stream video to it. This affects the
openauto/crankshaft stack on current Android **regardless of hardware** — so it would likely also not
project on the real unit with a modern phone.

### Options if AA video is required
- An **older Android device / AA version** (pre-tightening) for testing/use
- A **Google-certified** AA head-unit module instead of openauto
- Use the screen for **CarPlay** or a custom UI, with AA **audio** only

## Bug fixed upstream-style
aasdk's `USBHub` registered its hotplug callback with `LIBUSB_HOTPLUG_ENUMERATE`, so at startup it
`open()`s the same device the `ConnectedAccessoriesEnumerator` is concurrently switching. On emulated
usbfs that `open()` blocks, and because it runs on a serialized strand the whole hub deadlocks, so the
re-enumerated `2d01` accessory is never handled and the AA session never starts. Fix: drop the
`ENUMERATE` flag (hub reacts to the fresh accessory *arrival*; the enumerator handles the startup
device). Patch: `patches/aasdk/0001-usbhub-hotplug-deadlock-fix.patch`. Helps real hardware too.

## Emulator note
qemu `usb-host` doesn't cleanly propagate the AOAP re-enumeration (same connection, changed VID/PID):
the guest sees a `remove` but no `add`. Workaround during testing: QMP `device_del` + `device_add` to
force a clean re-present. On real hardware with a native USB controller this is a non-issue.
