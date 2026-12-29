// Un servidor de mentira para probar el lector de avisos (docs/avisos/PRUEBAS_ANDROID.md).
// Guarda por id, como el de verdad, y se puede dañar a propósito. No guarda nada en el disco.
//
//   node tool/servidor_avisos.mjs            escucha en el puerto 3777
//   curl localhost:3777                      qué ha llegado
//   curl -X POST localhost:3777/modo/pierde  cómo se porta desde ahora:
//
//   normal   guarda y lo dice
//   pierde   guarda y corta la conexión antes de responder
//   rompe    responde 422 si el lote trae un aviso que diga ROMPE
//   caido    responde 503
//   rechaza  responde 401: la credencial ya no sirve
//   reenvia  olvida todo lo que tenía y pide lo de la última hora
import { createServer } from 'node:http';

const PORT = 3777;
let mode = 'normal';
let resendSince = null;
let notices = new Map();
const beats = [];
const times = {}; // Cuántas veces llegó cada aviso.

const catalog = {
  version: 2,
  packages: ['com.nequi.MobileApp', 'com.nu.production', 'co.com.bbva.mb', 'com.davivienda.daviplataapp'],
  senders: ['85540', '890806'],
  senderNames: ['Bancolombia', 'Nequi'],
};

const read = async (req) => {
  let body = '';
  for await (const chunk of req) body += chunk;
  return body && JSON.parse(body);
};

createServer(async (req, res) => {
  const { pathname } = new URL(req.url, 'http://localhost');
  const path = decodeURIComponent(pathname);
  const send = (status, body) => {
    res.writeHead(status, { 'content-type': 'application/json' });
    res.end(JSON.stringify(body, null, path.startsWith('/v1') ? 0 : 2) + '\n');
  };

  if (path.startsWith('/modo/')) {
    mode = path.slice(6);
    if (mode === 'reenvia') {
      notices = new Map();
      resendSince = Date.now() - 3_600_000;
      mode = 'normal';
    }
    console.log(`— ${mode}${resendSince ? ', y pide lo de la última hora' : ''} —`);
    return send(200, { mode, resendSince });
  }
  if (!path.startsWith('/v1/capture/')) {
    const all = [...notices.values()];
    return send(200, { mode, total: all.length, repetidos: Object.values(times).filter((n) => n > 1).length, notices: all, beats: beats.slice(-3) });
  }

  const [, device] = /^Inti-Capture ([^.]+)\..+/.exec(req.headers.authorization ?? '') ?? [];
  if (!device) return send(401, { code: 'device_unknown' });
  const body = await read(req);
  if (mode === 'rechaza') return send(401, { code: 'device_unknown' });
  if (mode === 'caido') return send(503, { code: 'try_again' });
  const rest = { catalogVersion: catalog.version, resendSince };

  if (path.endsWith('/catalog')) return send(200, catalog);
  if (path.endsWith('/beat')) {
    beats.push(body);
    console.log('latido', JSON.stringify(body));
    return send(200, rest);
  }
  if (mode === 'rompe' && body.notices.some((n) => n.text?.includes('ROMPE'))) return send(422, { code: 'invalid_input' });
  for (const n of body.notices) {
    times[n.id] = (times[n.id] ?? 0) + 1;
    if (!notices.has(n.id)) console.log(`${notices.size + 1}. [${device}]`, n.source, n.app, n.sender ?? '', n.flags ?? '', '·', n.title ?? '', n.text ?? '', n.lines ?? '');
    notices.set(n.id, { entregadoPor: device, ...n });
  }
  if (mode === 'pierde') return req.socket.destroy();
  send(200, { received: body.notices.map((n) => n.id), ...rest });
}).listen(PORT, () => console.log(`Escuchando en http://localhost:${PORT}`));
