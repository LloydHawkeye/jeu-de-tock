import test from 'node:test';
import assert from 'node:assert/strict';
import { createTockServer } from '../src/server.js';
import { playFullOnlineGame, playAbsentPlayer } from '../test-support/online-scenario.js';

/**
 * TOCK_SERVER_URL=http://127.0.0.1:3100 : rejoue ce test contre un autre serveur déjà lancé
 * (par exemple celui de jouer-en-local.bat). test/godot.test.js le joue contre le jeu Godot en hôte.
 */
test('partie complète en ligne : room privée, 2 humains + 2 bots, reconnexion, pilote auto', async (t) => {
  let base = process.env.TOCK_SERVER_URL?.replace(/\/$/, '');
  if (!base) {
    const app = createTockServer({ botDelay: 1, sevenStepDelay: 1, exchangeDelay: 1, graceMs: 200, logger: { error() {} } });
    const port = await app.listen(0, '127.0.0.1');
    t.after(() => app.close());
    base = `http://127.0.0.1:${port}`;
  }
  await playFullOnlineGame(t, base);
});

test('joueur absent : délai de retour, coup en double, remplacement par un bot', async (t) => {
  const app = createTockServer({ botDelay: 1, sevenStepDelay: 1, exchangeDelay: 1, graceMs: 200, logger: { error() {} } });
  const port = await app.listen(0, '127.0.0.1');
  t.after(() => app.close());
  await playAbsentPlayer(t, `http://127.0.0.1:${port}`);
});
