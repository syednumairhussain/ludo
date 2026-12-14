/**
 * Generates the small WAV sound set used by the Flutter app.
 *
 * The files are synthesised from scratch so the repository carries no
 * third-party audio licences. Run with `npm run sound:assets` from the
 * backend package; the output goes to `app/assets/sounds`.
 */
import { mkdirSync, writeFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const sampleRate = 22_050;
const here = dirname(fileURLToPath(import.meta.url));
const outputDir = resolve(here, '../../app/assets/sounds');

type Sample = (t: number, index: number) => number;

function envelope(t: number, duration: number, attack = 0.008, release = 0.06): number {
  const inGain = attack <= 0 ? 1 : Math.min(1, t / attack);
  const outGain = release <= 0 ? 1 : Math.min(1, Math.max(0, (duration - t) / release));
  return inGain * outGain;
}

function sine(frequency: number, phase = 0): (t: number) => number {
  return (t) => Math.sin(2 * Math.PI * frequency * t + phase);
}

function sweep(from: number, to: number, duration: number): (t: number) => number {
  return (t) => {
    const progress = Math.min(1, t / duration);
    const frequency = from + (to - from) * progress;
    return Math.sin(2 * Math.PI * frequency * t);
  };
}

function noise(seed = 1): (t: number, index: number) => number {
  let state = seed >>> 0;
  return (_t, _index) => {
    state = (state * 1_664_525 + 1_013_904_223) >>> 0;
    return (state / 0xffff_ffff) * 2 - 1;
  };
}

function render(duration: number, sample: Sample, gain = 0.6): Float32Array {
  const length = Math.max(1, Math.floor(duration * sampleRate));
  const buffer = new Float32Array(length);
  for (let i = 0; i < length; i++) {
    const t = i / sampleRate;
    buffer[i] = sample(t, i) * gain;
  }
  return buffer;
}

function mix(...layers: Array<{ buffer: Float32Array; gain?: number }>): Float32Array {
  const length = Math.max(...layers.map((l) => l.buffer.length));
  const out = new Float32Array(length);
  for (const layer of layers) {
    const gain = layer.gain ?? 1;
    for (let i = 0; i < layer.buffer.length; i++) out[i] += layer.buffer[i] * gain;
  }
  return out;
}

function addNote(
  out: Float32Array,
  frequency: number,
  start: number,
  duration: number,
  gain: number,
  wave: (t: number) => number = sine(frequency),
): void {
  const from = Math.floor(start * sampleRate);
  const length = Math.floor(duration * sampleRate);
  for (let i = 0; i < length && from + i < out.length; i++) {
    const t = i / sampleRate;
    const env = Math.min(1, t / 0.01) * Math.min(1, (duration - t) / 0.08);
    out[from + i] += wave(t) * gain * env;
  }
}

function fade(buffer: Float32Array, seconds = 0.02): Float32Array {
  const length = Math.min(buffer.length, Math.floor(seconds * sampleRate));
  for (let i = 0; i < length; i++) {
    const gain = i / length;
    buffer[i] *= gain;
    buffer[buffer.length - 1 - i] *= gain;
  }
  return buffer;
}

function toWav(buffer: Float32Array): Buffer {
  const channels = 1;
  const bytesPerSample = 2;
  const dataSize = buffer.length * bytesPerSample;
  const output = Buffer.alloc(44 + dataSize);
  output.write('RIFF', 0, 'ascii');
  output.writeUInt32LE(36 + dataSize, 4);
  output.write('WAVE', 8, 'ascii');
  output.write('fmt ', 12, 'ascii');
  output.writeUInt32LE(16, 16);
  output.writeUInt16LE(1, 20);
  output.writeUInt16LE(channels, 22);
  output.writeUInt32LE(sampleRate, 24);
  output.writeUInt32LE(sampleRate * channels * bytesPerSample, 28);
  output.writeUInt16LE(channels * bytesPerSample, 32);
  output.writeUInt16LE(16, 34);
  output.write('data', 36, 'ascii');
  output.writeUInt32LE(dataSize, 40);
  for (let i = 0; i < buffer.length; i++) {
    const clamped = Math.max(-1, Math.min(1, buffer[i]));
    output.writeInt16LE(Math.round(clamped * 32_767), 44 + i * 2);
  }
  return output;
}

function write(name: string, buffer: Float32Array): void {
  writeFileSync(resolve(outputDir, `${name}.wav`), toWav(fade(buffer, 0.01)));
  const seconds = (buffer.length / sampleRate).toFixed(2);
  console.log(`  ${name}.wav  ${seconds}s`);
}

mkdirSync(outputDir, { recursive: true });
console.log(`Writing sounds to ${outputDir}`);

// Interface tap: a very short, quiet click.
write(
  'tap',
  render(
    0.055,
    (t) => sweep(1200, 700, 0.055)(t) * envelope(t, 0.055, 0.002, 0.03),
    0.35,
  ),
);

// Dice: filtered noise bursts like a die landing on a table.
{
  const duration = 0.36;
  const rattle = noise(7);
  write(
    'dice',
    render(
      duration,
      (t) => {
        const hit1 = Math.max(0, 1 - Math.abs(t - 0.03) * 40) * rattle(t, 0);
        const hit2 = Math.max(0, 1 - Math.abs(t - 0.13) * 28) * rattle(t, 0) * 0.8;
        const hit3 = Math.max(0, 1 - Math.abs(t - 0.24) * 22) * rattle(t, 0) * 0.6;
        const body = Math.sin(2 * Math.PI * 220 * t) * Math.max(0, 1 - t / 0.2) * 0.18;
        return (hit1 + hit2 + hit3) * 0.55 + body;
      },
      0.5,
    ),
  );
}

// Token move: a short rising blip.
write(
  'move',
  render(
    0.13,
    (t) => sweep(520, 940, 0.13)(t) * envelope(t, 0.13, 0.005, 0.05),
    0.45,
  ),
);

// Capture: a descending thud with a little noise.
{
  const duration = 0.32;
  const hiss = noise(19);
  write(
    'capture',
    render(
      duration,
      (t) => {
        const tone = sweep(720, 160, duration)(t) * envelope(t, duration, 0.004, 0.12);
        const grit = hiss(t, 0) * Math.max(0, 1 - t / 0.12) * 0.3;
        return tone * 0.8 + grit;
      },
      0.55,
    ),
  );
}

// A token reaches home: three quick notes.
{
  const duration = 0.42;
  const buffer = new Float32Array(Math.floor(duration * sampleRate));
  addNote(buffer, 660, 0, 0.18, 0.5);
  addNote(buffer, 880, 0.1, 0.18, 0.5);
  addNote(buffer, 1100, 0.2, 0.2, 0.45);
  write('finish', buffer);
}

// Victory fanfare.
{
  const duration = 1.15;
  const buffer = new Float32Array(Math.floor(duration * sampleRate));
  const notes: Array<[number, number]> = [
    [523.25, 0],
    [659.25, 0.14],
    [783.99, 0.28],
    [1046.5, 0.42],
  ];
  for (const [frequency, start] of notes) {
    addNote(buffer, frequency, start, 0.42, 0.36);
    addNote(buffer, frequency / 2, start, 0.42, 0.12);
  }
  addNote(buffer, 783.99, 0.72, 0.4, 0.25);
  addNote(buffer, 1046.5, 0.86, 0.28, 0.3);
  write('win', buffer);
}

// Defeat: a short descending phrase.
{
  const duration = 0.85;
  const buffer = new Float32Array(Math.floor(duration * sampleRate));
  const notes: Array<[number, number]> = [
    [392, 0],
    [329.63, 0.2],
    [261.63, 0.4],
    [196, 0.6],
  ];
  for (const [frequency, start] of notes) {
    addNote(buffer, frequency, start, 0.34, 0.32);
    addNote(buffer, frequency / 2, start, 0.34, 0.1);
  }
  write('lose', buffer);
}

// Your turn: a two-note signal.
{
  const duration = 0.3;
  const buffer = new Float32Array(Math.floor(duration * sampleRate));
  addNote(buffer, 587.33, 0, 0.12, 0.4);
  addNote(buffer, 880, 0.12, 0.16, 0.4);
  write('turn', buffer);
}

// Error: a low, clipped buzz.
write(
  'error',
  render(
    0.3,
    (t) => {
      const square = Math.sign(Math.sin(2 * Math.PI * 170 * t));
      return square * envelope(t, 0.3, 0.005, 0.1);
    },
    0.22,
  ),
);

// Background music: a quiet eight-second loop over four chords.
{
  const duration = 8;
  const buffer = new Float32Array(Math.floor(duration * sampleRate));
  const chords: number[][] = [
    [220, 261.63, 329.63], // Am
    [174.61, 220, 261.63], // F
    [130.81, 164.81, 196], // C
    [196, 246.94, 293.66], // G
  ];
  const chordLength = 2;
  chords.forEach((chord, index) => {
    const start = index * chordLength;
    for (const frequency of chord) {
      // Slow pad.
      const from = Math.floor(start * sampleRate);
      const length = Math.floor(chordLength * sampleRate);
      for (let i = 0; i < length; i++) {
        const t = i / sampleRate;
        const env = Math.min(1, t / 0.4) * Math.min(1, (chordLength - t) / 0.5);
        buffer[from + i] += Math.sin(2 * Math.PI * frequency * t) * 0.045 * env;
      }
    }
    // Soft arpeggio on top.
    chord.forEach((frequency, noteIndex) => {
      addNote(buffer, frequency * 2, start + noteIndex * 0.5, 0.38, 0.035);
    });
  });
  write('music', buffer);
}

console.log('Done.');
