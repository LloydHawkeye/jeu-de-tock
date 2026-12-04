import test from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync, spawn } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { playFullOnlineGame, playAbsentPlayer } from './support/online-scenario.js';

/**
 * Tests du jeu Godot (godot/). Il faut le chemin de Godot 4.6 dans la variable GODOT :
 *   $env:GODOT = "C:\...\Godot_v4.6-stable_win64_console.exe"; npm test
 */
const GODOT = process.env.GODOT;
const skip = !GODOT && 'variable GODOT non définie';
const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const project = path.join(root, 'godot');

/** Journal de Godot à part : les tests n'effacent pas les journaux du jeu (Godot n'en garde que quelques-uns). */
let logs = 0;
const logDir = GODOT ? fs.mkdtempSync(path.join(os.tmpdir(), 'tock-journal-')) : '';
const logFile = () => ['--log-file', path.join(logDir, `${++logs}.log`)];

function runGodotScript(script, args = []) {
  return execFileSync(GODOT, ['--headless', ...logFile(), '--path', project, '-s', script, '--', ...args], {
    encoding: 'utf8',
    stdio: ['ignore', 'pipe', 'pipe'],
    timeout: 300_000,
  });
}

// Sans Godot, presque rien n'est testé : c'est un échec, pas un simple oubli.
test('Godot : la variable GODOT donne le chemin de Godot 4.6', () => {
  assert.ok(GODOT, 'définis GODOT (chemin de Godot_v4.6-stable_win64_console.exe) pour tester le jeu');
  assert.ok(fs.existsSync(GODOT), `Godot introuvable : ${GODOT}`);
});

test('Godot : règles du jeu et choix des bots (tests/rules_check.gd)', { skip, timeout: 300_000 }, () => {
  let out;
  try {
    out = runGodotScript('res://tests/rules_check.gd');
  } catch (e) {
    assert.fail(`${e.stdout ?? ''}${e.stderr ?? ''}`.slice(-4000));
  }
  assert.match(out, / 0 échec\(s\)/, out.slice(-3000));
});

test('Godot : lecture des liens d’invitation collés', { skip }, () => {
  assert.match(runGodotScript('res://tests/address_check.gd'), / 0 erreur\(s\)/);
});

test('Godot : textes légaux lus et découpés (français et anglais)', { skip }, () => {
  assert.match(runGodotScript('res://tests/legal_check.gd'), / 0 erreur\(s\)/);
});

test('Godot : changer de langue en cours de partie change les cartes de la main', { skip, timeout: 120_000 }, () => {
  const out = execFileSync(GODOT, ['--headless', ...logFile(), '--path', project, '--', '--autotest', '--host', '--lang=fr', '--bot-delay=1', '--check-lang'], {
    encoding: 'utf8',
    stdio: ['ignore', 'pipe', 'pipe'],
    timeout: 110_000,
  });
  assert.match(out, /fin \(0\) : langue changée en partie/, out.slice(-2000));
});

/**
 * Jeu en ligne par Epic Online Services : il faut Internet, l'extension EOSG et les identifiants du jeu
 * (godot/scripts/online/eos_credentials.gd). Lancés seulement avec TOCK_EOS=1 en plus de GODOT.
 */
const skipEos = skip || (!process.env.TOCK_EOS && 'variable TOCK_EOS non définie (jeu en ligne : Internet et identifiants Epic)');

/** Lance le jeu Godot (sans fenêtre) et rend sa sortie au fil de l'eau. */
function startGodot(t, args) {
  const proc = spawn(GODOT, ['--headless', ...logFile(), '--path', project, '--', ...args], { stdio: ['ignore', 'pipe', 'pipe'] });
  const log = { text: '' };
  proc.stdout.on('data', (d) => (log.text += d));
  proc.stderr.on('data', (d) => (log.text += d));
  const done = new Promise((resolve) => proc.on('exit', resolve));
  t.after(() => {
    if (proc.exitCode !== null) return;
    if (process.platform === 'win32') spawn('taskkill', ['/PID', String(proc.pid), '/T', '/F'], { stdio: 'ignore' });
    else proc.kill();
  });
  return { proc, log, done };
}

async function waitFor(log, re, ms) {
  const t0 = Date.now();
  while (Date.now() - t0 < ms) {
    const m = log.text.match(re);
    if (m) return m;
    await new Promise((r) => setTimeout(r, 300));
  }
  throw new Error(`attendu ${re} :\n${log.text.slice(-3000)}`);
}

test('Godot en ligne (EOS) : connexion, annonce, recherche par code et liste publique', { skip: skipEos, timeout: 180_000 }, () => {
  // Une scène (et pas « -s ») : il faut les autoloads de l'extension EOSG et d'Online.
  const out = execFileSync(GODOT, ['--headless', ...logFile(), '--path', project, 'res://tests/online_smoke.tscn'], {
    encoding: 'utf8',
    stdio: ['ignore', 'pipe', 'pipe'],
    timeout: 170_000,
  });
  assert.match(out, /Jeu en ligne \(EOS\) : 0 erreur\(s\)/, out.slice(-3000));
});

test('Godot en ligne (EOS) : un jeu héberge, un autre rejoint par le code et joue', { skip: skipEos, timeout: 300_000 }, async (t) => {
  const host = startGodot(t, ['--autotest', '--online-host=private', '--wait-humans=2', '--name=Hote', '--moves=12', '--bot-delay=1', '--eos-cache=test-hote']);
  const [, code] = await waitFor(host.log, /partie en ligne créée : ([A-Z0-9]{5})/, 90_000);
  const guest = startGodot(t, ['--autotest', `--online-join=${code}`, '--name=Invite', '--moves=3', '--eos-cache=test-invite']);
  await waitFor(guest.log, /partie en ligne \w+ trouvée/, 60_000);
  await waitFor(guest.log, /coup 3 :/, 200_000);
  await waitFor(guest.log, /fin \(0\)/, 30_000);
  assert.match(host.log.text, /partie créée : /);
});

