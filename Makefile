# The macOS app is a Swift package in macos/; the bundle is assembled in build/.
APP = $(HOME)/Applications/Ping.app
BUILT = build/Ping.app
SPARKLE = .build/artifacts/sparkle/Sparkle
REPO = umate/ping
SWIFT_BUILD = swift build --package-path macos --scratch-path .build -c release --arch arm64 --arch x86_64
# Optional: export DEVELOPMENT_TEAM=<your team ID> to sign with your Apple Development identity. Ad-hoc otherwise.
IDENTITY = $(if $(DEVELOPMENT_TEAM),Apple Development,-)
SIGN = codesign -f -s "$(IDENTITY)" $(SIGN_FLAGS)
LSREGISTER = /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

build:
	$(SWIFT_BUILD)
	mkdir -p $(BUILT)/Contents/MacOS $(BUILT)/Contents/Resources $(BUILT)/Contents/Frameworks
	cp "$$($(SWIFT_BUILD) --show-bin-path)/Ping" $(BUILT)/Contents/MacOS/
	cp macos/Resources/Info.plist $(BUILT)/Contents/
	cp -R macos/Resources/Ping.icns macos/Resources/Fonts $(BUILT)/Contents/Resources/
	ditto $(SPARKLE)/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework $(BUILT)/Contents/Frameworks/Sparkle.framework
	$(if $(VERSION),plutil -replace CFBundleShortVersionString -string $(VERSION) $(BUILT)/Contents/Info.plist)
	$(if $(VERSION),plutil -replace CFBundleVersion -string $(VERSION) $(BUILT)/Contents/Info.plist)
	# Sparkle's helpers ship with Sparkle's signature; they need ours, inside-out.
	for p in XPCServices/Installer.xpc XPCServices/Downloader.xpc Autoupdate Updater.app; do \
		$(SIGN) --preserve-metadata=entitlements $(BUILT)/Contents/Frameworks/Sparkle.framework/Versions/B/$$p || exit 1; done
	$(SIGN) $(BUILT)/Contents/Frameworks/Sparkle.framework
	$(SIGN) $(BUILT)

install: build install-built

# Copies the last build to ~/Applications and symlinks it into /Applications. `make release` runs this too.
install-built:
	pkill -x Ping || true
	for i in $$(seq 50); do pgrep -x Ping >/dev/null || break; sleep 0.1; done
	rm -rf "$(APP)" && mkdir -p "$(HOME)/Applications"
	cp -R $(BUILT) "$(APP)"
	test -L /Applications/Ping.app || rm -rf /Applications/Ping.app # ln would link inside a real copy
	ln -sfn "$(APP)" /Applications/Ping.app
	$(LSREGISTER) -f "$(APP)"
	open "$(APP)"

# Try a change without installing: quits any running Ping, then opens the fresh build.
run: build
	pkill -x Ping || true
	for i in $$(seq 50); do pgrep -x Ping >/dev/null || break; sleep 0.1; done
	open $(BUILT)

# Everything in a release except publishing: build/Ping-<version>.zip, signed, notarized and stapled.
# Needs DEVELOPMENT_TEAM, a Developer ID Application certificate, and notary credentials stored once with
# `xcrun notarytool store-credentials reel-notary --apple-id <email> --team-id <team>` (shared with Reel and Folio).
notarized: IDENTITY = Developer ID Application
notarized: SIGN_FLAGS = -o runtime --timestamp
notarized: check-version build
	ditto -c -k --keepParent $(BUILT) build/Ping-$(VERSION).zip
	xcrun notarytool submit build/Ping-$(VERSION).zip --keychain-profile reel-notary --wait
	xcrun stapler staple $(BUILT) # fails unless Apple accepted the upload
	ditto -c -k --keepParent $(BUILT) build/Ping-$(VERSION).zip # re-zip with the ticket

# Sparkle feed for the zip, signed with the EdDSA key in the login Keychain (account "ping").
appcast: check-version
	mkdir -p build/updates-$(VERSION) && cp build/Ping-$(VERSION).zip build/updates-$(VERSION)/
	$(SPARKLE)/bin/generate_appcast --account ping build/updates-$(VERSION) --download-url-prefix https://github.com/$(REPO)/releases/download/v$(VERSION)/
	# A missing or mismatched key only prints a warning, but installed apps would reject the update.
	grep -q sparkle:edSignature= build/updates-$(VERSION)/appcast.xml

# Public download on GitHub Releases: `make release VERSION=1.0`, from a clean, pushed main (the tag is made on the
# remote's main). Uses the umate account in gh without switching the active one.
release: check-version check-pushed notarized appcast
	GH_TOKEN=$$(gh auth token --user umate) gh release create v$(VERSION) build/Ping-$(VERSION).zip build/updates-$(VERSION)/appcast.xml --repo $(REPO) --title "Ping $(VERSION)" --generate-notes
	$(MAKE) install-built

check-version:
	@test -n "$(VERSION)" -a -n "$(DEVELOPMENT_TEAM)" || { echo "usage: DEVELOPMENT_TEAM=<team> make release VERSION=1.0"; exit 1; }

check-pushed:
	@test -z "$$(git status --porcelain)" && git fetch -q origin main && test "$$(git rev-parse HEAD)" = "$$(git rev-parse origin/main)" || { echo "release from a clean, pushed main"; exit 1; }

# Landing page: static files in web/, served by Cloudflare Workers (wrangler.jsonc). First run asks you to log in.
site:
	npx wrangler deploy

.NOTPARALLEL:
.PHONY: build install install-built run notarized appcast release check-version check-pushed site
