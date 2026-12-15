// Drives whole requests against a stand-in for Google's services.
import assert from 'node:assert';
import { generateKeyPairSync, createSign } from 'node:crypto';
import { beforeEach, test } from 'node:test';
import worker from './worker.js';

const project = 'demo';
const reader = generateKeyPairSync('rsa', { modulusLength: 2048 });
const robot = generateKeyPairSync('rsa', { modulusLength: 2048 });
const env = {
  FIREBASE_SERVICE_ACCOUNT: JSON.stringify({
    project_id: project,
    client_email: 'push@demo.iam.gserviceaccount.com',
    private_key: robot.privateKey.export({ type: 'pkcs8', format: 'pem' }),
  }),
};

const part = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
function idToken(sub, claims = {}, key = reader.privateKey) {
  const now = Math.floor(Date.now() / 1000);
  const unsigned = `${part({ alg: 'RS256', kid: 'k1' })}.${part({
    sub, aud: project, iss: `https://securetoken.google.com/${project}`,
    iat: now - 10, exp: now + 600, ...claims,
  })}`;
  const signature = createSign('RSA-SHA256').update(unsigned).sign(key);
  return `${unsigned}.${signature.toString('base64url')}`;
}

// ---- a tiny Firestore -------------------------------------------------------

const root = `projects/${project}/databases/(default)/documents`;
let docs, sent, gone, requests;

const value = (v) => {
  if (Array.isArray(v)) return { arrayValue: { values: v.map(value) } };
  if (typeof v === 'boolean') return { booleanValue: v };
  if (typeof v === 'number') return { integerValue: String(v) };
  if (typeof v === 'string') return { stringValue: v };
  return { mapValue: { fields: fields(v) } };
};
const fields = (o) =>
  Object.fromEntries(Object.entries(o).map(([k, v]) => [k, value(v)]));
const unvalue = (v) => 'mapValue' in v
  ? Object.fromEntries(Object.entries(v.mapValue.fields || {})
    .map(([k, x]) => [k, unvalue(x)]))
  : Object.values(v)[0];
const document = (path) =>
  ({ name: `${root}/${path}`, fields: fields(docs[path]) });
const json = (body, status = 200) =>
  new Response(JSON.stringify(body), { status });

globalThis.fetch = async (url, options = {}) => {
  requests++;
  if (url.includes('jwk')) {
    const jwk = reader.publicKey.export({ format: 'jwk' });
    return json({ keys: [{ ...jwk, kid: 'k1', alg: 'RS256' }] });
  }
  if (url.includes('oauth2')) {
    return json({ access_token: 'robot', expires_in: 3600 });
  }
  assert.strictEqual(options.headers.Authorization, 'Bearer robot');
  const body = options.body && JSON.parse(options.body);
  if (url.includes('fcm.googleapis.com')) {
    const { message } = body;
    if (gone.has(message.token)) {
      return json({ error: { details: [{ errorCode: 'UNREGISTERED' }] } }, 404);
    }
    sent.push(message);
    return json({});
  }
  const path = decodeURIComponent(url.split('/documents')[1].split('?')[0]);
  if (path === ':runQuery') {
    const uid = body.structuredQuery.where.fieldFilter.value.stringValue;
    return json(Object.keys(docs)
      .filter((p) => p.startsWith('friendships/') &&
        docs[p].members.includes(uid))
      .map((p) => ({ document: document(p) })));
  }
  if (path === ':batchGet') {
    return json(body.documents.map((name) => {
      const p = name.slice(root.length + 1);
      return docs[p] ? { found: document(p) } : { missing: name };
    }).reverse());
  }
  if (path === ':commit') {
    for (const { update, updateMask } of body.writes) {
      const p = update.name.slice(root.length + 1);
      const [map, key] = updateMask.fieldPaths[0].replaceAll('`', '').split('.');
      docs[p] ??= {};
      docs[p][map] ??= {};
      docs[p][map][key] = unvalue(update.fields[map])[key];
    }
    return json({});
  }
  const p = path.slice(1);
  if (options.method === 'DELETE') {
    delete docs[p];
    return json({});
  }
  if (p.endsWith('/devices')) {
    return json({ documents: Object.keys(docs)
      .filter((k) => k.startsWith(`${p}/`)).map(document) });
  }
  return docs[p] ? json(document(p)) : json({}, 404);
};

// ---- helpers ----------------------------------------------------------------

const today = new Date().toISOString().slice(0, 10);
const device = (extra = {}) => ({
  finished: true, nudges: true, quietFrom: 0, quietTo: 0, utcOffset: 0,
  ...extra,
});
const friendship = (a, b, status = 'accepted') =>
  ({ members: [a, b], status });
const summary = (name, todayPages = 5) =>
  ({ name, day: today, todayPages, goalPages: 5 });

