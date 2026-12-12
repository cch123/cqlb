# cqlb — Makefile
# Wraps the build/install/package workflow for the InputMethodKit IME.

CONFIG       ?= debug
BUILD_FLAG   = -c $(CONFIG)
BUILD_DIR    = .build/$(CONFIG)
DIST_DIR     := dist
IME_BUNDLE   := $(DIST_DIR)/cqlb-ime.app
IME_NOTARY_ZIP := $(DIST_DIR)/cqlb-ime-notary-submit.zip
IME_DIST_ZIP := $(DIST_DIR)/cqlb-ime-notarized.zip
IME_DIST_DMG := $(DIST_DIR)/cqlb-ime-notarized.dmg
PKG_ROOT     := $(DIST_DIR)/pkg-root
PKG_UNSIGNED := $(DIST_DIR)/cqlb-ime-unsigned.pkg
PKG_DIST     := $(DIST_DIR)/cqlb-ime-installer.pkg
PKG_COMPONENTS := scripts/pkg-components.plist
PKG_IDENTIFIER := com.cqlb.inputmethod.cqlb.pkg
PKG_VERSION  := $(shell /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/IME-Info.plist 2>/dev/null || echo 0.1.0)
IME_ENTITLEMENTS := Resources/cqlb-ime.entitlements
IME_INSTALL_DIR := $(HOME)/Library/Input Methods
# IMK bundles must be signed with an Apple Developer ID Application
# certificate (self-signed / ad-hoc signatures are silently filtered
# from the input-source picker on macOS 15+).
IME_CERT_NAME := Developer ID Application: CHUNHUI CAO (WW9TMJ499X)
# Notary profile name (created via `xcrun notarytool store-credentials`).
# On macOS 15+, Developer ID alone is not enough — IMEs additionally
# require a notarization ticket to be loadable by TextInputMenuAgent.
NOTARY_PROFILE := cqlb-notary
# Optional. Set to a Developer ID Installer identity to produce a signed pkg:
#   make pkg-ime PKG_CERT_NAME="Developer ID Installer: Your Name (TEAMID)"
PKG_CERT_NAME ?=
XCODE_DEVELOPER_DIR := /Applications/Xcode.app/Contents/Developer
ifeq ($(origin DEVELOPER_DIR), undefined)
ifneq ($(wildcard $(XCODE_DEVELOPER_DIR)),)
export DEVELOPER_DIR := $(XCODE_DEVELOPER_DIR)
endif
endif
SWIFT        ?= xcrun swift
# SwiftPM stamps LC_BUILD_VERSION's `sdk` field with the deployment target
# (14.0) instead of the SDK actually built against. AppKit keys its
# "linked on or after" checks off that field, so the binary was treated as a
# macOS 14 app and rendered with the legacy pre-Liquid-Glass control
# appearance on newer systems. Re-state the platform version with the real
# SDK version; the later -platform_version wins at link time.
SDK_VERSION  := $(shell xcrun --show-sdk-version 2>/dev/null)
MIN_MACOS    := 14.0
ifneq ($(SDK_VERSION),)
LINK_SDK_FLAGS := -Xlinker -platform_version -Xlinker macos -Xlinker $(MIN_MACOS) -Xlinker $(SDK_VERSION)
endif
CLANG_MODULE_CACHE_PATH ?= $(CURDIR)/.build/module-cache
export CLANG_MODULE_CACHE_PATH

DICT_FILES   := cqlb.dict.yaml cqlb.src.dict.yaml \
                cqyx.dict.yaml cqyx.src.dict.yaml ipinyin.dict.yaml \
                english.dict.yaml english_gloss.tsv chinese_gloss.tsv emoji_word.txt emoji_category.txt

.PHONY: build install clean uninstall test preview build-ime bundle-ime install-ime notarize-ime package-ime dmg-ime pkg-ime package-installer uninstall-ime

build: build-ime

install: install-ime

uninstall: uninstall-ime

