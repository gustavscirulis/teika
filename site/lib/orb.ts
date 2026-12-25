/**
 * The app's Veil orb, ported to WebGL2.
 *
 * `field_vertex` and `particle_fragment` in `teika/Particles.metal` are reproduced
 * line for line below, minus device tilt and touch, which this decorative canvas
 * does not receive. `VeilMotion` is the app's own motion model from
 * `Shared/OrbSimulation.swift`. Every grain is a pure function of its index and the
 * clock, so there are no vertex buffers: the shader hashes `gl_VertexID`.
 */
import { QUIET_ORB, WEB_ORB, blendOrb, type OrbConfig } from './orbConfig';

/** `OrbSimulation.presenceTau`. */
const PRESENCE_TAU = 0.6;

/** Slower than 25 fps. Above the 30 fps that low-power modes impose on purpose. */
const SLOW_FRAME = 0.04;
const MIN_SHARE = 0.25;
/** The moment held for reduced motion, where the folds are open and even. */
const STATIC_PHASE = 4;

const FIELD_VERTEX = `#version 300 es
precision highp float;
precision highp int;

uniform vec4 uMotion;   // clock, recording transition, voice level, syllable accent
uniform vec4 uShape;    // radius, folds, dispersion, particle size
uniform vec4 uView;     // aspect, short edge in pixels, drift
uniform vec4 uLight;    // exposure, twinkle, expansion, glow

out float vBrightness;

float seed01(uint x) {
  x ^= x >> 16;
  x *= 0x7feb352du;
  x ^= x >> 15;
  x *= 0x846ca68bu;
  x ^= x >> 16;
  return float(x >> 8) * (1.0 / 16777216.0);
}

vec2 rotate2(vec2 p, float a) {
  float c = cos(a), s = sin(a);
  return vec2(c * p.x - s * p.y, s * p.x + c * p.y);
}

void main() {
  const float tau = 6.2831853;
  uint i = uint(gl_VertexID);
  float t = uMotion.x, live = uMotion.y, voice = uMotion.z, accent = uMotion.w;
  float wave = uShape.y;
  float drift = uView.z;

  float a = seed01(i * 7u + 1u) * tau;
  float v = seed01(i * 7u + 2u);
  float h = seed01(i * 7u + 3u);
  float k = seed01(i * 7u + 4u);
  float dust = pow(seed01(i * 7u + 5u), 9.0);
  float sparkle = seed01(i * 7u + 6u);
  vec2 wander = vec2(cos(t * 0.41 + k * tau), sin(t * 0.53 + h * tau));

  // Pleated veil rolled into a torus, with counter-rotating folds.
  float b = tau * v;
  float lane = mix(b, round(b * 6.0) / 6.0, 0.965);
  a += t * (0.23 + 0.045 * cos(lane));
  float bend = sin(2.0 * a - t * 0.37) + 0.45 * sin(3.0 * a + t * 0.69);
  float twist = lane + 1.55 * bend + t * 0.4;
  float pleat = sin(5.0 * a + 3.0 * lane - t * 1.15);
  float width = 0.28 + 0.055 * sin(3.0 * a + t * 0.4) + wave * 0.33;
  float r = 0.715 + width * cos(twist) + 0.065 * bend + 0.05 * pleat;
  r += wave * (0.35 * sin(4.0 * a - 1.6 * t + lane) + 0.25 * cos(7.0 * a + t));
  // A brief crest travels through the filaments on a new syllable.
  float crest = sin(6.0 * a + 2.0 * lane - 3.2 * t);
  r += accent * (0.035 + 0.032 * crest);

  vec3 pos = vec3(r * cos(a), r * sin(a), width * sin(twist) + 0.29 * bend);
  pos.yz = rotate2(pos.yz, 0.47 + 0.18 * sin(0.35 * t) - 0.33 * live);
  pos.xy = rotate2(pos.xy, -0.5 + 0.12 * t);
  float light = 0.64 + 0.55 * pow(abs(cos(twist)), 3.0) + 0.35 * pleat;
  light *= 1.0 + accent * (0.18 + 0.36 * crest);
  pos.xy += wander * (0.002 + dust * (0.31 + 0.15 * live)) * uShape.z * drift;
  pos.xy *= 1.0 + 0.09 * pos.z;
  vec2 p = pos.xy * uShape.x;

  float depth = clamp(0.65 + 0.58 * pos.z, 0.15, 1.2);
  float glint = pow(k, 16.0);
  float size = (1.0 + 1.35 * h + 1.8 * glint) * uShape.w * (0.7 + 0.45 * depth);
  float flash = 1.0 + uLight.y * (0.24 + 0.76 * live) * sin(t * (1.2 + h) + sparkle * tau);
  light *= (0.285 + 0.29 * glint) * depth * flash * (1.0 - 0.75 * dust);
  if (i % 29u == 0u) {
    p += wander * (0.09 + 0.84 * v * v) * drift;
    light = (0.08 + 0.4 * glint) * (1.0 - v * 0.8) * flash;
    size *= 1.35;
  }
  size *= 1.48;
  if (i % 5u == 0u) {
    size *= 4.5;
    light *= 0.064 * uLight.w;
  }

  // Keep the veil circular whichever way the viewport runs.
  float aspect = uView.x;
  p *= vec2(min(1.0, 1.0 / aspect), min(aspect, 1.0));
  gl_Position = vec4(p, 0.0, 1.0);
  gl_PointSize = clamp(size * uView.y / 1170.0 * (1.0 + voice * uLight.z * 0.32), 1.0, 32.0);
  vBrightness = light * uLight.x;
}`;

