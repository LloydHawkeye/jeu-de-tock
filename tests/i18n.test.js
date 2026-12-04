import test from 'node:test';
import assert from 'node:assert/strict';
import { i18nKeys, readDict } from './support/i18n-keys.js';

/** Valeurs {0}, {1}… d'une phrase, triées. */
const slots = (s) => [...s.matchAll(/\{(\d+)\}/g)].map((m) => m[1]).sort().join(',');

test('anglais : chaque phrase du jeu (interface, moteur, parties hébergées, jeu en ligne) a sa traduction', () => {
  const dict = readDict('en');
  const missing = i18nKeys().filter((k) => !(k in dict));
  assert.deepEqual(missing, [], `phrases sans traduction dans godot/assets/i18n/en.json :\n${missing.join('\n')}`);
});

test('anglais : pas de traduction orpheline, mêmes valeurs {0}… que la phrase française', () => {
  const dict = readDict('en');
  const keys = new Set(i18nKeys());
  const orphans = Object.keys(dict).filter((k) => !keys.has(k));
  assert.deepEqual(orphans, [], `traductions qui ne servent plus :\n${orphans.join('\n')}`);
  for (const [fr, en] of Object.entries(dict)) {
    assert.ok(typeof en === 'string' && en.trim() !== '', `traduction vide : ${fr}`);
    assert.equal(slots(en), slots(fr), `valeurs {n} différentes : « ${fr} » → « ${en} »`);
  }
});
