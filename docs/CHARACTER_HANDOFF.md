# Avenelle character integration handoff

Updated December 26, 2026 for the 3D test build.

## Current Android behavior

The assistant and voice screens use an illustrated 2D portrait built from the approved v2 character art. The earlier vector portrait remains as a fallback. Settings provides a preview and appearance controls. The renderer consumes avatar activity, expression and animation phase. Android text-to-speech events drive approximate mouth movement.

The owner approved the v2 character design and the use of its head images in this public repository. The voice conversation screen can show the rigged 3D character in builds that include her private model. This is a test, awaiting the owner's review on a phone. The model stays in the private character repository.

## Next integration review

1. Keep the 2D portrait as the backup for the 3D character. Keep production scenes, reference artwork and working previews outside the application repository.
2. After explicit approval for app use, confirm the runtime asset version, distribution rights, supported expressions and mobile resource budget. Review any renderer or asset delivery changes before implementation.
3. Preserve the [avatar activity contract](architecture/avatar.md) and [existing portrait behavior](design/character-identity.md). Verify idle, listening, speaking, interruption and return to idle. Test Settings, reduced motion, accessibility and fallback behavior on a physical device.
4. Record actual results using the [Android validation checklist](testing/android-avatar-validation.md), including frame time, memory use and playback timing. Obtain release approval separately.

The 2D portrait and the 3D view have automated tests. The 3D view has not been checked inside the app on a physical device yet.