const PARTICLE_FRAGMENT = `#version 300 es
precision highp float;

in float vBrightness;
uniform vec3 uColor;
uniform float uFalloff;
out vec4 fragColor;

void main() {
  vec2 uv = gl_PointCoord * 2.0 - 1.0;
  float r2 = dot(uv, uv);
  if (r2 > 1.0) discard;
  float a = exp(-r2 * uFalloff) * vBrightness;
  fragColor = vec4(uColor * a, a);
}`;

function compile(gl: WebGL2RenderingContext, type: number, source: string) {
  const shader = gl.createShader(type)!;
  gl.shaderSource(shader, source);
  gl.compileShader(shader);
  if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS)) {
    const log = gl.getShaderInfoLog(shader);
    gl.deleteShader(shader);
    throw new Error(`orb shader: ${log}`);
  }
  return shader;
}

function link(gl: WebGL2RenderingContext, vs: string, fs: string) {
  const program = gl.createProgram()!;
  gl.attachShader(program, compile(gl, gl.VERTEX_SHADER, vs));
  gl.attachShader(program, compile(gl, gl.FRAGMENT_SHADER, fs));
  gl.linkProgram(program);
  if (!gl.getProgramParameter(program, gl.LINK_STATUS)) {
    throw new Error(`orb program: ${gl.getProgramInfoLog(program)}`);
  }
  return program;
}

const mix = (a: number, b: number, t: number) => a + (b - a) * t;

/** `VeilMotion`: one phase clock, a fast voice for syllables and a slow body for phrases. */
class VeilMotion {
  phase = 0;
  voice = 0;
  body = 0;
  live = 0;
  private transition = 0;

  step(dt: number, recording: boolean, input: number, cfg: OrbConfig) {
    const follow = (current: number, target: number, seconds: number) =>
      current + (target - current) * (1 - Math.exp(-dt / Math.max(seconds, 0.001)));
    this.transition = follow(this.transition, recording ? 1 : 0, recording ? 0.16 : 0.38);
    this.live = this.transition * this.transition * (3 - 2 * this.transition);
    const target = recording ? Math.min(1, Math.max(0, input * cfg.sensitivity)) : 0;
    this.voice = follow(
      this.voice,
      target,
      target > this.voice ? cfg.speechAttack : cfg.speechDecay,
    );
    this.body = follow(this.body, this.voice, 0.23);
    this.phase +=
      dt * (mix(cfg.idleSpeed, cfg.recordingSpeed, this.live) + this.body * cfg.speechBoost);
  }

  particleCount(cfg: OrbConfig) {
    return Math.min(
      140000,
      Math.floor(120000 * cfg.density + 52000 * cfg.voiceDensity * this.body),
    );
  }
}

export type OrbDriver = {
  /** 0 = silent, ~1 = speaking. Smoothed with the app's attack/decay. */
  level: number;
  /** 0 = `OrbConfig.quiet`, 1 = the shipped config. */
  presence: number;
  /** The recording state, exactly as `isActive` is in the app. */
  active: boolean;
};

export type OrbHandle = { destroy(): void };

/**
 * Mounts the orb on `canvas` and drives it from whatever `read()` returns each
 * frame. Returns null when WebGL2 is unavailable, so the caller can leave its
 * static fallback in place.
 */
