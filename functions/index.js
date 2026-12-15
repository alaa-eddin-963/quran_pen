// Sends friend notifications. Runs with admin access, so firestore.rules do
// not apply here: check what may be told to whom.
const { initializeApp } = require('firebase-admin/app');
const { getFirestore } = require('firebase-admin/firestore');
const { getMessaging } = require('firebase-admin/messaging');
const { setGlobalOptions } = require('firebase-functions/v2');
const { onDocumentWritten } = require('firebase-functions/v2/firestore');
const n = require('./notify');

initializeApp();
// The database is in nam5. The instance cap bounds the cost of a runaway.
setGlobalOptions({ region: 'us-central1', maxInstances: 5 });

const db = () => getFirestore();

/** The reader's devices that asked for this and are not in quiet hours. */
async function devicesFor(uid, type, now) {
  const all = await db().collection(`push/${uid}/devices`).get();
  return all.docs.filter((d) => n.wants(d.data(), type, now));
}

const GONE = [
  'messaging/registration-token-not-registered',
  'messaging/invalid-registration-token',
];

async function send(devices, { type, title, body, tag }) {
  const result = await getMessaging().sendEachForMulticast({
    tokens: devices.map((d) => d.id),
    notification: body ? { title, body } : { title },
    data: { type },
    android: {
      priority: 'high',
      // A newer one with the same tag replaces the old one.
      notification: { channelId: 'friends', tag },
    },
  });
  // Forget devices that uninstalled or signed out.
  await Promise.all(result.responses.map((r, i) =>
    !r.success && GONE.includes(r.error.code) ? devices[i].ref.delete() : null));
}

exports.friendFinished = onDocumentWritten('summaries/{uid}', async (event) => {
  const { uid } = event.params;
  const before = event.data.before.data();
  const after = event.data.after.data();
  const now = new Date();
  if (!n.justFinished(before, after, now)) return;

  const friendships = await db().collection('friendships')
    .where('members', 'array-contains', uid).get();
  const friends = friendships.docs
    .map((d) => d.data())
    .filter((f) => f.status === 'accepted')
    .map((f) => f.members.find((m) => m !== uid));

  await Promise.all(friends.map(async (friend) => {
    const devices = await devicesFor(friend, 'finished', now);
    if (devices.length === 0) return;
    // At most once per friend per day, and one combined message.
    const ref = db().doc(`notified/${friend}`);
    const names = await db().runTransaction(async (tx) => {
      const note = n.noteFinished(
        (await tx.get(ref)).data(), uid, after.name, after.day);
      if (note) tx.set(ref, note.notes);
      return note && note.names;
    });
    if (!names) return;
    await send(devices, {
      type: 'finished',
      title: n.finishedText(names),
      body: 'افتح التطبيق وأرسل تشجيعاً',
      tag: 'finished',
    });
  }));
});

// The rules already limit nudges to accepted friends, once per 6 hours.
exports.friendNudge = onDocumentWritten('nudges/{id}', async (event) => {
  const before = event.data.before.data();
  const after = event.data.after.data();
  if (!n.isNewNudge(before, after)) return;
  const devices = await devicesFor(after.to, 'nudges', new Date());
  if (devices.length === 0) return;
  await send(devices, {
    type: 'nudge',
    title: n.nudgeText(after),
    tag: `nudge_${after.from}`,
  });
});
