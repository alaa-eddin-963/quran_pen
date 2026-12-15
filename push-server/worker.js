// Quran Pen friend notifications, as a Cloudflare Worker (free plan).
//
// One file with no dependencies, so it can be pasted into the Cloudflare web
// editor. It needs one secret, FIREBASE_SERVICE_ACCOUNT: the JSON key of a
// Firebase service account. That key bypasses firestore.rules, so this code
// decides who may be told what.
//
// The app sends POST {type: 'finished'} or {type: 'nudge', to: <uid>} with
// the reader's Firebase ID token. Nothing in the body is believed: what gets
// sent comes from what is stored in Firestore.

// The free plan allows 50 outgoing requests per call; these keep within it.
const MAX_FRIENDS = 20;
const MAX_SENDS = 20;

/** A nudge older than this is not sent again. */
const NUDGE_FRESH_MS = 10 * 60 * 1000;

const DAY_MS = 24 * 60 * 60 * 1000;
const KEYS_URL =
  'https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com';
const TOKEN_URL = 'https://oauth2.googleapis.com/token';
const SCOPES =
  'https://www.googleapis.com/auth/datastore https://www.googleapis.com/auth/firebase.messaging';

export default {
  async fetch(request, env) {
    if (request.method !== 'POST') return reply(405, { error: 'method' });
    try {
      const account = JSON.parse(env.FIREBASE_SERVICE_ACCOUNT);
      const header = request.headers.get('Authorization') || '';
      const uid = await verifyIdToken(
        header.replace(/^Bearer /, ''), account.project_id);
      if (!uid) return reply(401, { error: 'not signed in' });
      const body = await request.json().catch(() => null);
      const db = firestore(account);
      const now = new Date();
      if (body && body.type === 'finished') {
        return reply(200, { sent: await friendFinished(db, uid, now) });
      }
      if (body && body.type === 'nudge' && isUid(body.to)) {
        return reply(200, { sent: await friendNudge(db, uid, body.to, now) });
      }
      return reply(400, { error: 'bad request' });
    } catch (e) {
      // Visible in the Worker's logs; the caller learns nothing.
      console.error(e.stack || String(e));
      return reply(500, { error: 'failed' });
    }
  },
};

function reply(status, body) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

// ---- the two notifications -------------------------------------------------

async function friendFinished(db, uid, now) {
  const summary = await db.get(`summaries/${uid}`);
  if (!summary || !metGoal(summary, now)) return 0;

  const friends = (await db.friendships(uid))
    .filter((f) => f.status === 'accepted')
    .map((f) => f.members.find((m) => m !== uid))
    .filter(isUid)
    .slice(0, MAX_FRIENDS);

  const listening = (await Promise.all(friends.map(async (friend) => ({
    friend,
    devices: await devicesFor(db, friend, 'finished', now),
  })))).filter((f) => f.devices.length > 0);
  if (listening.length === 0) return 0;

  // At most once per friend per day, and one combined message.
  const notes = await db.getAll(listening.map((f) => `notified/${f.friend}`));
  const updates = [];
  const messages = [];
  listening.forEach(({ friend, devices }, i) => {
    const finished = (notes[i] && notes[i].finished) || {};
    if (finished[uid] && finished[uid].day === summary.day) return;
    const names = [summary.name, ...Object.entries(finished)
      .filter(([other, f]) => other !== uid && f.day === summary.day)
      .map(([, f]) => f.name)];
    updates.push({
      path: `notified/${friend}`,
      map: 'finished',
      key: uid,
      value: { name: summary.name, day: summary.day },
    });
    for (const device of devices) {
      messages.push({
        device,
        type: 'finished',
        title: finishedText(names),
        body: 'افتح التطبيق وأرسل تشجيعاً',
        tag: 'finished',
      });
    }
  });
  if (updates.length === 0) return 0;
  // Recorded before sending: better one missed than one repeated.
  await db.setEntries(updates);
  return db.send(messages.slice(0, MAX_SENDS));
}

async function friendNudge(db, from, to, now) {
  // The rules only let accepted friends write this, once every 6 hours.
  const nudge = await db.get(`nudges/${from}_${to}`);
  if (!nudge || nudge.from !== from || nudge.to !== to ||
      nudge.seen !== false) {
    return 0;
  }
  if (!(now - Date.parse(nudge.sentAt) < NUDGE_FRESH_MS)) return 0;
  const devices = await devicesFor(db, to, 'nudges', now);
  if (devices.length === 0) return 0;
  const [notes] = await db.getAll([`notified/${to}`]);
  if (notes && notes.nudged && notes.nudged[from] === nudge.sentAt) return 0;
  await db.setEntries([
    { path: `notified/${to}`, map: 'nudged', key: from, value: nudge.sentAt },
  ]);
  return db.send(devices.slice(0, MAX_SENDS).map((device) => ({
    device,
    type: 'nudge',
    title: nudgeText(nudge),
    tag: `nudge_${from}`,
  })));
}

