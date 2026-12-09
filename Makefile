# RCAN Games OS - developer entry points
#
# make validate   static checks, no root, no ISO build
# make validate-online  same, plus verify every package name against Arch
# make check      verify this host can build the ISO (tools, space, profile)
# make verify-iso ISO=...  verify a built image (checksum, label, contents)
# make lint       shellcheck on every shipped script (if installed)
# make hub        compile the Hub and helper into the profile (Arch host)
# make build      build the ISO (requires Arch Linux + root)
# make run        boot the newest built ISO in QEMU (UEFI)
# make run-headless  boot the ISO with a serial console instead
# make clean      remove build output and the mkarchiso work directory

SHELL := /usr/bin/env bash
PROFILE := os/profile
OUT := out

.PHONY: all validate validate-online check verify-iso lint hub build run run-headless clean help

help:
	@sed -n '2,12p' Makefile | sed 's/^# \{0,1\}//'

validate:
	@./os/scripts/validate-profile.sh

validate-online:
	@./os/scripts/validate-profile.sh --online

check:
	@./os/scripts/check-dependencies.sh

verify-iso:
	@if [ -z "$(ISO)" ]; then echo "usage: make verify-iso ISO=out/rcan-games-os-*.iso"; exit 1; fi
	@./os/scripts/verify-iso.sh "$(ISO)"

lint:
	@if ! command -v shellcheck >/dev/null 2>&1; then \
		echo "shellcheck is not installed (pacman -S shellcheck)"; exit 1; \
	fi
	@shellcheck -x --severity=warning \
		os/scripts/*.sh \
		$(PROFILE)/profiledef.sh \
		$(PROFILE)/airootfs/usr/local/bin/rcan-* \
		$(PROFILE)/airootfs/usr/local/lib/rcan/*
	@echo "shellcheck: clean"

hub:
	@./os/scripts/build-hub.sh

build: hub
	@sudo ./os/scripts/build-iso.sh --out $(OUT) --no-hub

run:
	@iso=$$(ls -1t $(OUT)/rcan-games-os-*.iso 2>/dev/null | head -n1); \
	if [ -z "$$iso" ]; then echo "no ISO in $(OUT): run 'make build' first"; exit 1; fi; \
	./os/scripts/run-qemu.sh "$$iso"

run-headless:
	@iso=$$(ls -1t $(OUT)/rcan-games-os-*.iso 2>/dev/null | head -n1); \
	if [ -z "$$iso" ]; then echo "no ISO in $(OUT): run 'make build' first"; exit 1; fi; \
	./os/scripts/run-qemu.sh "$$iso" --headless

clean:
	@./os/scripts/clean-build.sh --out
