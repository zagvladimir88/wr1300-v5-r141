# R141 board review

The Cudy GPL archive declares OpenWrt 22.03.6, Linux 5.10.201, ARM Cortex-A9, `hisilicon/luofu` and `ac1200_spi_nor`. The two official WR1300 V5.0 packages identify R141 and report `arm_cortex-a9`. The normalized device trees from both releases identify `hsan luofu/R141`. Each exposes Linux memory at `0x80500000` with length `0x07b00000`, consistent with the GPL build's 128 MiB DDR and 5 MiB reserved memory parameters. [Cudy WR1300 V5.0 downloads](https://www.cudy.com/pages/download-center/wr1300-5-0)

## Flash

Offsets and lengths use bytes in hexadecimal. The table comes from the fixed partitions in the stock base DTB shared by 2.4.6 and 2.4.9. The corrected build's base DTB matches that stock DTB byte for byte.

| Partition | Offset | Length | Purpose |
| --- | ---: | ---: | --- |
| `esbc` | `0x000000` | `0x040000` | Early boot |
| `uboota` | `0x040000` | `0x100000` | U-Boot |
| `enva` | `0x140000` | `0x010000` | Bootloader environment partition |
| `fac` | `0x150000` | `0x050000` | Factory data |
| `bdinfo` | `0x1a0000` | `0x010000` | Board data |
| `kernela` | `0x1b0000` | `0x500000` | Kernel partition |
| `rootfsa` | `0x6b0000` | `0x1400000` | Root filesystem partition |
| `rootfs_data` | `0x1ab0000` | `0x550000` | Writable filesystem partition |

The original GPL DTS omitted `bdinfo`. Its `kernela` started at `0x1a0000` and its `rootfsa` at `0x6a0000`. The R141 patch preserves the board sector and keeps the total at 32 MiB. The vendor U-Boot patches also refer to `bdinfo`. Preserve the bootloader, environment, factory and board data partitions during any future bring-up.

## GPIO and peripherals

All GPIOs below use controller `porta` and active-low polarity. The ported overlay uses the standard `default-state` GPIO LED property with `off` as the default. The stock overlay spells that property `deflate-state`.

| Function | GPIO |
| --- | ---: |
| Status / power LED | 24 |
| Internet LED | 16 |
| WAN LED | 7 |
| LAN 1–4 LEDs | 2, 3, 4, 5 |
| 2.4 GHz and 5 GHz LEDs | 0, 1 |
| Reset (`KEY_RESTART`) | 25 |
| WPS (`KEY_WPS_BUTTON`) | 28 |

The base DTS selects `uart1` for the console. The overlay retains the stock PCIe control lines on GPIOs 20–23 and the Luofu `lsw_dp` and `pie` settings. The shell boot sequence loads the pin controller and DWAPB GPIO support. Serial parameters, button event delivery and LED operation need physical validation.

## Driver and boot dependencies

| Area | Evidence | Hardware check still required |
| --- | --- | --- |
| Ethernet | Stock startup loads the Luofu packet engine, switch, MDIO, PHY and MAC modules. Identified components include `hi_kpie`, `hi_lsw_dp`, `hi_lsw_pub`, `hi_kmdio`, `hi_kphy` and `hi_kmac`. The GPL archive provides Luofu DTS and symbol-version data. The corresponding modules are absent from this build's root filesystem. | Obtain the matching driver build, verify all LAN ports and WAN, PHY negotiation, VLAN mapping and MAC assignment. |
| Wi-Fi | Stock bundles `lib/firmware/hi_wifi` and vendor Wi-Fi modules, including `hi_woc_wifi_rtx` and `wifi_debug`. The build includes the open `cfg80211`/`mac80211` stack and the vendor PCIe descriptions. | Obtain the supported radio drivers, firmware and factory calibration procedure. Check 2.4 GHz and 5 GHz AP mode, channels and regulatory settings. |
| Boot | Cudy supplies a U-Boot 2022.07 recipe and R141 defconfig. The development kernel is an ARM Linux uImage with load and entry address `0x80608000`. Both stock updates contain a FIT identified as `R141` in the OEM container. | Confirm the signed intermediate handoff, kernel and DT layout and recovery procedure with Cudy. The development profile omits the vendor bootloader build. |
| Environment | The generic GPL U-Boot defconfig lists env offsets `0x240000` and `0x280000` and size `0x20000`. Those values differ from the stock Linux DTB's `enva` offset and size. The bundled generic `fw_env.config` also uses MTD indices and sizes that need board-specific confirmation. | Confirm storage and offsets through Cudy and read-only hardware inspection before any environment access that can write. |

WR1300 V1–V4 give useful examples of revision-specific selectors and a vendor-provided intermediate firmware. Their MediaTek drivers, flash offsets and images are specific to those boards. [OpenWrt WR1300 definitions](https://github.com/openwrt/openwrt/blob/main/target/linux/ramips/image/mt7621.mk), [WR1300 V4 bring-up](https://github.com/openwrt/openwrt/issues/22082)
