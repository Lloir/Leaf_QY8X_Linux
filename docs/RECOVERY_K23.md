# Recovering a bricked QY8252NF without soldering

Hold test pin **K23** to ground while the unit powers on, and the bootloader starts the LeafSDTools
card, even on a unit with a black screen that ignores SD cards.

> ✅ **Confirmed on a real QY8252NF (2017 Leaf) on 30 December 2026.** The unit had been bricked by an
> early image from this repo. K23 read 3.3 V, grounding it at power-on started LeafSDTools 114-beta,
> and **Write NAND → ALL OS** with the stock dump brought the unit back to normal.
>
> One unit, one model. On any other model, treat the pin as unconfirmed and measure it first.

![LeafSDTools running on the bricked unit](recovery/leafsdtools-running.jpg)

## What you need

- A multimeter, tested first on an AA battery (about 1.5 V DC)
- Thin insulated wire for K23
- Thick wire, about 1.5 mm² or more, to ground the unit's case to the car
- An SD card with [LeafSDTools](https://github.com/developerfromjokela/leafsdtools) and the **stock dump
  from this exact unit**, `nand_<prodid>_<serial>.bin`. Check its MD5 against your original: a modified
  image can have the same name.

## Where K23 is

On the wide 40-pin plug, **wires facing you, clip at the bottom: bottom row, 9th from the left**. The
hole is empty. With the clip at the top it is the top row, 9th from the right.

![K23 on the plug, wire side](recovery/k23-plug.jpg)

The same pin in the unit's socket, with the large plastic keys at the bottom:

![K23 in the unit socket](recovery/k23-socket.jpg)

K21 (debug serial) and K25 (another test mode) are either side of it, so count twice.

## Power and ground

Power comes in on the white 20-pin plug: two rows of nine small positions, plus a larger slot at each
end. With the wires facing you and the clip at the bottom:

| Pin | Position | Use |
|---|---|---|
| M19 | large slot, right-hand end | **12 V all the time**, even with the car off |
| M07 | clip-side row, 3rd from the left | 12 V in ACC/ON |
| M20 | large slot, left-hand end | ground, listed as not wired |

These come from the published table and were not measured individually. Because M20 is not wired, the
case needs its own ground wire while the unit is out of the dash.

## Steps

**Connect**

1. Car off. Disconnect the 12 V battery, or pull the 20-pin plug. Leave yellow connectors alone: they
   are usually for airbags.
2. Ground the unit's case to bare metal on the car with the thick wire.
3. With the 40-pin plug in your hand, push the thin wire into K23 from the wire side. Leave no loose
   strands, and keep the tip just inside the front face so it can't bend the unit's pin. Tape it.
4. Fit the 40-pin plug gently, then the 20-pin plug last.

Right hole, but trim it first: here the tip sticks out and a strand reaches towards K21.

![Wire in K23, front of the plug](recovery/k23-plug-front.jpg)

**Measure:** car on, DC volts, K23 wire to the unit's case.

| Reading | Do this |
|---|---|
| **About 3.3 V** | Carry on |
| Near 0 V | Stop. Check the case ground, the power and the contact at K23 |
| 5 V or more | Stop. Do not ground it |

**Boot the card**

1. Car off, pull the 20-pin plug, wait a minute. Insert the LeafSDTools card.
2. Hold the K23 wire on the unit's bare metal case.
3. **Keep holding** while you connect the 20-pin plug and switch the car on.
4. When LeafSDTools appears, take the wire off the case.

If nothing appears within 30 seconds, switch off and try once more. Don't try grounding other pins.

**Restore stock**

1. **Get the 12 V battery charging first**, by plugging the car in or putting it in READY. The write is
   long: on this car the battery fell to 11.02 V before it finished.
2. Check that the product ID and serial on screen match your dump.
3. **Write NAND → ALL OS → START.** Not ALL+EEPROM: ALL OS leaves the bootloader alone, which is what
   makes this recovery possible.
4. Leave the power, card and plugs alone until it finishes. If it fails, keep it powered and retry.
5. **Exit Update**, and wait for the green screen. This is right for **stock only**: never press it
   after flashing Linux.
6. Car off, pull the 20-pin plug, remove the K23 wire, refit the original map card, and reconnect.

## Why it works

The bootloader reads three test bits at power-on. They idle high, which is mode 7. K23 is TEST B0, and
grounding it matches **mode 6**, the factory mode (`FACT>>`), which boots the card without needing the
`VEUP` block at `0x100000`. In the emulator, with the image that bricked the unit, `dipsw=6` starts
LeafSDTools, while modes 5 and 7 ignore the card.

That K23 selects mode 6 is inferred from the result. The `FACT>>` prompt was not seen on the real unit,
because no serial adapter was connected.

**Debug serial isn't needed.** K21 and K22 are listed as debug serial, but no voltage is published for
this model. About 6 V was measured on one debug pin of an older unit, so measure before connecting a
3.3 V adapter.

## Sources

- [Zelemar: Leaf Clarion plug tables](https://zelemar.eu/nissan-can-filter-installation/) (QY72, QY82, QY85, QY86)
- [LeafSDTools wiki: test mode pin on QY7XXX](https://github.com/developerfromjokela/leafsdtools/wiki/Booting-LeafSDTools-without-working-SD-card-(test-mode-pin,-QY7XXX)), where the K23 method comes from
- [drive2: QY7 debug port](https://www.drive2.ru/l/667865354017446198/)
