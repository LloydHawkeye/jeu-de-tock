import test from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync, spawn } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { playFullOnlineGame } from '../test-support/online-scenario.js';

/**
 * Tests du jeu Godot (godot/), lancés seulement si la variable GODOT donne le chemin de Godot 4.6 :
 *   GODOT="C:\...\Godot_v4.6-stable_win64_console.exe" npm test
 */
const GODOT = process.env.GODOT;
const skip = !GODOT && 'variable GODOT non définie';
const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..');
const project = path.join(root, 'godot');

function runGodotScript(script, args = []) {
  return execFileSync(GODOT, ['--headless', '--path', project, '-s', script, '--', ...args], {
    encoding: 'utf8',
    stdio: ['ignore', 'pipe', 'pipe'],
    timeout: 300_000,
  });
}

test('Godot : le moteur GDScript joue exactement comme le moteur JS', { skip }, () => {
  const traces = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'tock-')), 'traces.json');
  execFileSync(process.execPath, [path.join(project, 'tests', 'make_traces.mjs'), traces], { stdio: 'pipe' });
  assert.match(runGodotScript('res://tests/engine_check.gd', [`--traces=${traces}`]), / 0 écart\(s\)/);
});

test('Godot : lecture des liens d’invitation collés', { skip }, () => {
  assert.match(runGodotScript('res://tests/address_check.gd'), / 0 erreur\(s\)/);
});

test('Godot : explications quand le tunnel cloudflared ne s’ouvre pas', { skip }, () => {
  assert.match(runGodotScript('res://tests/tunnel_check.gd'), / 0 erreur\(s\)/);
});

test('Godot héberge : partie en ligne complète contre le jeu Godot', { skip }, async (t) => {
  const port = 3700 + Math.floor(Math.random() * 200);
  const proc = spawn(GODOT, ['--headless', '--path', project, '--', '--host-only', `--port=${port}`, '--bot-delay=1', '--grace-ms=200'], {
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  t.after(() => {
    // Sous Windows, l'exécutable « console » lance le vrai Godot : on arrête tout l'arbre.
    if (process.platform === 'win32') spawn('taskkill', ['/PID', String(proc.pid), '/T', '/F'], { stdio: 'ignore' });
    else proc.kill();
  });
  const base = await new Promise((resolve, reject) => {
    let out = '';
    const timer = setTimeout(() => reject(new Error(`Godot ne répond pas :\n${out}`)), 60_000);
    proc.stdout.on('data', (d) => {
      out += d;
      const m = out.match(/http:\/\/localhost:(\d+)/);
      if (m) {
        clearTimeout(timer);
        resolve(`http://127.0.0.1:${m[1]}`);
      }
    });
    proc.on('exit', (code) => reject(new Error(`Godot s'est arrêté (code ${code}) :\n${out}`)));
  });
  await playFullOnlineGame(t, base);
});
