// Emülatörde denemek için sahte televizyonlar (PC'de çalışır; emülatör 10.0.2.2 olarak görür).
//   node deneme/sahte-tv.mjs hj|tizen|lg|atv|roku
// hj: 2014 Samsung gibi davranır; uygulama başına yalnız SON eşleşmeyi tutar (iki telefon sorunu).
//     GET http://127.0.0.1:8001/durum → { pin, eslesmeSayisi, tuslar, ret }   POST /baska-telefon → eşleşmeyi düşürür
import http from 'node:http';
import https from 'node:https';
import tls from 'node:tls';
import { createHash } from 'node:crypto';
import { sunucuMerhaba, sunucuOnay, komutSifrele, komutCoz } from '../eski-web/js/adaptor/sifreli-kripto.js';
import { WB_ANAHTAR, DONUSUM_ANAHTARI, ACIK_ANAHTAR, OZEL_ANAHTAR, ASAL } from '../eski-web/js/adaptor/sifreli-anahtarlar.js';
import { cbcSifrele, ecbSifrele, aesDonusum3 } from '../eski-web/js/kripto/aes.js';
import { sha1 } from '../eski-web/js/kripto/sha1.js';
import { baytHex, hexBayt, birlestir, metinBayt, u32be } from '../eski-web/js/kripto/yardimci.js';
import { sertifikaUret, pem } from '../eski-web/js/kripto/sertifika.js';
import { coz, cercevele, ayikla, metin } from '../eski-web/js/protobuf.js';

const IP = process.env.BAG || '127.0.0.1'; // BAG=0.0.0.0: ağdan erişilir
const tur = process.argv[2] || 'hj';
const log = (...a) => console.log(new Date().toISOString().slice(11, 19), ...a);
const govdeOku = (q) => new Promise((t) => { let s = ''; q.on('data', (d) => { s += d; }); q.on('end', () => t(s)); });

// Küçük WebSocket sunucusu
function wsBagla(sunucu, acildi) {
  sunucu.on('upgrade', (q, s) => {
    s.write('HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: '
      + createHash('sha1').update(q.headers['sec-websocket-key'] + '258EAFA5-E914-47DA-95CA-C5AB0DC85B11').digest('base64') + '\r\n\r\n');
    const ws = { mesaj() {}, kapandi() {}, gonder(m) {
      const b = Buffer.from(m); const n = b.length;
      const bas = n < 126 ? Buffer.from([0x81, n]) : Buffer.from([0x81, 126, n >> 8, n & 255]);
      s.write(Buffer.concat([bas, b]));
    }, kapat() { s.end(); } };
    let t = Buffer.alloc(0);
    s.on('data', (d) => {
      t = Buffer.concat([t, d]);
      while (t.length >= 6) {
        let n = t[1] & 127; let i = 2;
        if (n === 126) { n = t.readUInt16BE(2); i = 4; }
        if (t.length < i + 4 + n) break;
        const g = Buffer.from(t.subarray(i + 4, i + 4 + n)); for (let k = 0; k < n; k++) g[k] ^= t[i + (k & 3)];
        const op = t[0] & 15; t = t.subarray(i + 4 + n);
        if (op === 1) ws.mesaj(g.toString()); else if (op === 8) s.end();
      }
    });
    s.on('error', () => {}); s.on('close', () => ws.kapandi());
    acildi(ws, q);
  });
}

