# ADR 0016 — 3D character in a local WebView

**Date:** 2026-12-26
**Status:** Proposed

## Context

The owner approved a rigged 3D Avenelle for a test in the app. The model needs skinning, face shapes and glTF materials, which Flutter does not draw itself. The model is private art and this repository is public.

## Decision

- Draw her with three.js in an Android WebView, placed in the voice conversation screen, where there is room for her. Small portraits elsewhere stay 2D.
- Package the page and its script with the app. The WebView answers only the three packaged file names and refuses every other address, so the page has no network access. The page policy forbids inline scripts and outside sources.
- Pass the page only the avatar activity and whether to move. It has no access to accounts, messages, memory, provider keys or the microphone.
- Keep the model out of the repository. A build includes it when the file is present, and works without it.
- Use the 2D portrait while she loads, and for the rest of the visit when the model is missing, loading takes over 15 seconds, the page fails, or the speed stays under 20 frames a second for about 6 seconds.
- Offer a switch in Settings when 3D is available. It is on by default.

This extends ADR 0008. The 2D portrait and its renderer stay.

## Rationale and alternatives

The same renderer ran at 60 frames a second in the browser on the owner's phone and was checked there for appearance. Filament would draw natively and use less memory, but adds native libraries and would need its look matched and tested again on a device. It is the main alternative if the WebView proves too slow or heavy. Downloading the model from the server would also keep it out of the repository, but needs a server change and a first-use download, and does not protect the file any better.

## Consequences and risks

- The app grows by about 0.6 MB of script, plus about 4 MB for the model.
- Anyone who has the APK can extract the model.
- Speed inside the app depends on the phone and its WebView version. It must be measured on a device.
- Continuous 3D uses more battery than the 2D portrait. It stops when the screen is covered or in the background.

## References

- [Avatar architecture](../architecture/avatar.md)
- [ADR 0008](0008-flutter-avatar-rendering.md)
- [three.js license](https://github.com/mrdoob/three.js/blob/r170/LICENSE)
