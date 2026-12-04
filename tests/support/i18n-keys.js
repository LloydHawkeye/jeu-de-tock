/**
 * Phrases françaises à traduire (clés du dictionnaire godot/assets/i18n/en.json), relevées dans le code du jeu :
 *   - interface : tr("…"), _t("…"), L.t("…") et textes fixes (_label, _button, .text = …, aides) ;
 *   - moteur (scripts/host/engine.gd) : messages du journal msg("…") et coups refusés ;
 *   - parties hébergées (room.gd, rooms.gd) et jeu en ligne (online/) : messages de la table et erreurs.
 * Utilisé par le test de couverture (tests/i18n.test.js) ; lancé seul, affiche les phrases manquantes :
 *   node tests/support/i18n-keys.js
 */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..');
const read = (rel) => fs.readFileSync(path.join(ROOT, rel), 'utf8');
const hasLetters = (s) => /\p{L}{2,}/u.test(s);

/** Chaînes GDScript entre guillemets simples ou doubles (échappements \' \" \n gardés tels quels). */
const QUOTED = String.raw`(?:'((?:\\.|[^'\\])*)'|"((?:\\.|[^"\\])*)")`;
const unescape = (s) => s.replace(/\\n/g, '\n').replace(/\\(['"\\])/g, '$1');

function collect(src, re) {
  const out = [];
  for (const m of src.matchAll(re)) {
    const raw = m.slice(1).find((x) => x !== undefined);
    if (raw !== undefined) out.push(unescape(raw));
  }
  return out;
}

/** Moteur de règles : messages du journal msg("…") et coups refusés (return "Phrase…" ou return "…" if … else "…"). */
function engineKeys() {
  const engine = read('godot/scripts/host/engine.gd');
  const keys = collect(engine, new RegExp(String.raw`\bmsg\(\s*${QUOTED}`, 'g'));
  const refusal = new RegExp(String.raw`\breturn\s+${QUOTED}(?:\s+if\b[^\n]*\belse\s+${QUOTED})?`, 'g');
  for (const m of engine.matchAll(refusal)) {
    for (const raw of m.slice(1)) if (raw !== undefined && /^\p{Lu}.* /u.test(raw)) keys.push(unescape(raw));
  }
  return keys;
}

function godotKeys() {
  const keys = [];
  const files = ['godot/scripts/main.gd', 'godot/scripts/tock_data.gd', 'godot/scripts/card_view.gd', 'godot/scripts/board_view.gd'];
  for (const f of files) {
    if (!fs.existsSync(path.join(ROOT, f))) continue;
    const src = read(f);
    // tr("…") et L.t("…") : phrases traduites explicitement (textes composés).
    keys.push(...collect(src, new RegExp(String.raw`(?:\btr|\b_t|\bL\.t)\(\s*${QUOTED}`, 'g')));
    // Textes fixes de l'interface, traduits automatiquement par Godot.
    keys.push(...collect(src, new RegExp(String.raw`\b(?:_label|_button|_section|_option_row|_title)\(\s*${QUOTED}`, 'g')));
    keys.push(...collect(src, new RegExp(String.raw`\.(?:text|tooltip_text|placeholder_text|title)\s*=\s*${QUOTED}`, 'g')));
    // Listes de choix : _option_row("…", ["a", "b"]) et add_item("…").
    for (const m of src.matchAll(/_option_row\([^[\n]*\[([^\]\n]*)\]/g)) keys.push(...collect(m[1], new RegExp(QUOTED, 'g')));
    keys.push(...collect(src, new RegExp(String.raw`add_item\(\s*${QUOTED}`, 'g')));
    // Confirmations : _confirm("titre", "explication", "bouton", action) ; fin de l'hébergement : notify_closed("…").
    for (const m of src.matchAll(/\b_confirm\(([^\n]*)\)/g)) keys.push(...collect(m[1], new RegExp(QUOTED, 'g')));
    keys.push(...collect(src, new RegExp(String.raw`\bnotify_closed\(\s*${QUOTED}`, 'g')));
    // Lignes d'invitation : _invite_row(parent, "titre", "bouton", "quoi").
    for (const m of src.matchAll(/_invite_row\(\w+,([^)\n]*)\)/g)) keys.push(...collect(m[1], new RegExp(QUOTED, 'g')));
    // Texte au choix : x.text = "a" if … else ("b" if … else "c").
    for (const m of src.matchAll(/\.text\s*=\s*"[^"\n]*"\s+if\b[^\n]*/g)) keys.push(...collect(m[0], new RegExp(QUOTED, 'g')));
    // Listes traduites à l'affichage : couleurs, équipes, noms des cartes, niveaux des bots, tailles des cartes.
    for (const m of src.matchAll(/^const (?:SEAT_NAMES|TEAM_NAMES|RANK_NAME|BOT_LEVELS|CARD_SIZES) := ([^\n]*)/gm)) {
      keys.push(...collect(m[1].replace(/"[A-Z0-9]{1,2}":/g, ''), new RegExp(QUOTED, 'g')));
    }
    // Faces des cartes dessinées par le jeu : "text", "small", "note", "pill", "ribbon".
    keys.push(...collect(src, new RegExp(String.raw`"(?:text|small|note|pill|ribbon)":\s*${QUOTED}`, 'g')));
  }
  const room = read('godot/scripts/host/room.gd') + read('godot/scripts/host/rooms.gd');
  // Erreurs envoyées aux joueurs : {"t": "error", "message": "…"}.
  keys.push(...collect(room, new RegExp(String.raw`"message":\s*${QUOTED}`, 'g')));
  for (const m of room.matchAll(new RegExp(String.raw`(?:return|system_chat\()\s*${QUOTED}`, 'g'))) {
    const raw = m.slice(1).find((x) => x !== undefined);
    if (raw) keys.push(unescape(raw).replace(/%s|%d/g, (() => { let k = 0; return () => `{${k++}}`; })()));
  }
  // Jeu en ligne : messages d'erreur (error = "…", _fail("…"), {"error": "…"}), traduits par le jeu à l'affichage.
  const online = ['godot/scripts/online/online.gd', 'godot/scripts/online/eos_backend.gd']
    .filter((f) => fs.existsSync(path.join(ROOT, f)))
    .map(read)
    .join('\n');
  for (const m of online.matchAll(new RegExp(String.raw`(?:\berror\s*=|\b_fail\(|"error":|\bnotify_closed\()\s*${QUOTED}`, 'g'))) {
    const raw = m.slice(1).find((x) => x !== undefined);
    if (raw) keys.push(unescape(raw).replace(/%s|%d/g, (() => { let k = 0; return () => `{${k++}}`; })()));
  }
  return keys;
}

/** Toutes les phrases à traduire, sans doublons, avec au moins un mot. */
export function i18nKeys() {
  // Hors traduction : textes factices de la visite guidée (« %d pas », « exprès ») et marques BBCode.
  const all = [...engineKeys(), ...godotKeys()].filter((k) => hasLetters(k) && !/%d|\[color=/.test(k));
  return [...new Set(all)];
}

export function readDict(lang = 'en') {
  return JSON.parse(read(`godot/assets/i18n/${lang}.json`));
}

if (process.argv[1] && fileURLToPath(import.meta.url) === path.resolve(process.argv[1])) {
  let dict = {};
  try {
    dict = readDict('en');
  } catch {
    /* pas encore de dictionnaire */
  }
  const missing = i18nKeys().filter((k) => !(k in dict));
  if (process.argv.includes('--json')) console.log(JSON.stringify(missing, null, 1));
  else for (const k of missing) console.log(k);
  console.error(`${missing.length} phrase(s) sans traduction`);
}