test('Godot en ligne (EOS) : l’hôte retourne à l’accueil et arrête, l’invité est prévenu et revient à l’accueil', { skip: skipEos, timeout: 300_000 }, async (t) => {
  const host = startGodot(t, ['--autotest', '--online-host=private', '--wait-humans=2', '--name=Hote', '--stop-after=2', '--bot-delay=1', '--eos-cache=test-hote']);
  const [, code] = await waitFor(host.log, /partie en ligne créée : ([A-Z0-9]{5})/, 90_000);
  const guest = startGodot(t, ['--autotest', `--online-join=${code}`, '--name=Invite', '--moves=40', '--eos-cache=test-invite']);
  await waitFor(host.log, /fin \(0\) : hébergement arrêté/, 200_000);
  await waitFor(guest.log, /hébergement arrêté par l'hôte : L'hôte a arrêté la partie\./, 30_000);
  assert.doesNotMatch(guest.log.text, /ouverte ailleurs/);
});

test('Godot en ligne (EOS) : l’hôte quitte son salon, retour à l’accueil (pas de salon fantôme)', { skip: skipEos, timeout: 120_000 }, () => {
  const out = execFileSync(GODOT, ['--headless', ...logFile(), '--path', project, '--', '--autotest', '--online-host=private', '--leave-lobby', '--name=Hote', '--eos-cache=test-hote'], {
    encoding: 'utf8',
    stdio: ['ignore', 'pipe', 'pipe'],
    timeout: 110_000,
  });
  assert.match(out, /fin \(0\) : retour à l'accueil/, out.slice(-2000));
});

/** Un hôte et un invité en ligne ; l'invité subit une panne décrite par `fault`. */
async function onlineWithFault(t, hostArgs, fault) {
  const host = startGodot(t, ['--autotest', '--online-host=private', '--wait-humans=2', '--name=Hote', '--moves=400', '--bot-delay=1', '--eos-cache=test-hote', ...hostArgs]);
  const [, code] = await waitFor(host.log, /partie en ligne créée : ([A-Z0-9]{5})/, 90_000);
  const guest = startGodot(t, ['--autotest', `--online-join=${code}`, '--name=Invite', '--moves=400', '--eos-cache=test-invite', ...fault]);
  return { host, guest };
}
const movesOf = (p) => (p.log.text.match(/coup \d+ :/g) || []).length;
async function moreMoves(p, n, ms) {
  const from = movesOf(p);
  const t0 = Date.now();
  while (movesOf(p) < from + n) {
    if (Date.now() - t0 > ms) throw new Error(`partie bloquée : ${movesOf(p) - from} coup(s) en ${ms} ms\n${p.log.text.slice(-2000)}`);
    await new Promise((r) => setTimeout(r, 200));
  }
}

test('Godot en ligne (EOS) : un coup perdu dans une coupure se rejoue, la partie continue', { skip: skipEos, timeout: 200_000 }, async (t) => {
  const { guest } = await onlineWithFault(t, [], ['--lose-act=2']);
  await waitFor(guest.log, /coup perdu exprès/, 100_000);
  await moreMoves(guest, 3, 60_000);
});

test('Godot en ligne (EOS) : un invité muet à son tour est remplacé, la partie continue', { skip: skipEos, timeout: 200_000 }, async (t) => {
  const { host, guest } = await onlineWithFault(t, ['--grace-ms=3000'], ['--mute-after=2']);
  await waitFor(guest.log, /connexion muette/, 100_000);
  await waitFor(host.log, /joueur muet depuis/, 30_000);
  await moreMoves(host, 6, 40_000);
});

test('Godot en ligne (EOS) : le jeu d’un invité est tué, relancé, et il retrouve sa place', { skip: skipEos, timeout: 240_000 }, async (t) => {
  const { host, guest } = await onlineWithFault(t, ['--grace-ms=8000'], ['--client-id=test-invite-relance']);
  await waitFor(guest.log, /coup 2 :/, 100_000);
  const code = guest.log.text.match(/partie en ligne (\w{5}) trouvée/)[1];
  if (process.platform === 'win32') execFileSync('taskkill', ['/PID', String(guest.proc.pid), '/T', '/F'], { stdio: 'ignore' });
  else guest.proc.kill('SIGKILL');
  await moreMoves(host, 3, 90_000); // remplacé en attendant
  const back = startGodot(t, ['--autotest', `--online-join=${code}`, '--name=Invite', '--moves=400', '--eos-cache=test-invite', '--client-id=test-invite-relance']);
  await moreMoves(back, 3, 90_000); // il joue : c'est donc bien sa place
});

test('Godot en ligne (EOS) : un invité muet un moment se reconnecte et rejoue', { skip: skipEos, timeout: 200_000 }, async (t) => {
  const { guest } = await onlineWithFault(t, [], ['--mute-after=2', '--mute-ms=14000']);
  await waitFor(guest.log, /connexion muette/, 100_000);
  await moreMoves(guest, 4, 80_000);
});

test('Godot héberge sur le réseau local : partie complète jouée par WebSocket', { skip }, async (t) => {
  const port = 3700 + Math.floor(Math.random() * 200);
  const proc = spawn(GODOT, ['--headless', ...logFile(), '--path', project, '--', '--host-only', `--port=${port}`, '--bot-delay=1', '--grace-ms=200'], {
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
  await playAbsentPlayer(t, base);
});
