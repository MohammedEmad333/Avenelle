# Avenelle character integration handoff

Updated December 18, 2026 against app revision `162cc2d25c6a226adf0b2fe16ffec31c47adce4a`.

## Current Android behavior

The assistant and voice screens still use the bundled Flutter vector portrait. Settings provides a preview and appearance controls. The renderer consumes avatar activity, expression and animation phase. Android text-to-speech events drive approximate mouth movement.

The 2D identity direction is approved for modeling. Phase 03A.4 has a facial study awaiting visual review. The owner approved refining the chin, nose, lip edges and eyes. The 3D likeness and Android replacement remain pending. There is no runtime asset to integrate at this checkpoint.

## Next integration review

1. Keep the existing portrait active while the character team reviews the study. Keep production scenes, reference artwork and working previews outside the application repository.
2. After explicit approval for app use, confirm the runtime asset version, distribution rights, supported expressions and mobile resource budget. Review any renderer or asset delivery changes before implementation.
3. Preserve the [avatar activity contract](architecture/avatar.md) and [existing portrait behavior](design/character-identity.md). Verify idle, listening, speaking, interruption and return to idle. Test Settings, reduced motion, accessibility and fallback behavior on a physical device.
4. Record actual results using the [Android validation checklist](testing/android-avatar-validation.md), including frame time, memory use and playback timing. Obtain release approval separately.

This handoff changes documentation only. No app build or device validation was performed for this update.
