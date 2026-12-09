# Stage 2 Notes

## Xbox Integration Research

Candidates:
- Greenlight (https://github.com/unknownskl/greenlight)
- XStreamingDesktop (https://github.com/Geocld/XStreaming)

Comparison criteria: Linux compatibility, Arch build requirements, controller support,
audio, stream stability, resolution support, authentication method, maintenance status,
license, packaging requirements.

Selection rule: choose based on real compatibility tests, not popularity.

Integration approach:
- Keep Microsoft authentication inside the chosen open-source client.
- Never store passwords in plain text.
- Cloud Gaming and console Remote Play are separate features.
- PC games with their own Microsoft sign-in keep that flow; do not promise universal Xbox service support.

## Frame Generation (LSFG-VK)

Project: https://lsfg-vk.dev/
License: CC BY-NC-ND 4.0.

RCAN does not embed, modify, repackage, or redistribute LSFG-VK in the ISO.
The license forbids derivative works and redistribution.

RCAN defines a Frame Generation integration interface so a compatible,
license-compliant solution can be added later. Status values:
supported, unsupported, not installed, needs configuration, experimental.

No fake FPS gains are reported.

## Unified Gaming Architecture

RCAN UI -> Account Manager -> Provider Integration Layer ->
Game Library Manager -> Download/Install Manager -> Launch Manager ->
Steam / Heroic / GOG / Xbox integrations.

Each provider is isolated. A failure in one provider does not break others.

## Performance Overlay

Overlay opens with P key or a controller shortcut. Shows real metrics only.
Unavailable sensors show "yok" / "sensör yok".

## Profile System

Lightweight RCAN profile: display name, avatar, theme, controller config,
UI prefs, performance prefs, recent games. Stored in user space. No root needed.
Full backend pending.

## Implemented in this session

- Theme: anthracite/graphite base, layered greys, blue/purple accents, red brand.
- Main: top bar with date+time, nav rail, 9 screens.
- New screens: UnifiedLibraryScreen, XboxScreen, ProfileScreen.
- PerformanceOverlay: P key toggle.
- Card: gradient + spring focus.
- reduceMotion property in Theme.