test:
	@mkdir -p "$(CLANG_MODULE_CACHE_PATH)"
	$(SWIFT) test

# Run the settings window standalone, for iterating on the settings UI
# without reinstalling the input method.
preview:
	@mkdir -p "$(CLANG_MODULE_CACHE_PATH)"
	$(SWIFT) build --product cqlb-settings-preview $(LINK_SDK_FLAGS)
	.build/debug/cqlb-settings-preview

clean:
	@echo "==> cleaning"
	rm -rf .build $(DIST_DIR)

# ----------------------------------------------------------------------
# IME target (InputMethodKit) — installs to ~/Library/Input Methods
# ----------------------------------------------------------------------

build-ime:
	@echo "==> swift build cqlb-ime ($(CONFIG))"
	@mkdir -p "$(CLANG_MODULE_CACHE_PATH)"
	$(SWIFT) build $(BUILD_FLAG) --product cqlb-ime $(LINK_SDK_FLAGS)
	@# Fail the build rather than silently ship the legacy appearance.
	@if [ -n "$(SDK_VERSION)" ]; then \
		otool -l "$(BUILD_DIR)/cqlb-ime" | grep -A4 LC_BUILD_VERSION | grep -q "sdk $(SDK_VERSION)" \
			|| { echo "error: cqlb-ime not linked against SDK $(SDK_VERSION)"; exit 1; }; \
	fi

