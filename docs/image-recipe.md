# DIR-819 A1 — image recipe notes

The recipe snippet is [`../image/mt7620-dir-819-a1.mk`](../image/mt7620-dir-819-a1.mk)
(merge into `target/linux/ramips/image/mt7620.mk`).

- **Building the images:** see [../BUILD.md](../BUILD.md) (verified on 25.12.5).
- **Flashing them:** see [../INSTALL.md](../INSTALL.md).

This page just documents the recipe design and the optional D-Link factory image.

## What the recipe produces

The device build (`Device/dlink_dir-819-a1`) emits:

- `…-squashfs-sysupgrade.bin` — kernel + squashfs rootfs, header-less; the raw
  firmware-partition content. This is the image you flash.
- `…-initramfs-kernel.bin` — auto-generated; a RAM-only image for TFTP boot.

`IMAGE_SIZE := 7872k` bounds it to the firmware partition; `pad-to 1900544`
(0x1D0000) fixes the kernel region and `mtdsplit-uimage` locates the rootfs after
it. The 25.12 kernel fits under that cap; if a heavier config overflows `pad-to`,
raise the value.

## The D-Link/TBS `factory` image (NOT built by default)

A `factory.bin` would carry a 144-byte D-Link/TBS header (`update_hdr_t` in
[`../reference/anlix/tbs_dlink.h`](../reference/anlix/tbs_dlink.h)) so the **stock**
bootloader/web-UI accepts it on the first flash. Its flags are verified against
this unit's firmware header ([verification.md](verification.md)):

```
-p DIR-819    product     (header @0x30 = "DIR-819")
-m DIR819     model_name  (header @0x70 = "DIR819")
-g CA         region      (header @0x80 = "CA")
```

**It is intentionally disabled**, for two reasons:

1. The bundled `tbs_dlink` tool is buggy — it `malloc(ksize+rsize)` and reads the
   whole image into that buffer, so it **spins** unless given `-k`/`-r` (hex)
   sized to hold the padded image.
2. Even generated, a header-wrapped image isn't verified to boot under
   `denx,uimage` (the 144-byte header shifts the uImage) without on-hardware test.

The install path — **TFTP-boot the initramfs, then `sysupgrade`** — needs no
factory image, so it's avoided. To experiment with it anyway, the commented block
in [`../image/mt7620-dir-819-a1.mk`](../image/mt7620-dir-819-a1.mk) shows the
working `-k 0x1D0000 -r 0x5D0000 …` invocation and the `tools/` host-package setup.

## Why not the stock web UI

The stock web UI only accepts D-Link **SHRS-encrypted** images
([decryption.md](decryption.md)); a raw OpenWrt image is rejected. Installation
is via **U-Boot TFTP over Ethernet** — never Wi-Fi.
