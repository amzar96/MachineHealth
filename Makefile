APP_NAME    = MachineHealth
BLOOD       ?= blood
APP         = dist/$(APP_NAME).app
INSTALL_DIR = /Applications

.PHONY: build check test run bundle install clean release help

build:
	$(BLOOD) build --release -o $(APP_NAME)

check:
	$(BLOOD) check src/main.blood

test:
	$(BLOOD) test src/state_tests.blood

run:
	$(BLOOD) run machinehealth.main

bundle:
	BLOOD="$(BLOOD)" ./bundle.sh

install: bundle
	rm -rf "$(INSTALL_DIR)/$(APP_NAME).app"
	cp -R "$(APP)" "$(INSTALL_DIR)/"

release:
ifndef VERSION
	$(error VERSION is required — usage: make release VERSION=2.0.0)
endif
	@echo "Bumping version to $(VERSION)..."
	/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $(VERSION)" Resources/Info.plist
	@ver=$$(sed -n 's/^ *version: "\(.*\)"$$/\1/p' package.blood); \
		sed -i '' "s/version: \"$$ver\"/version: \"$(VERSION)\"/" package.blood
	/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(shell git rev-list --count HEAD)" Resources/Info.plist
	git add Resources/Info.plist package.blood
	git commit -m "chore: bump version to $(VERSION)"
	git tag v$(VERSION)
	git push origin HEAD --tags
	@echo "Tag v$(VERSION) pushed — release workflow will handle the rest."

clean:
	rm -rf dist $(APP_NAME) .blood

help:
	@printf "build              compile release binary (needs Blood 0.0.30)\n"
	@printf "check              type-check the app\n"
	@printf "test               run unit tests\n"
	@printf "run                run from source (dev)\n"
	@printf "bundle             build dist/MachineHealth.app\n"
	@printf "install            bundle + copy to /Applications\n"
	@printf "release VERSION=x  bump version, tag, push — triggers CI release\n"
	@printf "clean              remove build output\n"