// ---- decisions -------------------------------------------------------------

function isUid(v) {
  return typeof v === 'string' && /^[A-Za-z0-9-]{1,128}$/.test(v);
}

function metGoal(s, now) {
  if (!(s.goalPages > 0) || !(s.todayPages >= s.goalPages)) return false;
  // `day` is the reader's local date; an old one is not news.
  return Math.abs(now - Date.parse(`${s.day}T00:00:00Z`)) < 2 * DAY_MS;
}

/** Whether it is inside the device's quiet hours. Equal times: none. */
function isQuiet(device, now) {
  const { quietFrom: from, quietTo: to, utcOffset = 0 } = device;
  if (from === to) return false;
  const utc = now.getUTCHours() * 60 + now.getUTCMinutes();
  const local = (((utc + utcOffset) % 1440) + 1440) % 1440;
  return from < to ? local >= from && local < to : local >= from || local < to;
}

async function devicesFor(db, uid, type, now) {
  const all = await db.list(`push/${uid}/devices`);
  return all.filter((d) => d.data[type] === true && !isQuiet(d.data, now));
}

function finishedText(names) {
  const [first, second] = names;
  if (names.length === 1) return `اكتمل وِرد ${first} اليوم`;
  if (names.length === 2) return `اكتمل وِرد ${first} و${second} اليوم`;
  return `اكتمل وِرد ${first} و${names.length - 1} من أصدقائك اليوم`;
}

/** Same wording as `nudgeMessage` in the app. */
function nudgeText(nudge) {
  const name = nudge.fromName || 'صديقك';
  return nudge.kind === 'cheer'
    ? `${name} يهنّئك على إتمام وِرد اليوم. بارك الله فيك!`
    : `${name} يذكّرك بوِرد اليوم.`;
}

// ---- Google sign-in tokens -------------------------------------------------

const encoder = new TextEncoder();
const RSA = { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' };

function fromBase64Url(text) {
  const b64 = text.replace(/-/g, '+').replace(/_/g, '/');
  return Uint8Array.from(atob(b64), (c) => c.charCodeAt(0));
}

function toBase64Url(bytes) {
  let text = '';
  for (const b of new Uint8Array(bytes)) text += String.fromCharCode(b);
  return btoa(text).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

const jsonPart = (part) =>
  JSON.parse(new TextDecoder().decode(fromBase64Url(part)));
const encodePart = (value) => toBase64Url(encoder.encode(JSON.stringify(value)));

let cachedKeys = { until: 0, keys: [] };

async function publicKey(kid) {
  let jwk = cachedKeys.keys.find((k) => k.kid === kid);
  if (!jwk || Date.now() > cachedKeys.until) {
    const response = await fetch(KEYS_URL);
    if (!response.ok) throw new Error(`keys: ${response.status}`);
    cachedKeys = {
      until: Date.now() + 60 * 60 * 1000,
      keys: (await response.json()).keys,
    };
    jwk = cachedKeys.keys.find((k) => k.kid === kid);
  }
  return jwk && crypto.subtle.importKey('jwk', jwk, RSA, false, ['verify']);
}

/** The reader's uid if the Firebase ID token is genuine, else null. */
async function verifyIdToken(token, projectId) {
  try {
    const [head, payload, signature] = token.split('.');
    const { alg, kid } = jsonPart(head);
    const claims = jsonPart(payload);
    const now = Date.now() / 1000;
    if (alg !== 'RS256' || claims.aud !== projectId ||
        claims.iss !== `https://securetoken.google.com/${projectId}` ||
        !(claims.exp > now) || !(claims.iat <= now + 300) ||
        !isUid(claims.sub)) {
      return null;
    }
    const key = await publicKey(kid);
    const genuine = key && await crypto.subtle.verify(
      RSA, key, fromBase64Url(signature),
      encoder.encode(`${head}.${payload}`));
    return genuine ? claims.sub : null;
  } catch (e) {
    if (String(e.message).startsWith('keys:')) throw e;
    return null; // not a token at all
  }
}

let cachedAccess = { until: 0, email: '', token: '' };

/** An access token for the service account. */
async function accessToken(account) {
  const now = Math.floor(Date.now() / 1000);
  if (cachedAccess.email === account.client_email && now < cachedAccess.until) {
    return cachedAccess.token;
  }
  const pem = account.private_key.replace(/-----[^-]+-----|\s/g, '');
  const key = await crypto.subtle.importKey(
    'pkcs8', Uint8Array.from(atob(pem), (c) => c.charCodeAt(0)), RSA, false,
    ['sign']);
  const unsigned = `${encodePart({ alg: 'RS256', typ: 'JWT' })}.${encodePart({
    iss: account.client_email,
    scope: SCOPES,
    aud: TOKEN_URL,
    iat: now,
    exp: now + 3600,
  })}`;
  const signature = await crypto.subtle.sign(
    RSA, key, encoder.encode(unsigned));
  const response = await fetch(TOKEN_URL, {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion: `${unsigned}.${toBase64Url(signature)}`,
    }).toString(),
  });
  if (!response.ok) throw new Error(`sign-in: ${response.status}`);
  const { access_token: token, expires_in: seconds } = await response.json();
  cachedAccess = {
    until: now + seconds - 60, email: account.client_email, token,
  };
  return token;
}

