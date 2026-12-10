const http = require('http');
const fs = require('fs');
const path = require('path');

const PORT = 3001;
const DIST = path.join(__dirname, 'build', 'web');

const MIME = {
  '.html': 'text/html; charset=UTF-8',
  '.js': 'application/javascript; charset=UTF-8',
  '.mjs': 'application/javascript; charset=UTF-8',
  '.wasm': 'application/wasm',
  '.json': 'application/json',
  '.css': 'text/css',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.jfif': 'image/jpeg',
  '.webp': 'image/webp',
  '.gif': 'image/gif',
  '.svg': 'image/svg+xml',
  '.ico': 'image/x-icon',
  '.ttf': 'font/ttf',
  '.otf': 'font/otf',
  '.woff': 'font/woff',
  '.woff2': 'font/woff2',
};

// ---------------------------------------------------------------------------
// SMS OTP (UniSMS) — codes are generated, stored and verified server-side only.
// Configure with env vars: UNISMS_API_KEY, UNISMS_SENDER_ID
// ---------------------------------------------------------------------------
const crypto = require('crypto');

const UNISMS_API_KEY = process.env.UNISMS_API_KEY;
const UNISMS_SENDER_ID = process.env.UNISMS_SENDER_ID || 'Unisoft';
const OTP_TTL_MS = 5 * 60 * 1000;      // code valid for 5 minutes
const RESEND_COOLDOWN_MS = 60 * 1000;  // 1 SMS per number per minute
const MAX_ATTEMPTS = 5;                // wrong guesses before the code is burned

const otpStore = new Map(); // e164 -> { hash, expiresAt, sentAt, attempts }

const hashOtp = (phone, code) =>
  crypto.createHash('sha256').update(`${phone}:${code}`).digest('hex');

/** Normalizes any PH mobile input (0917..., 917..., +63917..., 63917...) to +639XXXXXXXXX. */
function normalizePhMobile(raw) {
  let d = String(raw || '').replace(/\D/g, '');
  if (d.startsWith('63')) d = d.slice(2);
  if (d.startsWith('0')) d = d.slice(1);
  return /^9\d{9}$/.test(d) ? `+63${d}` : null;
}

function readJson(req) {
  return new Promise((resolve, reject) => {
    let body = '';
    req.on('data', c => {
      body += c;
      if (body.length > 10000) req.destroy();
    });
    req.on('end', () => {
      try { resolve(JSON.parse(body || '{}')); } catch (e) { reject(new Error('Invalid JSON body')); }
    });
    req.on('error', reject);
  });
}

function sendJson(res, status, obj) {
  res.writeHead(status, { 'Content-Type': 'application/json' });
  res.end(JSON.stringify(obj));
}

/** Flattens UniSMS validation errors into one readable sentence. */
function describeUniSmsError(status, payload) {
  const errs = payload && payload.errors;
  if (typeof errs === 'string') return errs;
  if (errs && typeof errs === 'object') {
    return Object.values(errs).flat().join(' ');
  }
  if (status === 401) return 'SMS gateway rejected the API key.';
  return `SMS gateway error (HTTP ${status}).`;
}

