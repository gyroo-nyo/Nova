# ".noindex" keeps Spotlight from offering these build copies instead of the installed app.
DERIVED := build.noindex
APP := $(DERIVED)/Build/Products/Debug/Nova.app

.PHONY: project build test run install dmg clean

project:            ## Generate Nova.xcodeproj from project.yml
	xcodegen generate --quiet

build: project      ## Build the app (Debug)
	xcodebuild -project Nova.xcodeproj -scheme Nova -configuration Debug \
		-destination 'platform=macOS,arch=arm64' -derivedDataPath $(DERIVED) -quiet build

test:               ## Run NovaKit unit tests
	cd Packages/NovaKit && swift test

run: build          ## Build and launch (quits any running copy first)
	@pkill -x Nova && sleep 0.5 || true
	open $(APP)

INSTALL_DIR := $(HOME)/Applications

install: project    ## Build a Release copy into ~/Applications (open it from Spotlight) and launch it
	xcodebuild -project Nova.xcodeproj -scheme Nova -configuration Release \
		-destination 'platform=macOS,arch=arm64' -derivedDataPath $(DERIVED) -quiet build
	@pkill -x Nova && sleep 0.5 || true
	mkdir -p "$(INSTALL_DIR)"
	rm -rf "$(INSTALL_DIR)/Nova.app"
	cp -R $(DERIVED)/Build/Products/Release/Nova.app "$(INSTALL_DIR)/"
	@# Forget the build copies so "open Nova" and the login item always launch the installed one.
	@/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u $(DERIVED)/Build/Products/*/Nova.app 2>/dev/null || true
	@# A stable signature keeps macOS permissions across installs (scripts/make-signing-cert.sh).
	@if security find-certificate -c "Nova Local Signing" >/dev/null 2>&1; then \
		codesign --force --deep --sign "Nova Local Signing" --preserve-metadata=entitlements,flags "$(INSTALL_DIR)/Nova.app" && echo "Signed with Nova Local Signing."; \
	else echo "Ad-hoc signed: permissions reset each install. Run scripts/make-signing-cert.sh once to fix that."; fi
	open "$(INSTALL_DIR)/Nova.app"
	@echo "Installed to $(INSTALL_DIR)/Nova.app. Open it from Spotlight; turn on 'Open at Login' in its menu."

VERSION := $(shell sed -n 's/.*MARKETING_VERSION: "\(.*\)"/\1/p' project.yml)

dmg: project        ## Build Nova-<version>.dmg (Release, ad-hoc signed, drag to Applications)
	xcodebuild -project Nova.xcodeproj -scheme Nova -configuration Release \
		-destination 'platform=macOS,arch=arm64' -derivedDataPath $(DERIVED) -quiet build
	rm -rf $(DERIVED)/dmg && mkdir -p $(DERIVED)/dmg
	cp -R $(DERIVED)/Build/Products/Release/Nova.app $(DERIVED)/dmg/
	@# shortcut: ad-hoc signed, not notarized; a Developer ID ($$99/yr) would remove the "Open Anyway" step.
	codesign --force --deep --options runtime --sign - --entitlements App/Nova.entitlements $(DERIVED)/dmg/Nova.app
	ln -s /Applications $(DERIVED)/dmg/Applications
	hdiutil create -volname Nova -srcfolder $(DERIVED)/dmg -ov -format UDZO Nova-$(VERSION).dmg
	@echo "Made Nova-$(VERSION).dmg"

clean:
	rm -rf $(DERIVED) Nova.xcodeproj Packages/NovaKit/.build Nova-*.dmg