// ---- Firestore and Cloud Messaging over REST -------------------------------

/** A Firestore value as plain JavaScript; times stay strings. */
function plain(value) {
  if ('integerValue' in value) return Number(value.integerValue);
  if ('arrayValue' in value) return (value.arrayValue.values || []).map(plain);
  if ('mapValue' in value) return plainFields(value.mapValue.fields);
  if ('nullValue' in value) return null;
  return Object.values(value)[0];
}

function plainFields(fields = {}) {
  return Object.fromEntries(
    Object.entries(fields).map(([k, v]) => [k, plain(v)]));
}

function toValue(v) {
  if (typeof v === 'string') return { stringValue: v };
  return { mapValue: { fields: Object.fromEntries(
    Object.entries(v).map(([k, x]) => [k, toValue(x)])) } };
}

function firestore(account) {
  const project = account.project_id;
  const root = `projects/${project}/databases/(default)/documents`;
  const base = `https://firestore.googleapis.com/v1/${root}`;

  async function call(url, method = 'GET', body) {
    const response = await fetch(url, {
      method,
      headers: {
        Authorization: `Bearer ${await accessToken(account)}`,
        'Content-Type': 'application/json',
      },
      body: body && JSON.stringify(body),
    });
    return response;
  }

  async function json(url, method, body) {
    const response = await call(url, method, body);
    if (!response.ok) {
      throw new Error(`firestore ${response.status}: ${await response.text()}`);
    }
    return response.json();
  }

  return {
    async get(path) {
      const response = await call(`${base}/${path}`);
      if (response.status === 404) return null;
      if (!response.ok) throw new Error(`firestore ${response.status}`);
      return plainFields((await response.json()).fields);
    },

    async getAll(paths) {
      const found = await json(`${base}:batchGet`, 'POST', {
        documents: paths.map((p) => `${root}/${p}`),
      });
      // Answers come in any order.
      const byName = new Map(found.filter((r) => r.found)
        .map((r) => [r.found.name, plainFields(r.found.fields)]));
      return paths.map((p) => byName.get(`${root}/${p}`) || null);
    },

    async friendships(uid) {
      const rows = await json(`${base}:runQuery`, 'POST', {
        structuredQuery: {
          from: [{ collectionId: 'friendships' }],
          where: { fieldFilter: {
            field: { fieldPath: 'members' },
            op: 'ARRAY_CONTAINS',
            value: { stringValue: uid },
          } },
        },
      });
      return rows.filter((r) => r.document)
        .map((r) => plainFields(r.document.fields));
    },

    async list(path) {
      const page = await json(`${base}/${path}?pageSize=5`);
      return (page.documents || []).map((d) => ({
        name: d.name,
        token: d.name.slice(d.name.lastIndexOf('/') + 1),
        data: plainFields(d.fields),
      }));
    },

    /** Sets one entry of a map field, leaving the other entries alone. */
    async setEntries(entries) {
      await json(`${base}:commit`, 'POST', {
        writes: entries.map(({ path, map, key, value }) => ({
          update: {
            name: `${root}/${path}`,
            fields: { [map]: toValue({ [key]: value }) },
          },
          updateMask: { fieldPaths: [`${map}.\`${key}\``] },
        })),
      });
    },

    /** Sends and returns how many were accepted. */
    async send(messages) {
      const results = await Promise.all(messages.map(
        async ({ device, type, title, body, tag }) => {
          const response = await call(
            `https://fcm.googleapis.com/v1/projects/${project}/messages:send`,
            'POST',
            { message: {
              token: device.token,
              notification: body ? { title, body } : { title },
              data: { type },
              android: {
                priority: 'HIGH',
                // A newer one with the same tag replaces the old one.
                notification: { channel_id: 'friends', tag },
              },
            } });
          if (response.ok) return 1;
          const error = await response.text();
          // Uninstalled or signed out: forget the device.
          if (response.status === 404 && error.includes('UNREGISTERED')) {
            const path = device.name.split('/').map(encodeURIComponent);
            await call(
              `https://firestore.googleapis.com/v1/${path.join('/')}`,
              'DELETE');
          } else {
            console.error(`send ${response.status}: ${error}`);
          }
          return 0;
        }));
      return results.reduce((a, b) => a + b, 0);
    },
  };
}
