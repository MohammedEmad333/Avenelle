# Avatar asset attribution and licensing

| Asset | Provenance | Rights |
|---|---|---|
| `assets/avatar/portrait.webp`, `assets/avatar/faces.webp` | Character art the owner made with Google Gemini image generation and approved. Cropped and cut out for the app by the build script in the private character repository. | Supplied by the owner for use in the app. Check the generator's current terms before a public release. |
| `avenelle.glb` (3D model, not in this repository) | Made by the owner from the approved art with Google Gemini images and Hunyuan 3D, then finished in the private character repository. | Supplied by the owner for test builds. Check both generators' current terms before a public release. |
| `android/app/src/main/assets/avatar3d/avatar3d.js` | Project code bundled with three.js r170 | Project terms for the project code. three.js is MIT licensed, and its notice is kept in the file. |
| Prototype vector geometry and expressions | Original Avenelle implementation in `avatar_renderer.dart` | Project-owned prototype for internal review. No third-party content or separate outbound license. |
| `assets/avatar/prototype.json` | Original palette authored for Avenelle | Same project terms as the prototype. |
| `avatar-preview.svg` | Original preview using the prototype geometry and colors | Same project terms as the prototype. |
| Static fallback icons | Flutter Material icon font already enabled by the app template | Existing SDK and bundled font notices apply. No new icon dependency. |

The illustrated portrait is the approved character design. The vector prototype remains only as a fallback. Apart from three.js, there is no separately licensed music, stock images, commercial runtimes, or font purchases in the avatar implementation.
