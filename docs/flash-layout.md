# DIR-819 A1 — flash partition layout

**8 MiB SPI-NOR (Macronix MX25L6405D).** Authoritative source: D-Link's own GPL
kernel, `drivers/mtd/maps/ralink-flash.{h,c}` (in the private dir-819-a1-device-evidence repo).

## Verified layout

| Partition | Offset | Size | Flags | Purpose |
|-----------|--------|------|-------|---------|
| `u-boot`   | `0x000000` | `0x30000` (192 KiB) | RO | bootloader (TBS) — never overwrite |
| `config`   | `0x030000` | `0x10000` (64 KiB)  |    | vendor config |
| `factory`  | `0x040000` | `0x10000` (64 KiB)  | RO | radio EEPROM/calibration + MAC |
| `firmware` | `0x050000` | `0x7b0000` (7872 KiB) | | kernel + rootfs (auto-split) |

Total = `0x800000` exactly (verified: no gaps, no overlaps).

Within `factory` (wired via a `nvmem-layout` in the DTS — 25.12 convention):
- `0x0000` — MT7620A (2.4 GHz) EEPROM  → cell `eeprom_factory_0` → `&wmac` nvmem-cells
- `0x8000` — MT7610E (5 GHz) EEPROM   → cell `eeprom_factory_8000` → `&pcie0` wifi nvmem-cells *(TODO: confirm 0x8000)*
- `0x0004` — MAC address (assumed)     → cell `macaddr_factory_4` (`mac-base`) *(TODO: confirm vs 0x28)*

## Evidence

### ralink-flash.h (private dir-819-a1-device-evidence repo)
8 MiB / single-image / non-32M branch:
```c
#define MTD_BOOT_PART_SIZE     0x30000   /* u-boot   */
#define MTD_CONFIG_PART_SIZE   0x10000   /* config   */
#define MTD_FACTORY_PART_SIZE  0x10000   /* factory  */
```

### ralink-flash.c (private dir-819-a1-device-evidence repo)
Partition order (offsets are `MTDPART_OFS_APPEND` = contiguous):
```
Bootloader (mtdblock0)  0x0        MTD_BOOT_PART_SIZE     (0x30000)
Config     (mtdblock1)  0x30000    MTD_CONFIG_PART_SIZE   (0x10000)
Factory    (mtdblock2)  0x40000    MTD_FACTORY_PART_SIZE  (0x10000)
Kernel     (mtdblock3)  0x50000    ...
RootFS     (mtdblock4)  ...
```
The vendor reads the kernel image header from
`CONFIG_MTD_PHYSMAP_START + MTD_BOOT + MTD_CONFIG + MTD_FACTORY = 0x50000`,
independently confirming Factory ends at `0x50000`.

### Stock kernel strings (`../evidence/kernel-mtd-eeprom-strings.txt`)
- `console=ttyS0,115200 root=31:2 mtdparts=spi_flash:` — dynamic cmdline scheme
  `boot,kernel,rootfs,multi_lang(128K),deflang(128K)`.
- `/dev/mtd0`, `Unable to Open the /dev/mtd0 partition`, `rtmp_ee_flash_reset` —
  the Ralink Wi-Fi driver reads calibration from **mtd0**, i.e. the calibration
  lives in the low flash region (boot/config/factory), NOT at end of flash.

## Why the anlix DTS is wrong

The third-party DTS (`anlix-DIR-819-A1.dts.wrong`, private evidence repo) places `factory` at `0x7e0000` — the
last 128 KiB, which the stock `mtdparts` labels `deflang` (a language pack). It
also omits `config` and starts `kernel` at `0x30000`, overrunning the real
Config+Factory. Building from it yields uncalibrated radios (the reported "flaky
2.4 GHz / dead 5 GHz"). Use only its GPIO/LED/button/ethernet values.
