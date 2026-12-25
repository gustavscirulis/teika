/**
 * A transcription of the Veil fields in `Shared/OrbConfig.swift`. The shipped iOS
 * values are the source of truth; anything the web changes is in `WEB_ORB` alone.
 */
export type OrbConfig = {
  idleSpeed: number;
  recordingSpeed: number;
  speechBoost: number;
  sensitivity: number;
  speechAttack: number;
  speechDecay: number;
  accentGain: number;
  filamentGlow: number;
  spread: number;
  idleWave: number;
  recordingWave: number;

  density: number;
  cloudScale: number;
  sizeScale: number;
  falloff: number;
  idleBrightness: number;
  driftAmount: number;
  twinkleAmount: number;

  voiceDensity: number;
  breathGain: number;
  brightnessGain: number;
  sizeExpand: number;
};

/** `OrbConfig()`. */
const DEFAULT_ORB: OrbConfig = {
  idleSpeed: 0.14,
  recordingSpeed: 0.9,
  speechBoost: 1.65,
  sensitivity: 1.35,
  speechAttack: 0.045,
  speechDecay: 0.18,
  accentGain: 1.0,
  filamentGlow: 0.9,
  spread: 2.05,
  idleWave: 0.025,
  recordingWave: 0.19,

  density: 0.7,
  cloudScale: 1.5,
  sizeScale: 0.6,
  falloff: 2.0,
  idleBrightness: 1.1,
  driftAmount: 4.15,
  twinkleAmount: 0.35,

  voiceDensity: 0.5,
  breathGain: 0.64,
  brightnessGain: 0.2,
  sizeExpand: 0.5,
};

/** `OrbConfig.veil` — what the app ships on iPhone and iPad. */
export const VEIL_ORB: OrbConfig = {
  ...DEFAULT_ORB,
  density: 0.6,
  cloudScale: 1.76,
  falloff: 1.8,
  driftAmount: 6,
};

/**
 * The web's own attenuation. In the app the veil answers a voice the user can
 * hear; here nobody is speaking, so the same speeds read as restless. It turns
 * at about a third of the app's pace, swells with phrases rather than syllables,
 * and is lit lower because its rims pass behind copy. The shape is untouched.
 */
export const WEB_ORB: OrbConfig = {
  ...VEIL_ORB,
  recordingSpeed: 0.3,
  speechBoost: 0.4,
  speechAttack: 0.25,
  speechDecay: 0.6,
  accentGain: 0.4,
  idleBrightness: 0.8,
  brightnessGain: 0.1,
};

/** `OrbConfig.quiet` — the orb before the speech model exists. */
export const QUIET_ORB: OrbConfig = {
  ...DEFAULT_ORB,
  density: 0.3,
  idleBrightness: 0.6,
};

/** `OrbConfig.blend` — linear interpolation across every numeric field. */
export function blendOrb(a: OrbConfig, b: OrbConfig, t: number): OrbConfig {
  const out = { ...b };
  for (const key of Object.keys(b) as (keyof OrbConfig)[]) {
    out[key] = a[key] + (b[key] - a[key]) * t;
  }
  return out;
}
