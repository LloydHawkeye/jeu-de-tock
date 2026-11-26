// Constantes du plateau — doivent correspondre à server/src/engine.js.
export const SEATS = 4;
export const PAWNS = 4;
export const SEG = 18;
export const TRACK = 72;
export const HOME_SIZE = 4;
export const PIEU_REL = TRACK - 2;
export const BASE = -1;
export const HOME = 100;

export const startOf = (s) => s * SEG;
export const pieuOf = (s) => (s * SEG + PIEU_REL) % TRACK;
export const partnerOf = (s) => (s + 2) % SEATS;
export const teamOf = (s) => s % 2;
export const isTrack = (p) => p >= 0 && p < TRACK;
export const isHome = (p) => p >= HOME;

export const SEAT_COLORS = [
  { name: 'Rouge', main: '#e5484d', light: '#ff9a9c', dark: '#7f1a1f' },
  { name: 'Bleu', main: '#3b82f6', light: '#9cc3ff', dark: '#1b3a86' },
  { name: 'Jaune', main: '#f5c211', light: '#ffe58a', dark: '#7c5f00' },
  { name: 'Vert', main: '#22b067', light: '#86e8b4', dark: '#0c5530' },
];
export const TEAM_NAMES = ['Rouge & Jaune', 'Bleu & Vert'];
