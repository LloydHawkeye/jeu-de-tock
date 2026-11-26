import test from 'node:test';
import assert from 'node:assert/strict';
import { createTockServer } from '../src/server.js';
import { extractTunnelUrl, tunnelFailureReason } from '../src/online.js';
import { playFullOnlineGame } from '../test-support/online-scenario.js';

test('npm run online : repère l’adresse publique dans le journal de cloudflared', () => {
  const line =
    '2026-11-26T10:00:00Z INF |  https://tomato-river-gentle-sample.trycloudflare.com                                |';
  assert.equal(extractTunnelUrl(line), 'https://tomato-river-gentle-sample.trycloudflare.com');
  assert.equal(extractTunnelUrl('2026-11-26T10:00:00Z INF Starting tunnel'), null);
  assert.equal(
    extractTunnelUrl('ERR failed to request quick Tunnel: Post "https://api.trycloudflare.com/tunnel": dial tcp'),
    null,
  );
});

test('npm run online : explique pourquoi le tunnel ne s’ouvre pas', () => {
  const busy = tunnelFailureReason(
    'INF Requesting new quick Tunnel on trycloudflare.com...\nfailed to request quick Tunnel: Post "https://api.trycloudflare.com/tunnel": context deadline exceeded (Client.Timeout exceeded while awaiting headers)',
  );
  assert.match(busy.text, /^Le service gratuit/);
  assert.equal(busy.transient, true);
  assert.equal(tunnelFailureReason("failed to unmarshal quick Tunnel: invalid character 'e'").transient, true);
  assert.match(tunnelFailureReason('dial tcp: lookup api.trycloudflare.com: no such host').text, /connexion Internet/);
  assert.equal(tunnelFailureReason('').transient, false);
  assert.match(tunnelFailureReason('Incorrect Usage. flag provided but not defined').text, /^cloudflared : Incorrect/);
});

/**
 * TOCK_SERVER_URL=http://127.0.0.1:3100 : rejoue ce test contre un autre serveur déjà lancé
 * (par exemple une adresse cloudflared). test/godot.test.js le joue contre le jeu Godot en hôte.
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
