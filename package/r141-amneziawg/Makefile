# SPDX-License-Identifier: GPL-2.0-only
include $(TOPDIR)/rules.mk

PKG_NAME:=r141-amneziawg
PKG_VERSION:=3.1.20261116
PKG_RELEASE:=1
PKG_LICENSE:=MIT GPL-2.0-only
PKG_BUILD_DIR:=$(BUILD_DIR)/$(PKG_NAME)-$(PKG_VERSION)

include $(INCLUDE_DIR)/package.mk

define Package/r141-amneziawg
  SECTION:=net
  CATEGORY:=Network
  TITLE:=Userspace AmneziaWG with LuCI for R141
  DEPENDS:=@TARGET_hisilicon_luofu +netifd +luci-base +ip-tiny
endef

define Package/r141-amneziawg/description
  AmneziaWG-Go, awg and netifd/LuCI integration. R141 provides TUN in its kernel.
endef

define Build/Prepare
	$(INSTALL_DIR) $(PKG_BUILD_DIR)
endef

define Build/Compile
endef

define Package/r141-amneziawg/install
	$(INSTALL_DIR) $(1)/usr/bin $(1)/etc/amneziawg $(1)/lib/netifd/proto
	chmod 0700 $(1)/etc/amneziawg
	$(INSTALL_BIN) ./bin/awg ./bin/amneziawg-go $(1)/usr/bin/
	$(INSTALL_BIN) ./files/amneziawg.sh $(1)/lib/netifd/proto/amneziawg.sh
	$(INSTALL_DIR) $(1)/www/luci-static/resources/protocol
	$(INSTALL_DATA) ./files/amneziawg.js $(1)/www/luci-static/resources/protocol/amneziawg.js
endef

$(eval $(call BuildPackage,r141-amneziawg))
