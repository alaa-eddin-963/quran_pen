const test = require('node:test');
const assert = require('node:assert');
const n = require('./notify');

const now = new Date('2026-12-14T12:00:00Z');
const s = (todayPages, day = '2026-12-14', goalPages = 5) =>
  ({ day, todayPages, goalPages, name: 'عمر' });
const at = (ms) => ({ toMillis: () => ms });

test('finishing is news once, when the goal is first met', () => {
  assert.ok(n.justFinished(s(4), s(5), now));
  assert.ok(n.justFinished(undefined, s(9), now));
  assert.ok(n.justFinished(s(5, '2026-12-13'), s(5), now));
  assert.ok(!n.justFinished(s(5), s(6), now));
  assert.ok(!n.justFinished(s(3), s(4), now));
  assert.ok(!n.justFinished(s(4), undefined, now));
  assert.ok(!n.justFinished(undefined, s(5, '2026-12-01'), now), 'old day');
  assert.ok(!n.justFinished(undefined, s(5, '2026-12-14', 0), now));
});

test('a nudge is new when its time changes, not when it is seen', () => {
  const sent = { seen: false, sentAt: at(2) };
  assert.ok(n.isNewNudge(undefined, sent));
  assert.ok(n.isNewNudge({ seen: true, sentAt: at(1) }, sent));
  assert.ok(!n.isNewNudge(sent, { seen: true, sentAt: at(2) }));
  assert.ok(!n.isNewNudge(sent, undefined));
});

test('quiet hours use the device\'s own time, also over midnight', () => {
  const night = { quietFrom: 22 * 60, quietTo: 7 * 60, utcOffset: 180 };
  const utc = (h) => new Date(Date.UTC(2026, 11, 14, h));
  assert.ok(n.isQuiet(night, utc(19))); // 22:00 local
  assert.ok(n.isQuiet(night, utc(1))); // 04:00
  assert.ok(!n.isQuiet(night, utc(4))); // 07:00
  assert.ok(!n.isQuiet(night, utc(12))); // 15:00
  assert.ok(n.isQuiet({ quietFrom: 0, quietTo: 60, utcOffset: -180 }, utc(3)));
  assert.ok(!n.isQuiet({ quietFrom: 0, quietTo: 0 }, utc(0)));
  assert.ok(!n.wants({ finished: false, quietFrom: 0, quietTo: 0 }, 'finished', now));
  assert.ok(n.wants({ nudges: true, quietFrom: 0, quietTo: 0 }, 'nudges', now));
});

test('each friend is announced once a day, together with the others', () => {
  const a = n.noteFinished(undefined, 'a', 'عمر', 'd1');
  assert.deepStrictEqual(a.names, ['عمر']);
  assert.strictEqual(n.noteFinished(a.notes, 'a', 'عمر', 'd1'), null);
  const b = n.noteFinished(a.notes, 'b', 'لينا', 'd1');
  assert.deepStrictEqual(b.names, ['لينا', 'عمر']);
  const c = n.noteFinished(b.notes, 'c', 'سارة', 'd1');
  assert.strictEqual(n.finishedText(c.names), 'اكتمل وِرد سارة و2 من أصدقائك اليوم');
  assert.deepStrictEqual(n.noteFinished(c.notes, 'a', 'عمر', 'd2').names, ['عمر']);
});
