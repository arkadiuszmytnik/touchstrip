APP := build/TouchStrip.app
INSTALL_DIR := $(HOME)/Applications

.PHONY: build test test-install cert app package install run diagnose clean

build:
	swift build

test:
	swift test

# Tries the installer from end to end without touching this Mac (see scripts/test-install.sh).
test-install:
	bash scripts/test-install.sh

# Creates a self-signed certificate, so that granted permissions survive a rebuild (see README.md).
cert:
	bash scripts/make-signing-cert.sh

# Signs with the certificate from `make cert` when there is one. Pass SIGN_IDENTITY="name" to choose
# another (see README.md).
app:
	bash scripts/bundle.sh

# Packs what a release carries into build/TouchStrip.zip, for Apple silicon and Intel. The release
# workflow does this for a pushed tag; here it is for trying it out.
package:
	SWIFT_BUILD_FLAGS="--arch arm64 --arch x86_64" bash scripts/package-release.sh

install: app
	mkdir -p "$(INSTALL_DIR)"
	rm -rf "$(INSTALL_DIR)/TouchStrip.app"
	ditto $(APP) "$(INSTALL_DIR)/TouchStrip.app"

run: app
	open $(APP)

diagnose: app
	$(APP)/Contents/MacOS/TouchStrip diagnose

clean:
	swift package clean
	rm -rf build
