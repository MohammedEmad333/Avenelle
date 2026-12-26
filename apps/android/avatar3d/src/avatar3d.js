// Draws the 3D Avenelle inside the app's own WebView. Everything it loads is
// packaged with the app. The app calls avenelle.set(); this page answers
// through AvenelleHost.state() with "ready", "failed" or "slow".
import * as T from 'three';
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js';

const tell = (state) => window.AvenelleHost?.state(state);
const canvas = document.getElementById('view');
const fpsLabel = location.hash === '#fps' ? document.getElementById('fps') : null;

// The slowest speed worth showing. Below it the app returns to the 2D portrait.
const MIN_FPS = 20;

// How each app activity looks: movement, face shapes and where she looks.
const LOOKS = {
  idle: { clip: 'Idle', face: { gentle: 1 } },
  listening: { clip: 'Listen', face: { gentle: 1, browUp: 0.25 } },
  transcribing: { clip: 'Listen', face: { gentle: 1, browUp: 0.25 } },
  thinking: { clip: 'Idle', face: { gentle: 0.4, browUp: 0.3 }, gaze: [0.7, 0.45] },
  speaking: { clip: 'Talk', face: { gentle: 0.5 } },
  interrupted: { clip: 'Idle', face: {} },
  muted: { clip: 'Idle', face: {} },
  offline: { clip: 'Idle', face: { browSad: 0.8 } },
  error: { clip: 'Idle', face: { browSad: 0.8 } },
};

// The visible area in model units, and the height of its centre.
const VIEW = { height: 0.56, width: 0.66, centre: 0.925 };

const clamp = (x, limit) => Math.max(-limit, Math.min(limit, x));

