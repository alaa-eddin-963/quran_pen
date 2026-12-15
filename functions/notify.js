// The decisions behind friend notifications. No dependencies, so they can be
// tested with plain `node --test`.

const DAY = 24 * 60 * 60 * 1000;

/** A summary write that is the moment its owner met today's goal. */
function justFinished(before, after, now) {
  if (!after || !(after.goalPages > 0) || !(after.todayPages >= after.goalPages)) {
    return false;
  }
  // `day` is the reader's local date; an old one is not news.
  const day = Date.parse(`${after.day}T00:00:00Z`);
  if (!(Math.abs(now.getTime() - day) < 2 * DAY)) return false;
  return !(before && before.day === after.day &&
    before.todayPages >= before.goalPages);
}

/** A nudge document write that is a new nudge (not "marked as seen"). */
function isNewNudge(before, after) {
  if (!after || after.seen !== false || !after.sentAt) return false;
  return !before || !before.sentAt ||
    before.sentAt.toMillis() !== after.sentAt.toMillis();
}

/** Whether it is inside the device's quiet hours. Equal times: none. */
function isQuiet(device, now) {
  const { quietFrom: from, quietTo: to, utcOffset = 0 } = device;
  if (from === to) return false;
  const utc = now.getUTCHours() * 60 + now.getUTCMinutes();
  const local = (((utc + utcOffset) % 1440) + 1440) % 1440;
  return from < to ? local >= from && local < to : local >= from || local < to;
}

/** `type` is 'finished' or 'nudges', the switches a device stores. */
function wants(device, type, now) {
  return device[type] === true && !isQuiet(device, now);
}

/**
 * Records that `uid` finished on `day` in the recipient's notes. Returns the
 * names to announce (the new one first), or null if already announced.
 */
function noteFinished(notes, uid, name, day) {
  const finished = { ...((notes && notes.finished) || {}) };
  if (finished[uid] && finished[uid].day === day) return null;
  const others = Object.values(finished)
    .filter((f) => f.day === day)
    .map((f) => f.name);
  finished[uid] = { name, day };
  return { notes: { finished }, names: [name, ...others] };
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

module.exports = {
  justFinished, isNewNudge, isQuiet, wants, noteFinished, finishedText,
  nudgeText,
};
