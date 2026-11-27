/**
 * Rendu des cartes. Par défaut les cartes sont dessinées par le jeu avec leur pouvoir écrit dessus.
 * Si des images sont déposées dans web/assets/cards/ (voir CARTES.md), elles sont utilisées à la place :
 *   7H.png (carte précise) > 7.png (toutes les couleurs) > dessin du jeu ; dos : back.png
 * Jokers (variante) : JKR (rouge) et JKB (noir) ; images JKR.png / JKB.png, ou JK.png / JOKER.png pour les deux.
 */
export const RANK_NAME = { A: 'As', J: 'Valet', Q: 'Dame', K: 'Roi', JK: 'Joker' };
export const RANK_CORNER = { A: 'A', J: 'V', Q: 'D', K: 'R', JK: '★' };
export const SUIT_SYMBOL = { S: '♠', H: '♥', D: '♦', C: '♣' };
const RED = new Set(['H', 'D', 'R']); // R : joker rouge

const ICON_SWAP =
  '<svg viewBox="0 0 64 64" class="c-icon" aria-hidden="true"><path d="M10 22h36l-9-9M54 42H18l9 9" fill="none" stroke="currentColor" stroke-width="7" stroke-linecap="round" stroke-linejoin="round"/></svg>';

/**
 * Pouvoir affiché sur chaque carte (même texte que dans CARTES.md).
 * big : symbole central · pill : pastille (sortie) · ribbon : bandeau · text/small : description.
 */
export const CARD_POWERS = {
  A: { big: '+1', pill: 'SORTIR', text: 'Sortir un pion', small: 'ou avancer de 1' },
  2: { big: '+2', text: 'Avancer de 2' },
  3: { big: '+3', text: 'Avancer de 3' },
  4: { big: '−4', text: 'Reculer de 4' },
  5: { big: '+5', text: 'Avancer de 5' },
  6: { big: '+6', text: 'Avancer de 6' },
  7: { big: '+7', ribbon: 'MANGE TOUT', text: 'Avancer de 7', small: 'divisible entre tes pions' },
  8: { big: '+8', text: 'Avancer de 8' },
  9: { big: '+9', text: 'Avancer de 9' },
  10: { big: '+10', text: 'Avancer de 10' },
  J: { icon: ICON_SWAP, pill: 'ÉCHANGE', text: 'Échanger', small: 'un de tes pions avec un autre pion' },
  Q: { big: '+12', text: 'Avancer de 12' },
  K: { big: '+13', pill: 'SORTIR', text: 'Sortir un pion', small: 'ou avancer de 13' },
  JK: { big: '+18', ribbon: 'PIOCHE + REJOUE', text: 'Sortir un pion', small: 'ou avancer de 18', note: 'puis pioche une carte et rejoue' },
};

export const rankOf = (id) => id.slice(0, -1);
export const suitOf = (id) => id.slice(-1);
export function cardName(id) {
  const r = rankOf(id);
  return `${RANK_NAME[r] ?? r} ${SUIT_SYMBOL[suitOf(id)] ?? ''}`.trim();
}
export function powerText(id) {
  const p = CARD_POWERS[rankOf(id)];
  if (!p) return '';
  const t = [p.text, p.small].filter(Boolean).join(' ');
  return p.note ? `${t}, ${p.note}` : t;
}

// ------------------------------------------------------------ images personnalisées
const images = new Map();
/** Nombre d'images de cartes chargées (la main est redessinée quand il change). */
export const cardImageCount = () => images.size;
const ALIASES = { ROI: 'K', DAME: 'Q', VALET: 'J', AS: 'A', DOS: 'BACK', JOKER: 'JK' };

export async function loadCardImages(httpBase = '') {
  try {
    const res = await fetch(`${httpBase}/api/cards`, { cache: 'no-cache' });
    if (!res.ok) return;
    const { base, files } = await res.json();
    for (const f of files) {
      let key = f.replace(/\.[^.]+$/, '').toUpperCase();
      const m = key.match(/^(ROI|DAME|VALET|AS|DOS|JOKER)(.?)$/);
      if (m) key = ALIASES[m[1]] + m[2];
      images.set(key, `${httpBase}${base}${encodeURIComponent(f)}`);
    }
  } catch {
    /* pas d'images : cartes dessinées */
  }
}

function imageFor(id) {
  return images.get(id.toUpperCase()) ?? images.get(rankOf(id).toUpperCase()) ?? null;
}

/** Crée l'élément DOM d'une carte. */
export function renderCard(id, { back = false } = {}) {
  const el = document.createElement('div');
  el.className = 'card';
  if (back) {
    const img = images.get('BACK');
    el.classList.add(img ? 'has-img' : 'back');
    if (img) el.style.backgroundImage = `url("${img}")`;
    return el;
  }
  const r = rankOf(id);
  const s = suitOf(id);
  el.dataset.card = id;
  const img = imageFor(id);
  if (img) {
    el.classList.add('has-img');
    el.style.backgroundImage = `url("${img}")`;
    el.title = `${cardName(id)} — ${powerText(id)}`;
    return el;
  }
  const p = CARD_POWERS[r] ?? { big: r, text: '' };
  if (RED.has(s)) el.classList.add('red');
  if (r === '7') el.classList.add('seven');
  if (r === 'JK') el.classList.add('joker');
  const corner = `<b>${RANK_CORNER[r] ?? r}</b><i>${SUIT_SYMBOL[s] ?? ''}</i>`;
  el.innerHTML = `
    <div class="c-corner tl">${corner}</div>
    ${p.icon ?? `<div class="c-big">${p.big}</div>`}
    ${p.pill ? `<div class="pill">${p.pill}</div>` : ''}
    ${p.ribbon ? `<div class="ribbon">${p.ribbon}</div>` : ''}
    <div class="c-text"><strong>${p.text}</strong>${p.small ? `<small>${p.small}</small>` : ''}</div>
    <div class="c-corner br">${corner}</div>`;
  el.title = `${cardName(id)} — ${powerText(id)}`;
  return el;
}