async function post(uid, body, token = idToken(uid)) {
  const response = await worker.fetch(new Request('https://push.example', {
    method: 'POST',
    headers: { Authorization: `Bearer ${token}` },
    body: JSON.stringify(body),
  }), env);
  return { status: response.status, ...(await response.json()) };
}

beforeEach(() => {
  sent = [];
  gone = new Set();
  requests = 0;
  docs = {
    'friendships/me_omar': friendship('me', 'omar'),
    'friendships/lina_me': friendship('lina', 'me'),
    'friendships/lina_omar': friendship('lina', 'omar'),
    'summaries/omar': summary('عمر'),
    'summaries/lina': summary('لينا'),
    'push/me/devices/phone:1': device(),
  };
});

// ---- tests ------------------------------------------------------------------

test('only a genuine, current ID token is accepted', async () => {
  const body = { type: 'finished' };
  const forger = generateKeyPairSync('rsa', { modulusLength: 2048 }).privateKey;
  for (const token of [
    '', 'junk', idToken('omar', {}, forger), idToken('omar', { exp: 1 }),
    idToken('omar', { aud: 'other' }),
  ]) {
    assert.strictEqual((await post('omar', body, token)).status, 401);
  }
  assert.strictEqual(sent.length, 0);
});

test('finishing tells friends once a day, combined', async () => {
  assert.strictEqual((await post('omar', { type: 'finished' })).sent, 1);
  assert.strictEqual(sent[0].token, 'phone:1');
  assert.strictEqual(sent[0].notification.title, 'اكتمل وِرد عمر اليوم');
  assert.strictEqual(sent[0].android.notification.channel_id, 'friends');

  assert.strictEqual((await post('omar', { type: 'finished' })).sent, 0);

  await post('lina', { type: 'finished' });
  assert.strictEqual(
    sent[1].notification.title, 'اكتمل وِرد لينا وعمر اليوم');
  assert.deepStrictEqual(
    Object.keys(docs['notified/me'].finished).sort(), ['lina', 'omar']);
});

test('nothing is sent unless the stored summary says the goal is met', async () => {
  docs['summaries/omar'] = summary('عمر', 4);
  assert.strictEqual((await post('omar', { type: 'finished' })).sent, 0);
  docs['summaries/omar'] = { ...summary('عمر'), day: '2020-01-01' };
  assert.strictEqual((await post('omar', { type: 'finished' })).sent, 0);
});

test('not to strangers, pending requests, or quiet or unwilling devices', async () => {
  docs['friendships/me_omar'].status = 'pending';
  assert.strictEqual((await post('omar', { type: 'finished' })).sent, 0);
  docs['friendships/me_omar'].status = 'accepted';
  docs['push/me/devices/phone:1'] = device({ finished: false });
  assert.strictEqual((await post('omar', { type: 'finished' })).sent, 0);
  docs['push/me/devices/phone:1'] = device({ quietFrom: 0, quietTo: 1439 });
  const lastMinute = new Date().getUTCHours() === 23 &&
    new Date().getUTCMinutes() === 59;
  if (!lastMinute) {
    assert.strictEqual((await post('omar', { type: 'finished' })).sent, 0);
  }
});

test('a stored nudge is sent once, to the person it is for', async () => {
  const nudge = {
    from: 'omar', to: 'me', fromName: 'عمر', kind: 'nudge', seen: false,
    sentAt: new Date().toISOString(),
  };
  docs['nudges/omar_me'] = nudge;
  assert.strictEqual((await post('omar', { type: 'nudge', to: 'me' })).sent, 1);
  assert.strictEqual(sent[0].notification.title, 'عمر يذكّرك بوِرد اليوم.');
  assert.strictEqual((await post('omar', { type: 'nudge', to: 'me' })).sent, 0);

  // No nudge stored from this reader, or an old one.
  assert.strictEqual((await post('lina', { type: 'nudge', to: 'me' })).sent, 0);
  docs['nudges/omar_me'] = { ...nudge, sentAt: '2020-01-01T00:00:00Z' };
  assert.strictEqual((await post('omar', { type: 'nudge', to: 'me' })).sent, 0);
});

test('paths cannot be smuggled in, and dead devices are forgotten', async () => {
  const bad = await post('omar', { type: 'nudge', to: '../x' });
  assert.strictEqual(bad.status, 400);
  gone.add('phone:1');
  assert.strictEqual((await post('omar', { type: 'finished' })).sent, 0);
  assert.ok(!('push/me/devices/phone:1' in docs));
});

test('many friends stay within the free plan request limit', async () => {
  for (let i = 0; i < 40; i++) {
    docs[`friendships/f${i}_omar`] = friendship(`f${i}`, 'omar');
    docs[`push/f${i}/devices/t${i}`] = device();
  }
  requests = 0;
  await post('omar', { type: 'finished' });
  assert.ok(requests <= 50, `${requests} requests`);
  assert.ok(sent.length >= 18);
});