bundle-ime: build-ime
	@test -s Dicts/english_gloss.tsv || { echo "error: missing Dicts/english_gloss.tsv"; exit 1; }
	@test -s Dicts/chinese_gloss.tsv || { echo "error: missing Dicts/chinese_gloss.tsv"; exit 1; }
	@echo "==> generating icons"
	@# IME menu / picker icons use TIFF, matching Apple's built-in input
	@# methods. The app icon remains ICNS for Finder/LaunchServices paths.
	@bash scripts/gen-tiff.sh Resources/cqlb-label.tiff 两 2>/dev/null
	@bash scripts/gen-icns.sh Resources/cqlb.icns 两 >/dev/null
	@echo "==> assembling $(IME_BUNDLE)"
	@rm -rf "$(IME_BUNDLE)"
	@mkdir -p "$(IME_BUNDLE)/Contents/MacOS"
	@mkdir -p "$(IME_BUNDLE)/Contents/Resources/Dicts"
	@cp "$(BUILD_DIR)/cqlb-ime" "$(IME_BUNDLE)/Contents/MacOS/cqlb-ime"
	@cp Resources/IME-Info.plist "$(IME_BUNDLE)/Contents/Info.plist"
	@# PkgInfo — 8-byte legacy file (package type + creator code). Some
	@# LaunchServices enumeration paths still probe this. Squirrel has it.
	@printf "APPL????" > "$(IME_BUNDLE)/Contents/PkgInfo"
	@cp Resources/cqlb-label.tiff "$(IME_BUNDLE)/Contents/Resources/cqlb-label.tiff"
	@cp Resources/cqlb.icns "$(IME_BUNDLE)/Contents/Resources/cqlb.icns"
	@# Localized names for the input-source picker. The picker picks
	@# CFBundleName/CFBundleDisplayName from the matching .lproj based on
	@# the current system language.
	@for lproj in en.lproj zh-Hans.lproj; do \
		if [ -d "Resources/$$lproj" ]; then \
			mkdir -p "$(IME_BUNDLE)/Contents/Resources/$$lproj"; \
			cp Resources/$$lproj/*.strings "$(IME_BUNDLE)/Contents/Resources/$$lproj/" 2>/dev/null || true; \
		fi; \
	done
	@set -e; for f in $(DICT_FILES); do \
		if [ -f "Dicts/$$f" ]; then \
			cp "Dicts/$$f" "$(IME_BUNDLE)/Contents/Resources/Dicts/$$f"; \
		fi; \
	done
	@xattr -cr "$(IME_BUNDLE)" 2>/dev/null || true
	@echo "==> codesign with Developer ID"
	@# IMEs must be signed with Developer ID — ad-hoc/self-signed bundles
	@# are silently filtered by TextInputMenuAgent on macOS 15+. We fail
	@# loudly here so the user isn't puzzled by a "successful" install
	@# that never shows up in the picker.
	@codesign --force --deep --sign "$(IME_CERT_NAME)" --options runtime \
		--entitlements "$(IME_ENTITLEMENTS)" \
		--timestamp "$(IME_BUNDLE)"
	@codesign --verify --strict --verbose=2 "$(IME_BUNDLE)"

install-ime: bundle-ime
	@mkdir -p "$(IME_INSTALL_DIR)"
	@# The system launches the IME bundle on demand via TextInputMenuAgent.
	@# We have to kill the running instance before overwriting — the agent
	@# will relaunch the new version the next time we're the active IME.
	@killall cqlb-ime 2>/dev/null || true
	@rm -rf "$(IME_INSTALL_DIR)/cqlb-ime.app"
	@ditto "$(IME_BUNDLE)" "$(IME_INSTALL_DIR)/cqlb-ime.app"
	@xattr -cr "$(IME_INSTALL_DIR)/cqlb-ime.app" 2>/dev/null || true
	@codesign --force --deep --sign "$(IME_CERT_NAME)" --options runtime \
		--entitlements "$(IME_ENTITLEMENTS)" \
		--timestamp "$(IME_INSTALL_DIR)/cqlb-ime.app"
	@codesign --verify --strict --verbose=2 "$(IME_INSTALL_DIR)/cqlb-ime.app"
	@/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/LaunchServices.framework/Versions/A/Support/lsregister \
		-f "$(IME_INSTALL_DIR)/cqlb-ime.app" >/dev/null
	@killall TextInputMenuAgent 2>/dev/null || true
	@echo ""
	@echo "cqlb IME installed to $(IME_INSTALL_DIR)/cqlb-ime.app"
	@echo ""
	@echo "First-time setup:"
	@echo "  1. Open System Settings → Keyboard → Text Input → Input Sources"
	@echo "  2. Click + → select 超强两笔"
	@echo "  3. Switch via Control+Space or the menu bar input switcher"
	@echo ""
	@echo "After code changes, just re-run 'make install-ime' — the system"
	@echo "will reload the new bundle on the next input mode switch."
	@echo "Settings are available from the input switcher menu while cqlb is active."

notarize-ime:
	@# Submit the staged bundle to Apple's notary service and staple the
	@# resulting ticket back to it. Packaging intentionally avoids installing
	@# to ~/Library/Input Methods; installing a temporary per-user copy leaves
	@# stale TIS/LaunchServices cache entries that can stop the /Library pkg
	@# payload from launching after installation.
	@# Takes 2–15 minutes typically; progress is streamed by notarytool.
	@test -d "$(IME_BUNDLE)" \
		|| { echo "error: $(IME_BUNDLE) not found — run 'make bundle-ime' first"; exit 1; }
	@echo "==> zipping bundle for submission"
	@rm -f "$(IME_NOTARY_ZIP)" "$(IME_DIST_ZIP)"
	@ditto -c -k --keepParent "$(IME_BUNDLE)" "$(IME_NOTARY_ZIP)"
	@echo "==> submitting to Apple notary service (this can take a while)"
	@xcrun notarytool submit "$(IME_NOTARY_ZIP)" \
		--keychain-profile "$(NOTARY_PROFILE)" \
		--wait
	@echo "==> stapling ticket to staged bundle"
	@xcrun stapler staple "$(IME_BUNDLE)"
	@echo "==> validating stapled notarization ticket"
	@xcrun stapler validate "$(IME_BUNDLE)"
	@codesign --verify --strict --verbose=2 -R="notarized" "$(IME_BUNDLE)"
	@# Only installation should register an input source. Registering the
	@# release staging copy can redirect the system to a temporary build.
	@echo "==> creating distributable zip"
	@ditto -c -k --keepParent "$(IME_BUNDLE)" "$(IME_DIST_ZIP)"
	@echo ""
	@echo "notarization complete. Distributable archive:"
	@echo "  $(IME_DIST_ZIP)"

package-ime:
	@$(MAKE) CONFIG=release bundle-ime
	@$(MAKE) CONFIG=release notarize-ime

dmg-ime:
	@xcrun stapler validate "$(IME_BUNDLE)"
	@codesign --verify --strict --verbose=2 -R="notarized" "$(IME_BUNDLE)"
	@# Include the stapled app and a link to the system input-method folder.
	@# The image has its own signature and ticket for offline verification.
	@set -eu; \
		root=$$(mktemp -d "$(DIST_DIR)/dmg-root.XXXXXXXX"); \
		trap 'rm -rf "$$root"' EXIT; \
		ditto --noqtn "$(IME_BUNDLE)" "$$root/cqlb-ime.app"; \
		ln -s "/Library/Input Methods" "$$root/Input Methods"; \
		hdiutil create -ov -format UDZO -fs HFS+ -volname "超强两笔 $(PKG_VERSION)" \
			-srcfolder "$$root" "$(IME_DIST_DMG)"
	@codesign --force --timestamp --sign "$(IME_CERT_NAME)" "$(IME_DIST_DMG)"
	@xcrun notarytool submit "$(IME_DIST_DMG)" --keychain-profile "$(NOTARY_PROFILE)" --wait
	@xcrun stapler staple "$(IME_DIST_DMG)"
	@xcrun stapler validate "$(IME_DIST_DMG)"
	@codesign --verify --strict --verbose=2 "$(IME_DIST_DMG)"

pkg-ime:
	@test -d "$(IME_BUNDLE)" \
		|| { echo "error: $(IME_BUNDLE) not found — run 'make package-ime' first"; exit 1; }
	@echo "==> validating staged IME before packaging"
	@xcrun stapler validate "$(IME_BUNDLE)"
	@codesign --verify --strict --verbose=2 -R="notarized" "$(IME_BUNDLE)"
	@echo "==> staging pkg payload"
	@rm -rf "$(PKG_ROOT)" "$(PKG_UNSIGNED)" "$(PKG_DIST)"
	@mkdir -p "$(PKG_ROOT)/Library/Input Methods"
	@COPYFILE_DISABLE=1 ditto --norsrc --noextattr --noqtn \
		"$(IME_BUNDLE)" \
		"$(PKG_ROOT)/Library/Input Methods/cqlb-ime.app"
	@find "$(PKG_ROOT)" -name ".DS_Store" -delete
	@xattr -cr "$(PKG_ROOT)" 2>/dev/null || true
	@echo "==> building pkg"
	@COPYFILE_DISABLE=1 pkgbuild \
		--root "$(PKG_ROOT)" \
		--component-plist "$(PKG_COMPONENTS)" \
		--scripts scripts/pkg \
		--identifier "$(PKG_IDENTIFIER)" \
		--version "$(PKG_VERSION)" \
		--install-location / \
		"$(PKG_UNSIGNED)"
	@if [ -n "$(PKG_CERT_NAME)" ]; then \
		echo "==> signing pkg with $(PKG_CERT_NAME)"; \
		productsign --sign "$(PKG_CERT_NAME)" "$(PKG_UNSIGNED)" "$(PKG_DIST)"; \
	else \
		echo "==> no PKG_CERT_NAME set; leaving pkg unsigned"; \
		cp "$(PKG_UNSIGNED)" "$(PKG_DIST)"; \
	fi
	@pkgutil --check-signature "$(PKG_DIST)" || true
	@echo ""
	@echo "installer package ready:"
	@echo "  $(PKG_DIST)"

package-installer: package-ime pkg-ime

uninstall-ime:
	@echo "==> uninstalling IME"
	@killall cqlb-ime 2>/dev/null || true
	rm -rf "$(IME_INSTALL_DIR)/cqlb-ime.app"
	@echo "done"
