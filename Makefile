.PHONY: build test app audit package set-version clean

APP := build/release/ScrollSwitch.app
ZIP := build/release/ScrollSwitch.zip

build:
	swift build

test:
	swift test

# SIGN_IDENTITY is read from the environment by scripts/build-app.sh.
app:
	scripts/build-app.sh release

audit:
	scripts/audit.sh $(APP)

# ditto keeps the executable bit and the code signature layout.
package: app audit
	rm -f $(ZIP)
	ditto -c -k --keepParent $(APP) $(ZIP)

set-version:
	@if [ -z "$(VERSION)" ]; then \
		echo "usage: make set-version VERSION=x.y.z" >&2; \
		exit 1; \
	fi
	/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $(VERSION)" Resources/Info.plist
	/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(VERSION)" Resources/Info.plist

clean:
	rm -rf .build build
