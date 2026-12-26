# 3D character page

The page that draws the 3D Avenelle in the app's WebView. `src/avatar3d.js` is the source. The built script is committed in `../android/app/src/main/assets/avatar3d/`, so a normal app build does not need Node.js.

After changing the source:

```bash
npm ci
npm run build
```

## The model

The model is private and is not in this repository. To include it in a build, copy `07_Blender/Models/V2_Phone/avenelle_phone_v002_rigged.glb` from the private character repository to `../android/app/src/main/assets/avatar3d/avenelle.glb`. Git ignores that file. Without it, the app shows the 2D portrait.

The page expects the bones `Head`, `Eye_L` and `Eye_R`, the movements `Idle`, `Talk`, `Listen` and `Wave`, and the face shapes `blinkL`, `blinkR`, `gentle`, `smile`, `ah`, `ee`, `oo`, `browUp` and `browSad`.
