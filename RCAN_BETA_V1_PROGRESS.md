# RCAN Games OS 1.0 beta — Progress Report

## 1. Project status
RCAN Games OS is a locked-down gaming OS based on Arch Linux. Modules 1-5 are complete.
Stage 2 (Hub 2.0, Unified Gaming, Xbox, Performance Center, auto ISO) is partially
implemented. The project is at v1.0 beta and is not validated on physical hardware.

## 2. Completed work
- Module 1: archiso profile, packages, kernel params, AppArmor.
- Module 2: locked session, greetd, gamer account, firstboot, security check.
- Module 3: RCAN Games Hub (Qt 6/QML), privileged helper (D-Bus), gamepad router.
- Module 4: stores (Steam, Epic/Heroic, GOG/Lutris, Xbox cloud), compat layer (Wine/Proton).
- Module 5: installer, recovery, updates, validation scripts.
- Stage 2: Hub 2.0 theme, top bar, Unified Library, Xbox screen, Profile screen,
  Performance overlay, UnifiedGamingController (Steam live, others stub), GitHub
  Actions ISO workflow (VM-based), motion-reduction flag.

## 3. Unified Gaming connection status
- Steam: library listing works (hub.steamGames from .acf files). Launch works via
  rcan-launch steam -applaunch ID. Account login is NOT handled by RCAN; Steam client
  handles it. No download management in RCAN UI.
- Epic Games: NOT connected. Heroic is the supported client. Provider stub returns false.
- GOG: NOT connected. Heroic/Lutris are the supported clients. Provider stub returns false.
- Xbox: NOT connected. External open-source client (Greenlight/XStreaming) needed.
  Provider stub returns false.
- Conclusion: exe download and play through RCAN UI is NOT implemented. Games run via
  their store clients launched by rcan-launch. RCAN is the central UI but does not
  manage downloads or accounts.

## 4. Files added in Stage 2
- os/hub/qml/PerformanceOverlay.qml
- os/hub/qml/UnifiedLibraryScreen.qml
- os/hub/qml/XboxScreen.qml
- os/hub/qml/ProfileScreen.qml
- os/hub/src/unifiedgamingcontroller.h/.cpp
- .github/workflows/build-iso.yml
- docs/stage2-notes.md
- RCAN_BETA_V1_PROGRESS.md (this file)

## 5. Files changed in Stage 2
- os/hub/qml/Theme.qml (palette, reduceMotion)
- os/hub/qml/Card.qml (gradient, spring)
- os/hub/qml/Main.qml (top bar, nav, screens)
- os/hub/CMakeLists.txt (Qt 6.4, new controller)
- os/hub/src/main.cpp (context property)
- os/profile/... (systemd symlinks, rcan-install, rcan-compat, os-release)
- os/scripts/build-iso.sh, check-dependencies.sh (disk threshold, self-elevate)

## 6. Git state
- Branch: freebuff/819d8d39763d5fae231ec092
- Last commit: 6fe6579 "Finalize RCAN Games OS 1.0 beta"
- All changes pushed to GitHub.

## 7. Validation results
- validate-profile.sh: 224 pass, 3 warn, 0 fail.
- Hub C++ build: success.
- Hub headless run: success (fontconfig warning only, environmental).
- Shell scripts: all pass bash -n.
- Shellcheck: no warnings after fixes.

## 8. Remaining tasks
- Build ISO via GitHub Actions (workflow_dispatch) — trigger manually.
- Real Epic/GOG OAuth inside RCAN (requires API keys; currently delegated to Heroic).
- Real Xbox auth inside RCAN (requires API keys; currently delegated to client).
- Implement download/install management in RCAN UI.
- Capture real screenshots (needs Xvfb/scrot or VM).
- Validate on physical hardware.
- Implement persistent user profiles (backend).
- Motion reduction wiring to system setting.

## 9. Known limitations
- ISO not built or tested.
- No physical hardware validation.
- Unified Gaming backend only Steam library listing is live.
- Screenshots not captured.

## 10. How to continue
- Clone repo, checkout branch freebuff/819d8d39763d5fae231ec092.
- Run `make validate` for static checks.
- Run `make hub` on Arch host to build Hub.
- Run `make build` to build ISO (Arch + root required).
- Trigger GitHub Actions workflow for remote ISO build.
- Continue Unified Gaming backend in src/unifiedgamingcontroller.cpp.

## 11. Important files to preserve
- os/hub/qml/* (all QML screens)
- os/hub/src/* (all C++ controllers)
- os/profile/ (entire profile)
- .github/workflows/build-iso.yml
- os/scripts/* (all scripts)
- docs/stage2-notes.md
- RCAN_BETA_V1_PROGRESS.md