async function start() {
  const renderer = new T.WebGLRenderer({ canvas, antialias: true, alpha: true });
  renderer.setPixelRatio(Math.min(devicePixelRatio, 2));
  canvas.addEventListener('webglcontextlost', () => tell('failed'));

  const scene = new T.Scene();
  scene.add(new T.HemisphereLight(0xffffff, 0xd8c8c8, 2.3));
  const sun = new T.DirectionalLight(0xffffff, 1.6);
  sun.position.set(-1, 1.6, 2);
  scene.add(sun);
  const camera = new T.PerspectiveCamera(20, 1, 0.05, 20);

  const response = await fetch('avenelle.glb');
  if (!response.ok) throw new Error('model');
  const model = await new GLTFLoader().parseAsync(await response.arrayBuffer(), '');
  scene.add(model.scene);

  const bones = {};
  const faces = [];
  model.scene.traverse((node) => {
    if (node.isBone) bones[node.name] = node;
    if (node.isMesh) node.frustumCulled = false;
    if (node.morphTargetDictionary) faces.push(node);
  });
  model.scene.updateMatrixWorld(true);
  const turnOf = (node) => node.getWorldQuaternion(new T.Quaternion());
  const headRest = turnOf(bones.Head);
  const headRestInverse = headRest.clone().invert();
  const eyes = [bones.Eye_L, bones.Eye_R].map((eye) => [eye, turnOf(eye)]);

  const mixer = new T.AnimationMixer(model.scene);
  const clips = Object.fromEntries(
    model.animations.map((clip) => [clip.name, mixer.clipAction(clip)]),
  );
  clips.Wave.setLoop(T.LoopOnce);
  clips.Wave.clampWhenFinished = true;
  let clip = clips.Idle;
  clip.play();
  const play = (name) => {
    const next = clips[name];
    if (next === clip) return;
    next.reset().play();
    next.crossFadeFrom(clip, 0.45, false);
    clip = next;
  };

  const names = Object.keys(faces[0].morphTargetDictionary);
  const face = Object.fromEntries(names.map((name) => [name, 0]));
  let state = { activity: 'idle', motion: true, running: true };
  let waving = false;
  let clock = 0;
  let blinkAt = 1.5;
  mixer.addEventListener('finished', () => {
    waving = false;
    play(LOOKS[state.activity].clip);
  });

  function moveFace(dt) {
    const speaking = state.activity === 'speaking' && state.motion;
    const goal = waving ? { smile: 1 } : { ...LOOKS[state.activity].face };
    if (speaking) {
      // Android gives no mouth shapes, so this only looks like speech.
      const wave = (x) => Math.max(0, Math.sin(x));
      goal.ah = 0.75 * wave(clock * 8.3) * wave(clock * 2.9 + 0.6);
      goal.ee = 0.8 * wave(clock * 6.1 + 2) * wave(clock * 2.3 + 2.4);
      goal.oo = 0.8 * wave(clock * 5.2 + 4) * wave(clock * 1.9 + 4.1);
      goal.browUp = 0.35 * wave(clock * 1.3);
    }
    const ease = state.motion ? 1 - Math.exp(-dt * (speaking ? 26 : 9)) : 1;
    for (const name of names) face[name] += ((goal[name] || 0) - face[name]) * ease;
    const since = clock - blinkAt;
    let closed = 0;
    if (state.motion && since > 0) {
      if (since < 0.09) closed = since / 0.09;
      else if (since < 0.15) closed = 1;
      else if (since < 0.32) closed = 1 - (since - 0.15) / 0.17;
      else blinkAt = clock + 2.2 + Math.random() * 3;
    }
    face.blinkL = face.blinkR = closed;
    for (const mesh of faces) {
      for (const name of names) {
        mesh.morphTargetInfluences[mesh.morphTargetDictionary[name]] = face[name];
      }
    }
  }

  // Turns the head a little and the eyes the rest of the way to the viewer.
  const look = { yaw: 0, pitch: 0 };
  const angles = new T.Euler(0, 0, 0, 'YXZ');
  const target = new T.Vector3();
  const head = new T.Vector3();
  const turn = (pitch, yaw) => new T.Quaternion().setFromEuler(angles.set(-pitch, yaw, 0));
  function moveGaze(dt) {
    model.scene.updateMatrixWorld(true);
    const [side, up] = (!waving && LOOKS[state.activity].gaze) || [0, 0];
    const posed = turnOf(bones.Head).multiply(headRestInverse);
    bones.Head.getWorldPosition(head);
    head.y += 0.08;
    target.copy(camera.position).sub(head);
    target.x += side;
    target.y += up;
    target.applyQuaternion(posed.clone().invert());
    const yaw = clamp(Math.atan2(target.x, target.z), 0.75);
    const pitch = clamp(Math.atan2(target.y, Math.hypot(target.x, target.z)), 0.4);
    const ease = state.motion ? 1 - Math.exp(-dt * 5) : 1;
    look.yaw += (yaw - look.yaw) * ease;
    look.pitch += (pitch - look.pitch) * ease;
    const headYaw = look.yaw * 0.55;
    const headPitch = look.pitch * 0.45;
    const facing = posed.multiply(turn(headPitch, headYaw));
    bones.Head.quaternion.copy(
      turnOf(bones.Head.parent).invert().multiply(facing.clone().multiply(headRest)),
    );
    bones.Head.updateMatrixWorld(true);
    const eyeTurn = facing.multiply(
      turn(clamp(look.pitch - headPitch, 0.17), clamp(look.yaw - headYaw, 0.33)),
    );
    const headInverse = turnOf(bones.Head).invert();
    for (const [eye, rest] of eyes) {
      eye.quaternion.copy(headInverse.clone().multiply(eyeTurn.clone().multiply(rest)));
    }
  }

  function draw(dt) {
    clock += dt;
    mixer.update(dt);
    moveFace(dt);
    moveGaze(dt);
    renderer.render(scene, camera);
  }

  // A still picture, for people who turned motion off.
  function drawStill() {
    waving = false;
    mixer.stopAllAction();
    clip = clips[LOOKS[state.activity].clip];
    clip.reset().play();
    draw(0);
  }

  let previous = 0;
  let counted = 0;
  let countFrom = 0;
  let slowSpells = 0;
  function measure(now, gap) {
    // A long gap means the page was paused, not slow.
    if (!countFrom || gap > 1000) {
      countFrom = now;
      counted = 0;
      return;
    }
    counted++;
    const span = now - countFrom;
    if (span < 2000) return;
    const fps = (counted * 1000) / span;
    if (fpsLabel) fpsLabel.textContent = `${Math.round(fps)} fps`;
    slowSpells = fps < MIN_FPS ? slowSpells + 1 : 0;
    if (slowSpells === 3) tell('slow');
    countFrom = now;
    counted = 0;
  }
  function frame(now) {
    const gap = previous ? now - previous : 0;
    previous = now;
    measure(now, gap);
    draw(Math.min(0.1, gap / 1000));
  }

  function apply() {
    const moving = state.motion && state.running;
    previous = 0;
    countFrom = 0;
    renderer.setAnimationLoop(moving ? frame : null);
    if (!state.motion) drawStill();
  }

  function resize() {
    const { clientWidth: width, clientHeight: height } = document.documentElement;
    if (!width || !height) return;
    renderer.setSize(width, height, false);
    camera.aspect = width / height;
    camera.updateProjectionMatrix();
    const shown = Math.max(VIEW.height, VIEW.width / camera.aspect);
    // Keep the top of her head in place when a narrow view shows more.
    const centre = VIEW.centre - (shown - VIEW.height) / 2;
    camera.position.set(0, centre, shown / 2 / Math.tan(Math.PI / 18));
    if (!state.motion) drawStill();
  }
  window.addEventListener('resize', resize);
  resize();

  window.avenelle = {
    set(next) {
      const before = state;
      state = { ...state, ...next };
      if (!LOOKS[state.activity]) state.activity = 'idle';
      if (next.greet && state.motion && state.activity === 'idle') {
        waving = true;
        play('Wave');
      } else if (before.activity !== state.activity) {
        waving = false;
        if (state.motion) play(LOOKS[state.activity].clip);
      }
      if (before.motion !== state.motion || before.running !== state.running) apply();
      else if (!state.motion) drawStill();
    },
  };
  draw(0);
  apply();
  tell('ready');
}

start().catch(() => tell('failed'));
