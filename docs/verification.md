# Source cross-verification

Every fact used in this port, the source it came from, an **independent**
corroborating source, and a verdict. Principle: no single source is trusted —
especially not the third-party anlix fork, which was caught with a wrong
partition table.

## Trust ranking of sources

1. **Your device's own firmware** (`DIR-819 A1.bin`, decrypted) — ground truth for
   this exact unit.
2. **D-Link GPL source** (`abdullah-azab/Dir819gpl_code`, `DIR819_v1.06`) — D-Link's
   own code; authoritative for the vendor design.
3. **anlix-io/openwrt fork** — third-party; **partition table proven WRONG**. Used
   only where independently corroborated (recipe params, GPIOs) or as tooling.

## Claim-by-claim

| # | Claim | Primary source | Independent corroboration | Verdict |
|---|-------|----------------|---------------------------|---------|
| 1 | AES-128-CBC SHRS, key `c05f…6ad8` | community (0xricksanchez) | **Empirical**: `decrypt-shrs.sh` output is byte-identical + binwalk-clean (`evidence/binwalk-decrypted.txt`) | ✅ proven by decryption |
| 2 | Header struct / kernel@0x90 | anlix `tbs_dlink.h` | Real firmware header maps exactly to the struct (`evidence/fw-header-decoded.txt`); 144-byte header = kernel_offset 0x90 | ✅ exact match |
| 3 | Recipe flags `-g CA -m DIR819 -p DIR-819` | anlix `mt7620.mk` | Real firmware header fields: region `CA`, model `DIR819`, product `DIR-819` | ✅ exact match |
| 4 | `u-boot 0x0/0x30000` | GPL `ralink-flash.h` | Standard Ralink; anlix DTS agrees on this one | ✅ |
| 5 | `config 0x30000/0x10000` | GPL `ralink-flash.{h,c}` | anlix DTS **omits** it (anlix wrong) | ✅ GPL |
| 6 | **`factory 0x40000/0x10000`** | GPL `ralink-flash.c` (offsets), `.h` (sizes) | Stock kernel reads cal from `/dev/mtd0`; vendor reads kernel hdr at `0x50000` (`evidence/kernel-mtd-eeprom-strings.txt`). anlix DTS says `0x7e0000` — **WRONG** | ✅ GPL (anlix refuted) |
| 7 | kernel@0x50000 | GPL `ralink-flash.c` (`BOOT+CONFIG+FACTORY`) | Decrypted image: kernel@0x90 within its region; sizes agree | ✅ |
| 8 | reset=GPIO12, wps=GPIO02 | GPL `product.c` | anlix DTS matches (gpio0.12 / gpio0.2) | ✅ both agree |
| 9 | LEDs wlan=GPIO72, wps=GPIO39, internet=GPIO40 | GPL `product.c` | anlix DTS matches (gpio3.0 / gpio1.15 / gpio2.0) | ✅ both agree |
| 10 | eth portmap `llllw` (4 LAN + 1 WAN) | anlix DTS | GPL `product.c` LED map lists lan_1..4 + internet; 5 ports | ✅ consistent |
| 11 | DIR-819 ≡ EMG1702-T10A (TBS twin) | OpenWrt forum | Same `tbs_dlink` tool builds both; shared recipe shape | ✅ corroborated |
| 12 | GPL repo is genuine DIR-819 v1.06 | repo name | Ships matching EEPROM blobs + `BoardConfig` (`MT7610E_5G_CHIP`) + a `product.c` whose header format matches the real firmware | ✅ authentic |

## Still assumed (safe Ralink defaults — flagged TODO in the DTS)

| Item | Assumption | Why not fully verified | Risk |
|------|-----------|------------------------|------|
| MT7620 2.4 GHz EEPROM | `&factory 0x0` | standard Ralink; GPL ships `MT7620_EEPROM` (512 B) but flash sub-offset not pinned in-source | low (wrong = no 2.4 GHz, fixable) |
| MT7610E 5 GHz EEPROM | `&factory 0x8000` | standard dual-band split; GPL ships `MT7610_EEPROM` (512 B) | low |
| MAC address | `&factory 0x4` | D-Link sometimes `0x28` | low (wrong MAC, fixable) |

All three resolve with one `cat /proc/mtd` + `hexdump -C /dev/mtd<factory>` on the
device. They do not block a first boot.

## Net

Every correctness-critical value (decryption, header, partition offsets, recipe
flags, GPIOs) is confirmed by at least two independent sources, at least one of
which is either your own firmware or D-Link's own code. The anlix fork is trusted
**only** where D-Link GPL or the real firmware independently agrees; its partition
table is explicitly rejected.
