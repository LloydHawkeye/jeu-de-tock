/**
 * Jouer par Internet sans hébergement : lance le serveur ET un tunnel Cloudflare (cloudflared).
 *
 *   npm run online
 *
 * Affiche le lien à envoyer aux joueurs web et l'adresse à mettre dans le client Godot.
 * L'adresse change à chaque lancement (tunnel « rapide » gratuit, sans compte).
 */
import { spawn } from 'node:child_process';
import { pathToFileURL } from 'node:url';
import { createTockServer } from './server.js';

/** Extrait l'adresse publique du tunnel d'une ligne de journal de cloudflared. */
export function extractTunnelUrl(text) {
  const m = String(text).match(/https:\/\/[a-z0-9-]+\.trycloudflare\.com/i);
  return m ? m[0] : null;
}

async function main() {
  const port = Number(process.env.PORT) || 3000;
  const app = createTockServer();
  try {
    await app.listen(port);
  } catch (err) {
    if (err.code === 'EADDRINUSE') {
      console.error(`Le port ${port} est déjà utilisé (le serveur tourne peut-être déjà).`);
      console.error(`Arrête-le, ou ouvre seulement le tunnel : cloudflared tunnel --url http://localhost:${port}`);
    } else console.error(err);
    process.exit(1);
  }
  console.log(`Serveur Tock lancé : http://localhost:${port}`);
  console.log('Ouverture du tunnel Cloudflare… (quelques secondes)');

  const bin = process.env.CLOUDFLARED || 'cloudflared';
  const tunnel = spawn(bin, ['tunnel', '--no-autoupdate', '--url', `http://localhost:${port}`], {
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  let shown = false;
  const onData = (buf) => {
    const url = extractTunnelUrl(buf);
    if (!url || shown) return;
    shown = true;
    console.log('\n==============================================================');
    console.log('  Partie en ligne prête !');
    console.log(`  Joueurs web  : ${url}`);
    console.log(`  Client Godot : ${url.replace(/^https:/, 'wss:')}/ws   (champ « Serveur »)`);
    console.log('  Laisse cette fenêtre ouverte pendant la partie (Ctrl+C pour arrêter).');
    console.log('==============================================================\n');
  };
  tunnel.stdout.on('data', onData);
  tunnel.stderr.on('data', onData);
  tunnel.on('error', (err) => {
    if (err.code === 'ENOENT') {
      console.error('cloudflared est introuvable. Installe-le avec : winget install --id Cloudflare.cloudflared');
      console.error(`Le serveur reste disponible en local sur http://localhost:${port}`);
    } else console.error('Erreur cloudflared :', err.message);
  });
  tunnel.on('exit', (code) => {
    if (code) console.error(`cloudflared s'est arrêté (code ${code}).`);
  });

  const stop = () => {
    tunnel.kill();
    app.close().then(() => process.exit(0));
  };
  process.on('SIGINT', stop);
  process.on('SIGTERM', stop);
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) main();
