// Petits effets sonores synthétisés (aucun fichier audio nécessaire).
let ctx = null;
let enabled = true;
try {
  enabled = localStorage.getItem('tock.sound') !== 'off';
} catch {
  /* stockage indisponible */
}

export const isSoundEnabled = () => enabled;
export function setSoundEnabled(on) {
  enabled = on;
  try {
    localStorage.setItem('tock.sound', on ? 'on' : 'off');
  } catch {
    /* ignore */
  }
}

/** À appeler lors d'un clic : les navigateurs exigent un geste pour démarrer l'audio. */
export function unlockAudio() {
  if (!enabled) return;
  try {
    ctx ??= new (window.AudioContext || window.webkitAudioContext)();
    if (ctx.state === 'suspended') ctx.resume();
  } catch {
    /* pas d'audio */
  }
}

function tone(freq, dur, { type = 'sine', vol = 0.07, at = 0 } = {}) {
  const t0 = ctx.currentTime + at;
  const osc = ctx.createOscillator();
  const gain = ctx.createGain();
  osc.type = type;
  osc.frequency.setValueAtTime(freq, t0);
  gain.gain.setValueAtTime(0.0001, t0);
  gain.gain.exponentialRampToValueAtTime(vol, t0 + 0.012);
  gain.gain.exponentialRampToValueAtTime(0.0001, t0 + dur);
  osc.connect(gain).connect(ctx.destination);
  osc.start(t0);
  osc.stop(t0 + dur + 0.02);
}

export function sfx(name) {
  if (!enabled || !ctx || ctx.state !== 'running') return;
  switch (name) {
    case 'turn':
      tone(660, 0.14);
      tone(990, 0.2, { at: 0.12 });
      break;
    case 'hop':
      tone(540, 0.05, { vol: 0.025 });
      break;
    case 'capture':
      tone(300, 0.12, { type: 'square', vol: 0.04 });
      tone(160, 0.22, { type: 'square', vol: 0.04, at: 0.08 });
      break;
    case 'swap':
      tone(440, 0.1, { type: 'triangle' });
      tone(660, 0.1, { type: 'triangle', at: 0.09 });
      break;
    case 'home':
      tone(784, 0.12, { type: 'triangle' });
      tone(1046, 0.18, { type: 'triangle', at: 0.1 });
      break;
    case 'win':
      [523, 659, 784, 1046, 1318].forEach((f, i) => tone(f, 0.28, { type: 'triangle', vol: 0.08, at: i * 0.13 }));
      break;
    default:
      break;
  }
}