export function mountOrb(
  canvas: HTMLCanvasElement,
  read: () => OrbDriver,
  options: { staticFrame?: boolean } = {},
): OrbHandle | null {
  const gl = canvas.getContext('webgl2', {
    alpha: false,
    antialias: false,
    depth: false,
    stencil: false,
    powerPreference: 'low-power',
  });
  if (!gl) return null;

  let program: WebGLProgram;
  try {
    program = link(gl, FIELD_VERTEX, PARTICLE_FRAGMENT);
  } catch {
    return null;
  }

  // No attributes, but WebGL still wants a vertex array of our own bound.
  const vao = gl.createVertexArray()!;
  const uniform = (name: string) => gl.getUniformLocation(program, name);
  const u = {
    motion: uniform('uMotion'),
    shape: uniform('uShape'),
    view: uniform('uView'),
    light: uniform('uLight'),
    color: uniform('uColor'),
    falloff: uniform('uFalloff'),
  };

  gl.disable(gl.DEPTH_TEST);
  gl.enable(gl.BLEND);
  gl.blendFunc(gl.ONE, gl.ONE); // additive, as in the Metal pipeline descriptor
  gl.clearColor(0.04, 0.04, 0.05, 1);

  let width = 0;
  let height = 0;
  function resize() {
    // Cap the device pixel ratio: tens of thousands of additive sprites at DPR 3
    // is a lot of overdraw for a background too soft to show the difference.
    const dpr = Math.min(window.devicePixelRatio || 1, 2);
    const w = Math.max(1, Math.round(canvas.clientWidth * dpr));
    const h = Math.max(1, Math.round(canvas.clientHeight * dpr));
    if (w === width && h === height) return;
    width = w;
    height = h;
    canvas.width = w;
    canvas.height = h;
    gl!.viewport(0, 0, w, h);
  }

  const veil = new VeilMotion();
  if (options.staticFrame) veil.phase = STATIC_PHASE;
  let smoothedPresence: number | null = null;
  // Halved on a device that cannot keep up; see `shedLoad`.
  let share = 1;
  let slowFrames = 0;
  let last = performance.now() / 1000;
  let raf = 0;
  let running = true;

  // The app draws this many grains on a known GPU; a browser may be on anything.
  // Indices are hashed, so any prefix is an even sample of the whole veil.
  function shedLoad(elapsed: number) {
    slowFrames = elapsed > SLOW_FRAME ? slowFrames + 1 : Math.max(0, slowFrames - 1);
    if (slowFrames < 20 || share <= MIN_SHARE) return;
    share /= 2;
    slowFrames = 0;
  }

  function frame(nowMs: number) {
    if (!running) return;
    const gl2 = gl!;
    resize();

    const now = nowMs / 1000;
    const elapsed = Math.max(0, now - last);
    const dt = Math.min(elapsed, 1 / 30);
    last = now;
    if (!options.staticFrame) shedLoad(elapsed);

    const driver = read();

    const presence =
      smoothedPresence === null
        ? driver.presence
        : smoothedPresence +
          (driver.presence - smoothedPresence) * (1 - Math.exp(-dt / PRESENCE_TAU));
    smoothedPresence = presence;
    const cfg: OrbConfig = blendOrb(QUIET_ORB, WEB_ORB, presence);

    veil.step(options.staticFrame ? 0 : dt, driver.active, driver.level, cfg);
    const { phase, live, voice, body } = veil;

    // `VeilMotion.uniforms`.
    const accent = Math.min(1, Math.max(0, voice - body) * 2.4) * cfg.accentGain;
    const radius = cfg.cloudScale * (0.44 + 0.023 * live + 0.09 * cfg.breathGain * body);
    const wave = mix(cfg.idleWave, cfg.recordingWave * (0.55 + voice), live);
    const exposure = cfg.idleBrightness + voice * cfg.brightnessGain;

    gl2.clear(gl2.COLOR_BUFFER_BIT);
    gl2.useProgram(program);
    gl2.bindVertexArray(vao);
    gl2.uniform4f(u.motion, phase, live, voice, accent);
    gl2.uniform4f(u.shape, radius, wave, cfg.spread, cfg.sizeScale * 1.87);
    gl2.uniform4f(u.view, width / height, Math.min(width, height), cfg.driftAmount / 4.15, 0);
    // Fewer grains, each brighter, keeps the veil's overall light where it was.
    gl2.uniform4f(u.light, exposure / share, cfg.twinkleAmount, cfg.sizeExpand, cfg.filamentGlow);
    gl2.uniform3f(u.color, 1, 1, 1);
    gl2.uniform1f(u.falloff, cfg.falloff);
    gl2.drawArrays(gl2.POINTS, 0, Math.floor(veil.particleCount(cfg) * share));
    gl2.bindVertexArray(null);

    // Reduced motion gets one composed frame: the veil is present, it just
    // does not move. Re-rendering only on resize keeps that true.
    if (!options.staticFrame) raf = requestAnimationFrame(frame);
  }

  function onResize() {
    if (options.staticFrame) {
      resize();
      frame(performance.now());
    }
  }

  // Submitting GPU work for an off-screen canvas is pure battery burn, the same
  // reasoning as `OrbMTKView.updateActivity`.
  function onVisibility() {
    if (options.staticFrame) return;
    if (document.hidden) {
      running = false;
      cancelAnimationFrame(raf);
    } else if (!running) {
      running = true;
      last = performance.now() / 1000;
      raf = requestAnimationFrame(frame);
    }
  }

  window.addEventListener('resize', onResize, { passive: true });
  document.addEventListener('visibilitychange', onVisibility);
  raf = requestAnimationFrame(frame);

  return {
    destroy() {
      running = false;
      cancelAnimationFrame(raf);
      window.removeEventListener('resize', onResize);
      document.removeEventListener('visibilitychange', onVisibility);
      gl.deleteVertexArray(vao);
      gl.deleteProgram(program);
    },
  };
}
