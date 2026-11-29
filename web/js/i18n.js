/**
 * Langues du jeu : le français est écrit dans le code ; les autres langues viennent d'un dictionnaire
 * « phrase française → traduction » (web/i18n/en.json), partagé avec le jeu Godot.
 *
 *   t('Au tour de {0}…', nom)   phrase dans la langue choisie (absente du dictionnaire : reste en français)
 *   tm(m)                       message du serveur : message structuré {tpl, args} (journal) ou texte français
 *                               déjà composé (erreurs, messages de la table), reconnu grâce aux modèles {0}
 *   translatePage()             textes fixes de la page (retenus en français au premier appel)
 */
export const LANGS = Object.freeze({ fr: 'Français', en: 'English' });

let lang = 'fr';
let dict = {};
/** Modèles avec valeurs ({0}…) : [expression, numéros des valeurs dans l'ordre, modèle]. */
let patterns = [];

export const getLang = () => lang;

/** Langue par défaut : celle du navigateur (français ou anglais). */
export const defaultLang = () => ((navigator.language || 'fr').toLowerCase().startsWith('fr') ? 'fr' : 'en');

const escapeRe = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

/** Charge la langue (le dictionnaire est servi à côté de la page). */
export async function setLang(l) {
  lang = Object.hasOwn(LANGS, l) ? l : 'fr';
  dict = {};
  if (lang !== 'fr') {
    try {
      const res = await fetch(new URL(`i18n/${lang}.json`, document.baseURI), { cache: 'no-cache' });
      if (res.ok) dict = await res.json();
    } catch {
      dict = {};
    }
  }
  patterns = Object.keys(dict)
    .filter((k) => /\{\d+\}/.test(k))
    .map((k) => [
      new RegExp(`^${k.split(/\{\d+\}/).map(escapeRe).join('([\\s\\S]+?)')}$`),
      [...k.matchAll(/\{(\d+)\}/g)].map((x) => Number(x[1])),
      k,
    ]);
  document.documentElement.lang = lang;
}

const fill = (s, args) => s.replace(/\{(\d+)\}/g, (all, k) => (args[k] !== undefined ? String(args[k]) : all));

/** Phrase dans la langue choisie ; {0}, {1}… sont remplacés par les valeurs. */
export function t(s, ...args) {
  return fill(lang === 'fr' ? s : (dict[s] ?? s), args);
}

/** Texte français déjà composé (avec ses valeurs) : traduit si un modèle du dictionnaire le reconnaît. */
function translateComposed(s) {
  if (lang === 'fr' || !s) return s;
  if (dict[s] !== undefined) return dict[s];
  for (const [re, nums, k] of patterns) {
    const m = re.exec(s);
    if (!m) continue;
    const args = [];
    nums.forEach((n, i) => (args[n] = m[i + 1]));
    return fill(dict[k], args);
  }
  return s;
}

/** Message du serveur, dans la langue choisie (les {pN} restent : le client y met les noms). */
export function tm(m) {
  if (m === null || m === undefined) return '';
  if (typeof m !== 'object') return translateComposed(String(m));
  const args = (m.args || []).map((a) => (a !== null && typeof a === 'object' ? tm(a) : String(a)));
  return fill(lang === 'fr' ? m.tpl : (dict[m.tpl] ?? m.tpl), args);
}

// ------------------------------------------------------------------ textes fixes de la page
const ATTRS = ['placeholder', 'title', 'aria-label'];
const original = new WeakMap(); // nœud texte → texte français ; élément → {attribut: texte français}
let scanned = false;

function scan(root) {
  const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT, {
    acceptNode: (n) =>
      n.parentElement?.closest('script, style, [data-lang], [data-no-i18n]') || !/\p{L}/u.test(n.nodeValue)
        ? NodeFilter.FILTER_REJECT
        : NodeFilter.FILTER_ACCEPT,
  });
  for (let n = walker.nextNode(); n; n = walker.nextNode()) original.set(n, n.nodeValue);
  for (const el of root.querySelectorAll(ATTRS.map((a) => `[${a}]`).join(','))) {
    if (el.closest('[data-lang], [data-no-i18n]')) continue;
    const o = {};
    for (const a of ATTRS) if (el.hasAttribute(a)) o[a] = el.getAttribute(a);
    original.set(el, o);
  }
  nodes = [...document.querySelectorAll('*')].filter((el) => original.has(el));
  texts = [];
  const w2 = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
  for (let n = w2.nextNode(); n; n = w2.nextNode()) if (original.has(n)) texts.push(n);
}
let nodes = [];
let texts = [];

/**
 * Traduit les textes fixes de la page (titres, boutons, aides). Le premier appel retient leur texte français :
 * il doit avoir lieu avant que le jeu n'écrive ses propres textes dans la page.
 */
export function translatePage() {
  if (!scanned) {
    scan(document.body);
    scanned = true;
  }
  const tr = (s) => {
    const core = s.trim();
    const out = t(core);
    return out === core ? s : s.replace(core, out);
  };
  for (const n of texts) if (n.isConnected) n.nodeValue = tr(original.get(n));
  for (const el of nodes) {
    if (!el.isConnected) continue;
    for (const [a, v] of Object.entries(original.get(el))) el.setAttribute(a, tr(v));
  }
  for (const el of document.querySelectorAll('[data-lang]')) el.hidden = el.dataset.lang !== lang;
  document.title = t('Tock! — Les petits chevaux canadiens');
}