if (tur === 'hj') {
  const KULLANICI = '654321'; const ALAN = '/com.samsung.companion';
  const d = { pin: null, eslesme: null, no: 0, tuslar: [], ret: 0, uygulama: [] };
  const bi = (b) => BigInt('0x' + baytHex(b));
  const us = (t, u, m) => { let s = 1n; for (t %= m; u; u >>= 1n) { if (u & 1n) s = s * t % m; t = t * t % m; } return s; };
  const bayt = (n) => { let h = n.toString(16); if (h.length % 2) h = '0' + h; return hexBayt(h); };
  let bekleyen;
  const eslesme = http.createServer(async (q, r) => {
    const u = new URL(q.url, 'http://x'); const g = await govdeOku(q); log(q.method, q.url.slice(0, 90));
    const json = (o) => r.end(JSON.stringify({ auth_data: JSON.stringify(o) }));
    if (u.pathname === '/ws/apps/CloudPINPage') { d.pin = String(1000 + Math.floor(Math.random() * 9000)); log('EKRANDA PIN:', d.pin); r.statusCode = 201; return r.end(); }
    if (u.pathname.startsWith('/ws/apps/')) { d.uygulama.push(u.pathname.split('/')[3]); r.statusCode = 201; return r.end(); }
    if (u.pathname !== '/ws/pairing') { r.statusCode = 404; return r.end(); }
    const adim = u.searchParams.get('step');
    if (adim === '0') return r.end('{"auth_data":""}');
    const ic = JSON.parse(g).auth_Data;
    if (adim === '1') {
      const m = sunucuMerhaba(KULLANICI, d.pin || 'x');
      if (ic.GeneratorServerHello !== m.merhabaHex) return json({ auth_type: 'SPC', request_id: '1', GeneratorClientHello: '019A000000000000000000' });
      // Gerçek TV'nin özel anahtarı bilinmiyor: rastgele gx seçip ortak sırrı uygulamanın anahtarıyla hesapla
      const p = bi(ASAL);
      const gx = hexBayt(us(BigInt(Date.now()), 12345n, p).toString(16).padStart(256, '0'));
      const sir = bayt(us(bi(gx), bi(OZEL_ANAHTAR), p));
      const k = metinBayt(KULLANICI);
      const yuk = birlestir(u32be(k.length), k, ecbSifrele(WB_ANAHTAR, cbcSifrele(m.anahtar, gx)).subarray(0, 128), sha1(birlestir(k, sir)), new Uint8Array(5));
      const sk = sha1(birlestir(k, k, gx, ACIK_ANAHTAR, sir));
      bekleyen = { sk, anahtar: aesDonusum3(DONUSUM_ANAHTARI, sha1(birlestir(sk, Uint8Array.of(0))).subarray(0, 16)) };
      return json({ auth_type: 'SPC', request_id: '1', GeneratorClientHello: baytHex(birlestir(Uint8Array.of(1, 1, 0, 0, 0, 0, 0), u32be(yuk.length - 5), yuk)).toUpperCase() });
    }
    if (ic.ServerAckMsg !== sunucuOnay(bekleyen.sk)) return json({ auth_type: 'SPC', ClientAckMsg: '' });
    d.eslesme = { anahtar: bekleyen.anahtar, oturum: ++d.no }; d.pin = null; log('eşleşti, oturum', d.no);
    return json({ auth_type: 'SPC', request_id: '1', session_id: String(d.no),
      ClientAckMsg: '0104000000000000000014' + baytHex(sha1(birlestir(bekleyen.sk, Uint8Array.of(2)))).toUpperCase() + '0000000000' });
  }).listen(8080, IP);
  eslesme.on('error', (e) => log('8080:', e.message));
  const komut = http.createServer((q, r) => r.end('sid' + Date.now() + ':60:60:websocket')).listen(8000, IP);
  wsBagla(komut, (ws) => {
    log('komut kanalı açıldı'); ws.gonder('1::'); ws.kapandi = () => log('komut kanalı kapandı');
    ws.mesaj = (m) => {
      if (m.startsWith('1::/')) return ws.gonder(m);
      if (!m.startsWith('5::')) return undefined;
      const a = JSON.parse(m.slice(m.indexOf(':{') + 1)).args[0];
      let tamam = false;
      try {
        const k = JSON.parse(komutCoz(d.eslesme.anahtar, JSON.parse(a.body)));
        if (a.Session_Id === d.eslesme.oturum) { tamam = true; d.tuslar.push(k.body.param3); log('TUŞ', k.body.param3); }
      } catch { /* yanlış anahtar */ }
      if (!tamam) { d.ret++; log('RET (eşleşme geçersiz)'); }
      ws.gonder('5::' + ALAN + ':' + JSON.stringify({ name: 'receiveCommon', args: '[' + komutSifrele(d.eslesme?.anahtar || new Uint8Array(16), JSON.stringify({ result: tamam ? '1' : '0002' })).join(',') + ']' }));
      return undefined;
    };
  });
  http.createServer((q, r) => {
    if (q.url === '/durum') return r.end(JSON.stringify({ pin: d.pin, eslesmeSayisi: d.no, tuslar: d.tuslar, ret: d.ret, uygulama: d.uygulama, anahtar: d.eslesme && baytHex(d.eslesme.anahtar) }));
    if (q.url === '/baska-telefon') { d.eslesme = { anahtar: hexBayt('00'.repeat(15) + '01'), oturum: ++d.no }; log('başka telefon eşleşti'); return r.end('tamam'); }
    return r.end(JSON.stringify({ type: 'Samsung SmartTV', device: { name: '[TV]Salon TV', model: '14_X14', modelName: 'UE40H6200', duid: 'uuid:sahte-hj' } }));
  }).listen(8001, IP);
} else if (tur === 'tizen' || tur === 'lg') {
  const s = await sertifikaUret('TV');
  const sunucu = https.createServer({ key: pem('PRIVATE KEY', s.pkcs8), cert: pem('CERTIFICATE', s.sertifika) }, (q, r) => r.end());
  let izin = false;
  wsBagla(sunucu, (ws, q) => {
    log('bağlandı', q.url);
    if (tur === 'tizen') {
      const tamam = () => { izin = true; ws.gonder(JSON.stringify({ event: 'ms.channel.connect', data: { token: '12345678' } })); };
      if (q.url.includes('token=12345678')) tamam(); else setTimeout(tamam, 4000);
      ws.mesaj = (m) => log('TIZEN', m);
    } else if (q.url === '/isaretci') { ws.mesaj = (m) => log('LG işaretçi', JSON.stringify(m)); } else {
      ws.mesaj = (m) => {
        const v = JSON.parse(m); log('LG', v.type, v.uri || '', v.payload?.['client-key'] || '');
        const kayit = () => ws.gonder(JSON.stringify({ type: 'registered', id: v.id, payload: { 'client-key': 'anahtar1' } }));
        if (v.type === 'register') {
          if (v.payload['client-key'] === 'anahtar1') kayit();
          else { ws.gonder(JSON.stringify({ type: 'response', id: v.id, payload: { pairingType: 'PROMPT', returnValue: true } })); setTimeout(kayit, 4000); }
        } else ws.gonder(JSON.stringify({ type: 'response', id: v.id, payload: { returnValue: true,
          ...(v.uri.endsWith('getPointerInputSocket') ? { socketPath: `wss://${process.env.TV_ADRES || '10.0.2.2'}:3001/isaretci` } : {}) } }));
      };
    }
  });
  sunucu.listen(tur === 'tizen' ? 8002 : 3001, IP);
  if (tur === 'tizen') http.createServer((q, r) => r.end(JSON.stringify({ type: 'Samsung SmartTV', device: { name: 'Tizen TV', OS: 'Tizen', model: '20_X', modelName: 'QE55', duid: 'uuid:sahte-tizen', TokenAuthSupport: 'true' } }))).on('error', (e) => log('8001:', e.message)).listen(8001, IP);
} else if (tur === 'atv') {
  const s = await sertifikaUret('TV');
  const ayar = { key: pem('PRIVATE KEY', s.pkcs8), cert: pem('CERTIFICATE', s.sertifika), requestCert: true, rejectUnauthorized: false };
  const eslesenler = new Set(); let kod = '';
  http.createServer((q, r) => r.end(kod)).listen(6468, IP); // ekrandaki kod (otomatik deneme için)
  const cn = (soket) => createHash('sha256').update(soket.getPeerCertificate(true).raw).digest('hex');
  const dinle = (soket, isle) => { let t = new Uint8Array(0); soket.on('error', () => {});
    soket.on('data', (b) => { const a = ayikla(birlestir(t, new Uint8Array(b))); t = a.kalan; for (const m of a.mesajlar) isle(coz(m)); }); };
  tls.createServer(ayar, (soket) => {
    const g = (ek) => soket.write(cercevele({ 1: 2, 2: 200, ...ek }));
    const jwk = soket.getPeerX509Certificate().publicKey.export({ format: 'jwk' }); const kuyruk = 'ABCD';
    const h = createHash('sha256').update(Buffer.from(jwk.n, 'base64url')).update(Buffer.from('010001', 'hex')).update(s.modulus).update(Buffer.from('010001', 'hex')).update(Buffer.from(kuyruk, 'hex')).digest();
    dinle(soket, (m) => {
      if (m[10]) g({ 11: { 1: 'TV' } }); else if (m[20]) g({ 20: { 1: { 1: 3, 2: 6 }, 3: 1 } });
      else if (m[30]) { kod = h.toString('hex').slice(0, 2).toUpperCase() + kuyruk; log('EKRANDA KOD:', kod); g({ 31: new Uint8Array(0) }); }
      else if (m[40]) { const tamam = Buffer.from(coz(m[40][0])[1][0]).equals(h); log('sır', tamam); if (tamam) { eslesenler.add(cn(soket)); g({ 41: { 1: h } }); } else soket.write(cercevele({ 1: 2, 2: 402 })); }
    });
  }).listen(6467, IP);
  tls.createServer(ayar, (soket) => {
    if (!soket.authorized && !eslesenler.has(cn(soket))) { log('tanınmayan telefon'); return soket.destroy(); }
    log('kumanda bağlandı');
    dinle(soket, (m) => { for (const [no, ad] of [[10, 'TUŞ'], [21, 'YAZI'], [90, 'UYGULAMA'], [9, 'PONG']]) if (m[no]) { const i = coz(m[no][0]); log(ad, no === 90 ? metin(i[1][0]) : no === 21 ? metin(coz(coz(i[3][0])[2][0])[3][0]) : i[1][0]); } });
    const g = (m) => soket.write(cercevele(m));
    g({ 1: { 1: 0x27f, 2: { 1: 'M', 2: 'Vestel' } } }); setTimeout(() => g({ 2: { 1: 0x27f } }), 100); setTimeout(() => g({ 40: { 1: 1 } }), 200); setInterval(() => soket.writable && g({ 8: { 1: 5 } }), 5000);
    return undefined;
  }).listen(6466, IP);
} else {
  http.createServer((q, r) => { log('ROKU', q.method, q.url); r.end('<device-info><serial-number>S1</serial-number><friendly-device-name>Roku</friendly-device-name></device-info>'); }).listen(8060, IP);
}
log('sahte TV hazır:', tur);