async function handleSendOtp(req, res) {
  if (!UNISMS_API_KEY) {
    return sendJson(res, 503, { error: 'SMS could not be sent: server SMS credentials are not configured.' });
  }

  const { phone } = await readJson(req);
  const e164 = normalizePhMobile(phone);
  if (!e164) {
    return sendJson(res, 400, { error: 'Enter a valid Philippine mobile number (e.g. 0917 123 4567).' });
  }

  const existing = otpStore.get(e164);
  if (existing && Date.now() - existing.sentAt < RESEND_COOLDOWN_MS) {
    const wait = Math.ceil((RESEND_COOLDOWN_MS - (Date.now() - existing.sentAt)) / 1000);
    return sendJson(res, 429, { error: `Please wait ${wait}s before requesting a new code.`, retryAfter: wait });
  }

  const code = crypto.randomInt(0, 1000000).toString().padStart(6, '0');
  const content = `Your SUGID verification code is ${code}. It expires in 5 minutes. Do not share this code with anyone.`;

  const upstream = await fetch('https://unismsapi.com/api/sms', {
    method: 'POST',
    headers: {
      'Authorization': 'Basic ' + Buffer.from(UNISMS_API_KEY + ':').toString('base64'),
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({ recipient: e164, content, sender_id: UNISMS_SENDER_ID }),
  });

  let payload = null;
  try { payload = await upstream.json(); } catch (_) { /* non-JSON response */ }

  if (!upstream.ok) {
    const reason = describeUniSmsError(upstream.status, payload);
    console.error(`[OTP] UniSMS rejected ${e164}: ${upstream.status} ${reason}`);
    return sendJson(res, 502, { error: `SMS could not be sent: ${reason}` });
  }

  otpStore.set(e164, {
    hash: hashOtp(e164, code),
    expiresAt: Date.now() + OTP_TTL_MS,
    sentAt: Date.now(),
    attempts: 0,
  });

  const ref = payload && payload.message && payload.message.reference_id;
  console.log(`[OTP] Sent to ${e164} (ref ${ref || 'n/a'})`);
  return sendJson(res, 200, { ok: true, recipient: e164, expiresIn: OTP_TTL_MS / 1000, referenceId: ref || null });
}

async function handleVerifyOtp(req, res) {
  const { phone, code } = await readJson(req);
  const e164 = normalizePhMobile(phone);
  const entered = String(code || '').trim();

  if (!e164) return sendJson(res, 400, { error: 'Invalid mobile number.' });
  if (!/^\d{6}$/.test(entered)) return sendJson(res, 400, { error: 'Enter the 6-digit code from your SMS.' });

  const record = otpStore.get(e164);
  if (!record) {
    return sendJson(res, 400, { error: 'No active code for this number. Please request a new one.' });
  }
  if (Date.now() > record.expiresAt) {
    otpStore.delete(e164);
    return sendJson(res, 400, { error: 'This code has expired. Please request a new one.' });
  }

  const a = Buffer.from(record.hash, 'hex');
  const b = Buffer.from(hashOtp(e164, entered), 'hex');
  if (!crypto.timingSafeEqual(a, b)) {
    record.attempts += 1;
    if (record.attempts >= MAX_ATTEMPTS) {
      otpStore.delete(e164);
      return sendJson(res, 400, { error: 'Too many incorrect attempts. Please request a new code.' });
    }
    const left = MAX_ATTEMPTS - record.attempts;
    return sendJson(res, 400, { error: `Incorrect code. ${left} attempt${left === 1 ? '' : 's'} left.` });
  }

  otpStore.delete(e164); // one-time use
  return sendJson(res, 200, { ok: true, recipient: e164 });
}

// Purge expired codes periodically
setInterval(() => {
  const now = Date.now();
  for (const [k, v] of otpStore) if (now > v.expiresAt) otpStore.delete(k);
}, 60 * 1000).unref();

const server = http.createServer((req, res) => {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Cross-Origin-Opener-Policy', 'same-origin');
  res.setHeader('Cross-Origin-Embedder-Policy', 'credentialless');

  let reqPath = decodeURIComponent(req.url.split('?')[0]);

  if (req.method === 'POST' && (reqPath === '/api/otp/send' || reqPath === '/api/otp/verify')) {
    const handler = reqPath === '/api/otp/send' ? handleSendOtp : handleVerifyOtp;
    handler(req, res).catch(err => {
      console.error('[OTP Error]', err);
      sendJson(res, 500, { error: 'SMS service is temporarily unavailable. Please try again.' });
    });
    return;
  }

  if (reqPath === '/') reqPath = '/index.html';

  let filePath = path.join(DIST, reqPath);

  // Security check
  if (!filePath.startsWith(DIST)) {
    res.statusCode = 403;
    res.end('Forbidden');
    return;
  }

  fs.stat(filePath, (err, stats) => {
    if (err || !stats.isFile()) {
      // Fallback for SPA routing
      const indexPath = path.join(DIST, 'index.html');
      fs.readFile(indexPath, (err2, content) => {
        if (err2) {
          res.statusCode = 404;
          res.end('File not found');
        } else {
          res.writeHead(200, { 'Content-Type': 'text/html; charset=UTF-8' });
          res.end(content);
        }
      });
      return;
    }

    const ext = path.extname(filePath).toLowerCase();
    const contentType = MIME[ext] || 'application/octet-stream';

    res.writeHead(200, {
      'Content-Type': contentType,
      'Content-Length': stats.size,
      'Cache-Control': 'no-store, no-cache, must-revalidate, max-age=0',
      'Pragma': 'no-cache',
      'Expires': '0',
    });

    const stream = fs.createReadStream(filePath);
    stream.pipe(res);
  });
});

server.listen(PORT, '0.0.0.0', () => {
  console.log(`SUGID Web Application listening on http://localhost:${PORT}`);
});
