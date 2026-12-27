# Leaf QY8252NF — Linux head-unit project (PLAN, 2026-12-27)

Owner's own Nissan Leaf head unit (Clarion WinCE, Renesas R8A7778 "R-Car M1A", SGX540,
~256MB RAM, 64MB NAND + SD). Replace the OS with Linux. Legit personal interop/repair.

## SCOPE (LOCKED)
MUST HAVE: **Android Auto** (projection) + **360 / Around View Monitor (AVM)**.
OUT: radio/DAB, GPS, CarPlay. (Radio tuner has no Linux driver; GPS has no live source;
CarPlay needs Apple MFi — stays RU's lane.)
CURRENT DAILY DRIVER = **STOCK (G214)**: has 360/AVM + radio, NO AA/CarPlay, no watermark. That's
the motivation: stock lacks phone projection. The alternatives: **RU firmware** adds AA+CarPlay+360
but carries the navissan watermark (the licence-forge work — see licence-forge/CHECKPOINT_2026-12-27.md);
**Linux** = this project (AA + 360, no radio). The unit stays on stock while Linux is developed in the
emulator, so the car is never down (stock is also the recovery image).

## KEY FINDINGS THAT MAKE THIS COHERENT
- **AVM = "Case A"** (confirmed from ru_aui_G218_reconstructed.bin, CameraCC module): an EXTERNAL
  AVM/camera ECU produces the 360 bird's-eye composite; the head unit only DISPLAYS the incoming
  video (analog, `NTSC`/`VTR` input) + OVERLAYS guidelines/predict-lines (`DDPolyline`,
  `SetRearViewGuidLineType`) driven by steering-angle + back-signal + sonar read over the bus, and
  switches views via control messages (`SS_INTERRUPT_REDIRECT_AVM_CAMERA_REARVIEW_ON/OFF`,
  `AVM_CAMERA_AFFORDABLE`). NO in-head-unit 4-camera stitch/warp/homography. => 360 on Linux is
  tractable: V4L2 capture of the feed + guideline overlay + CAN control.
- **Hardware H.264 decoder present:** `H264DecoderFilter_VPU5HD.dll` => the SoC has a VPU5HD. AA
  video is physically possible; the gate is a Linux VPU5HD driver (single A9 CPU decode won't keep up).
- **Shared video infra:** AVM needs R-Car VIN capture (V4L2); AA needs VPU5HD decode. Both feed the
  same DU/display compositor. One video pipeline serves both must-haves.

## THE TWO GO/NO-GO GATES
1. **VPU5HD H.264 decode driver** (for AA). Hardware confirmed. Need the Renesas M1A VPU5 ("uvcs")
   driver / BSP, or reverse it. Research: meta-renesas / AGL / R-Car M1 (Bock-W) BSP multimedia.
2. **Analog video capture** (for AVM). Need: the video-decoder chip ID (likely ADV7180-class, has
   mainline V4L2) + R-Car **VIN** capture (mainline `rcar-vin`, strong on gen2; gen1/M1A thin — verify).
Both are driver-availability questions, answerable largely on the bench/emulator before touching the car.

## ARCHITECTURE
```
Stock bootloader (NAND blk0-2, UNTOUCHED)  --loads from SD-->  Linux (ARMv7, r8a7778 DT)
  early: simple-framebuffer handover (console on the dash, no UART)   [see bring-up]
  kernel: rcar_can, rcar-vin+ADV7180 (AVM capture), VPU5HD (AA decode), rsnd (audio), DU/DRM or fbdev
  userspace (buildroot): kiosk shell (DRM/KMS or Wayland)
      - OpenAuto (aasdk)  <- USB AOAP <- phone     [AA]
      - AVM view: show VIN capture + draw guideline/predict-line overlay; trigger on reverse/button [360]
      - input: touchscreen; CAN for reverse-gear/steering-angle/sonar/view-select
```

## BRING-UP WITHOUT UART (the clever bit)
Stock BL already lights the panel => a framebuffer is live in DRAM at boot. Use Linux
`simple-framebuffer`: give it the FB physaddr + 800x480 + pixel format and `fbcon` renders kernel
dmesg straight to the dash — no teardown, no UART. Get the FB physaddr from the DU regs @0xfff80000
in a running qemu-clarion (QMP) or from the firmware's DU init. Earliest pre-FB boot stays blind, but
that whole phase is done in the emulator first. UART tap = optional insurance, not a blocker.

## PHASED PLAN (emulator-first; car never down)
0. Boot mainline ARMv7 Linux to serial console in **qemu-clarion** (DT from upstream r8a7778 +
   r8a7778-bockw as base). Pure win, zero risk.
1. Rootfs (buildroot) + **simplefb** console proven in emulator at 800x480.
2. Boot on real unit from **SD** (BL intact; recovery = pop card / reflash stock 8252_00016328.bin).
   Confirm dmesg on the dash via simplefb.
3. Display (DU/DRM or fbdev) + **touchscreen** input driver (ID the controller).
4. **USB** + **OpenAuto** — but AA video needs gate #1. Interim: prove AA control/audio; video once VPU5HD lands.
5. **VIN + video-decoder** V4L2 capture (gate #2) -> show the AVM/rear feed.
6. **CAN** (rcar_can): reverse-gear trigger, steering-angle (predict lines), sonar, AVM view-select.
   Reverse the Leaf's message IDs (CameraCC getters tell us what to look for:
   GetBackSignalStatus, SteerAngleSignValue, SonarDetection, view on/off).
7. Guideline/predict-line overlay on the capture; wire reverse->auto-switch-to-AVM.
8. Kiosk shell tying AA + AVM together; polish.

## RISK / HONEST ODDS
- 🟢 360/AVM: tractable (Case A). Main work = VIN capture driver + CAN reversing + overlay.
- 🟠 AA: rides entirely on the **VPU5HD driver** existing/being portable. If it doesn't, AA video
  is low-res/no-go on Linux (control+audio could still work).
- Boot/brick risk: low if BL stays untouched + load from SD + stock-restore ready.
- Verdict: a great embedded-Linux + automotive-RE project with a real emulator to de-risk it;
  **keep RU as daily driver** until gates #1 and #2 are proven.

## ASSETS WE ALREADY HAVE
- qemu-clarion emulator (board=ze1) — /srv/storage/upload/qemu-clarion
- Full RU firmware RE (DU base 0xfff80000, CameraCC, VPU5HD, CAN usage) — ru-card-dump/, decompressed-pe/
- Stock NAND for recovery — nand_14300243 / 8252_00016328.bin
- Upstream r8a7778 kernel DT support.

## FIRST CONCRETE STEPS (when started)
- Pull FB physaddr/format from a running qemu-clarion (for simplefb).
- Research VPU5HD Linux driver (meta-renesas, R-Car M1/Bock-W BSP) — gate #1 answer.
- ID the analog video-decoder chip + check rcar-vin gen1 support — gate #2 answer.
- Build mainline ARMv7 kernel + bockw DT, boot in emulator (phase 0).
