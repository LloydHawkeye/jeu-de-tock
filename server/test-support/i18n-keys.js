/**
 * Phrases françaises à traduire (clés du dictionnaire web/i18n/en.json), relevées dans le code :
 *   - client web : t('…'), textes fixes de index.html, textes des cartes, couleurs et équipes ;
 *   - moteur et serveur : messages du journal msg('…'), erreurs, messages de la table ({0} = nom) ;
 *   - jeu Godot : tr("…") et textes fixes de l'interface (_label, _button, .text = …, aides).
 * Utilisé par le test de couverture (server/test/i18n.test.js) ; lancé seul, affiche les phrases manquantes :
 *   node server/test-support/i18n-keys.js
 */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..');
const read = (rel) => fs.readFileSync(path.join(ROOT, rel), 'utf8');
const hasLetters = (s) => /\p{L}{2,}/u.test(s);

/** Chaînes JS/GDScript entre guillemets simples ou doubles (échappements \' \" \n gardés tels quels). */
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

/** Littéral de gabarit JS sans ${…} : t(`…`). */
function collectBackticks(src, prefix) {
  return [...src.matchAll(new RegExp(`${prefix}\\(\\s*\`([^\`$]*)\``, 'g'))].map((m) => m[1]);
}

function webKeys() {
  const keys = [];
  for (const f of ['web/js/app.js', 'web/js/cards.js', 'web/js/i18n.js']) {
    const src = read(f);
    keys.push(...collect(src, new RegExp(String.raw`\bt\(\s*${QUOTED}`, 'g')), ...collectBackticks(src, String.raw`\bt`));
  }
  // Textes des cartes (traduits au moment de l'affichage) : valeurs text, small, note, pill, ribbon, noms.
  const cards = read('web/js/cards.js');
  keys.push(...collect(cards, new RegExp(String.raw`\b(?:text|small|note|pill|ribbon):\s*${QUOTED}`, 'g')));
  const rankName = cards.match(/RANK_NAME = \{([^}]*)\}/)[1];
  keys.push(...collect(rankName, new RegExp(String.raw`:\s*${QUOTED}`, 'g')));
  const consts = read('web/js/constants.js');
  keys.push(...collect(consts, new RegExp(String.raw`name:\s*${QUOTED}`, 'g')));
  keys.push(...collect(consts.match(/TEAM_NAMES = \[([^\]]*)\]/)[1], new RegExp(QUOTED, 'g')));
  keys.push('facile', 'moyen', 'fort'); // niveaux des bots
  // Page : textes hors des blocs propres à une langue (data-lang), des scripts et des data-no-i18n.
  let html = read('web/index.html')
    .replace(/<div[^>]*data-lang="[^"]*"[^>]*>[\s\S]*?<\/div>\s*(?=<\/form>|<div[^>]*data-lang)/g, '')
    .replace(/<script[\s\S]*?<\/script>/g, '')
    .replace(/<head>[\s\S]*?<\/head>/, '');
  for (const m of html.matchAll(/>([^<>]+)</g)) {
    const s = m[1].replace(/&amp;/g, '&').trim();
    if (hasLetters(s)) keys.push(s);
  }
  for (const m of html.matchAll(/\b(?:placeholder|title|aria-label)="([^"]*)"/g)) if (hasLetters(m[1])) keys.push(m[1]);
  return keys;
}

/** Texte français composé par le serveur (`${nom} a rejoint la table.`) → modèle « {0} a rejoint la table. ». */
function templateOf(tpl) {
  let k = 0;
  return tpl.replace(/\$\{[^}]*\}/g, () => `{${k++}}`);
}

function serverKeys() {
  const keys = [];
  const engine = read('server/src/engine.js');
  keys.push(...collect(engine, new RegExp(String.raw`\bmsg\(\s*${QUOTED}`, 'g')));
  keys.push(...collect(engine, new RegExp(String.raw`new RuleError\(\s*${QUOTED}`, 'g')));
  // RuleError(cond ? 'a' : "b") : les deux branches.
  for (const m of engine.matchAll(/new RuleError\(([^;]*)\);/g)) keys.push(...collect(m[1], new RegExp(QUOTED, 'g')));
  const rooms = read('server/src/rooms.js');
  keys.push(...collect(rooms, new RegExp(String.raw`new UserError\(\s*${QUOTED}`, 'g')));
  keys.push(...collect(rooms, new RegExp(String.raw`message:\s*${QUOTED}`, 'g')));
  keys.push(...collect(rooms, new RegExp(String.raw`systemChat\(\s*${QUOTED}`, 'g')));
  for (const m of rooms.matchAll(/(?:systemChat|new UserError)\(\s*`([^`]*)`/g)) keys.push(templateOf(m[1]));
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
  }
  const room = read('godot/scripts/host/room.gd') + read('godot/scripts/host/rooms.gd');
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
  // Hors traduction : textes factices de la visite guidée de Godot (« %d pas », « exprès ») et marques BBCode.
  const all = [...webKeys(), ...serverKeys(), ...godotKeys()].filter((k) => hasLetters(k) && !/%d|\[color=/.test(k));
  return [...new Set(all)];
}

export function readDict(lang = 'en') {
  return JSON.parse(read(`web/i18n/${lang}.json`));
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
