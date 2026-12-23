import { readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { setTimeout as pause } from 'node:timers/promises';
import { berlinDateTime, eventNotificationBody, voidedByCancellation } from './event-notification.mjs';
import { implicitYes, inAudience } from './theater.mjs';
import { theaterEmailHtml } from './email-template.mjs';

const maxAgeMs = 23 * 3600000; // Resend retains idempotency keys for 24 hours.

export class ResendEmail {
  constructor({ apiKey = '', from = '', replyTo = '', fetchImpl = fetch } = {}) {
    this.apiKey = apiKey; this.from = from; this.replyTo = replyTo; this.fetch = fetchImpl;
    this.configured = !!apiKey && !!from && !/[\r\n]/.test(from + replyTo);
  }
  async send({ to, subject, text, html, idempotencyKey }) {
    if (!this.configured) throw Object.assign(new Error('Email is not configured'), { code: 'email_unavailable', retryable: false });
    const delay = (this.nextSendAt ?? 0) - Date.now();
    if (delay > 0) await pause(delay);
    this.nextSendAt = Date.now() + 600;
    const response = await this.fetch('https://api.resend.com/emails', {
      method: 'POST', redirect: 'error', signal: AbortSignal.timeout(15000),
      headers: { Authorization: `Bearer ${this.apiKey}`, 'Content-Type': 'application/json', 'Idempotency-Key': idempotencyKey },
      body: JSON.stringify({ from: this.from, to: [to], subject, text, html, ...(this.replyTo ? { reply_to: this.replyTo } : {}) }),
    });
    const data = await response.json().catch(() => ({}));
    if (!response.ok || !data.id) throw Object.assign(new Error('Email provider rejected the message'), { code: `resend_${response.status}`, retryable: response.ok || response.status === 429 || response.status >= 500 });
    return data.id;
  }
}

export function emailFromEnvironment(env = process.env) {
  const apiKey = env.RESEND_API_KEY_FILE ? readFileSync(env.RESEND_API_KEY_FILE, 'utf8').trim() : env.RESEND_API_KEY ?? '';
  return new ResendEmail({ apiKey, from: env.EMAIL_FROM ?? '', replyTo: env.EMAIL_REPLY_TO ?? '' });
}

export function eventEmail(job, event, appOrigin) {
  const link = new URL('/', appOrigin);
  if (link.protocol !== 'https:' || link.username || link.password) throw new Error('HTTPS app origin required');
  const subject = (job.test ? 'Theater-App: Test-E-Mail' : `${job.cancelled ? job.seriesCount ? 'Termine abgesagt' : 'Termin abgesagt' : job.series && job.change ? 'Terminserie geändert' : job.series && job.extended ? 'Terminserie verlängert' : job.series ? 'Neue Terminserie' : job.newEvent ? 'Neuer Termin' : job.change ? 'Termin aktualisiert' : job.remindOpen ? 'Rückmeldung fehlt' : job.planned ? 'Du bist eingeplant' : 'Erinnerung'}: ${event.title}`).replace(/[\r\n]/g, ' ').slice(0, 200);
  // The "Du bist eingeplant" reminder opens the decline right away (older apps just open the event).
  if (event) link.searchParams.set('target', `theaterapp://app/events/${encodeURIComponent(event.id)}${job.planned ? '?intent=decline' : ''}`);
  // A series is announced (or cancelled) by a single email about its next occurrence.
  const body = job.test ? 'Deine Test-E-Mail ist da.'
    : job.cancelled && job.seriesCount ? `${job.seriesCount} Termine der Serie entfallen, ab ${eventNotificationBody(event)}.`
      : job.series && job.change ? `${job.body}.` // "Gilt für n Termine ab <first changed occurrence>"
        : job.series && !job.cancelled ? `${job.body} ${job.extended ? 'Erster neuer Termin' : 'Erster Termin'}: ${eventNotificationBody(event)}`
          : job.planned ? `${eventNotificationBody(event)}. Kannst du nicht? Bitte in der App absagen.`
            : job.cancelled && job.reason ? `${eventNotificationBody(event)} · Grund: ${job.reason}` : eventNotificationBody(event);
  const footer = 'Termin-E-Mails kannst du in der App unter Ich → Einstellungen → Benachrichtigungen ausschalten.';
  const kind = job.test ? 'E-Mail eingerichtet' : subject.slice(0, subject.indexOf(':'));
  const series = job.series || job.seriesCount;
  const message = job.test ? 'Deine Test-E-Mail ist da. So erreichen dich die Termin-E-Mails aus deiner Theater-App.'
    : series ? body
      : job.cancelled ? 'Dieser Termin entfällt.'
        : job.planned ? 'Du bist eingeplant. Kannst du nicht? Bitte sag in der App ab.'
          : job.remindOpen ? 'Deine Rückmeldung zu diesem Termin fehlt noch. Gib bitte in der App Bescheid, ob du dabei bist.'
            : job.change ? 'Für diesen Termin gibt es eine Änderung. Hier findest du die aktuellen Angaben.'
              : job.newEvent ? 'Ein neuer Termin für dich und dein Ensemble. Alle Einzelheiten findest du in der App.'
                : 'Dein Termin steht an. Hier sind die Angaben für deine Planung.';
  const details = job.test || series ? [] : [
    ['Wann', berlinDateTime(event.startsAt)],
    ['Wo', event.place],
    ['Grund der Absage', job.cancelled ? job.reason : null],
  ].filter(([, value]) => value);
  return { subject, text: `${subject}\n\n${body}\n\nTheater-App öffnen: ${link.href}\n\n${footer}`,
    html: theaterEmailHtml({
      preview: `${subject}. ${body}`,
      eyebrow: kind,
      title: job.test ? 'Die Verbindung steht.' : event.title,
      body: message,
      details,
      actionLabel: job.planned ? 'Termin ansehen oder absagen' : 'Theater-App öffnen',
      actionUrl: link.href,
      footer,
    }) };
}

// Auto-accepted events: people without an own answer attend (see implicitYes).
const attendsImplicitly = (s, event, personId) => implicitYes(s, event, s.get('members', personId), s.get('responses', `${event.id}:${personId}`)?.status ?? null);

function eligibleRecipient(s, a, job, event) {
  return a?.status === 'approved' && a.personId && a.emailVerified === true && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(a.email ?? '') && !/\.(?:test|invalid)$/i.test(a.email) && s.get('members', a.personId)?.active
    && (!job.recipientPersonIds || job.recipientPersonIds.includes(a.personId))
    && (job.test || (event && s.get('reminders', a.personId)?.emailEnabled === true && inAudience(s.get('members', a.personId), job, s) && inAudience(s.get('members', a.personId), event, s)
      && ((!job.change && !job.cancelled) || (s.get('reminders', a.personId)?.changes ?? true))
      && (job.change || job.newEvent || job.cancelled || s.get('responses', `${event.id}:${a.personId}`)?.status !== 'no')
      && (!job.remindOpen || (!['yes', 'late', 'no'].includes(s.get('responses', `${event.id}:${a.personId}`)?.status) && !attendsImplicitly(s, event, a.personId)))
      // "Du bist eingeplant" follows its push switch and is void once the person answered or is absent.
      && (!job.planned || (s.get('reminders', a.personId)?.eventPlanned !== false && attendsImplicitly(s, event, a.personId)))));
}

/** Every recipient is rechecked before sending. Accepted recipients are never retried. */
export async function deliverEmail(theater, email, appOrigin, now = new Date()) {
  if (!theater.emailEnabled || !email?.configured) return;
  const s = theater.store, at = +now;
  let sent = 0;
  for (const job of s.all('emailJobs').filter(j => j.status === 'pending' && Date.parse(j.nextAttemptAt) <= at).sort((a, b) => a.createdAt.localeCompare(b.createdAt)).slice(0, 20)) {
    if (at - Date.parse(job.createdAt) >= maxAgeMs) { s.put('emailJobs', job.id, { ...job, status: 'expired', finishedAt: now.toISOString() }); continue; }
    const event = job.cancelled ? job.event : s.get('events', job.data?.eventId);
    if (!job.test && (!event || Date.parse(event.endsAt ?? event.startsAt) <= at)) { s.put('emailJobs', job.id, { ...job, status: 'obsolete', finishedAt: now.toISOString() }); continue; }
    if (voidedByCancellation(s, job) || (!job.cancelled && job.eventVersion !== undefined && event?.version !== job.eventVersion)) { s.put('emailJobs', job.id, { ...job, status: 'obsolete', finishedAt: now.toISOString() }); continue; }
    const accounts = s.accounts().filter(a => eligibleRecipient(s, a, job, event));
    const accepted = new Set(job.acceptedRecipientIds ?? []), permanent = new Set(job.failedRecipientIds ?? []);
    let retry = false, deferred = false;
    for (const a of accounts) {
      const current = s.account(a.uid), currentEvent = job.cancelled ? job.event : s.get('events', job.data?.eventId);
      if (!eligibleRecipient(s, current, job, currentEvent)) continue;
      const recipient = createHash('sha256').update(current.uid + ':' + current.email.toLowerCase()).digest('hex');
      if (accepted.has(recipient) || permanent.has(recipient)) continue;
      if (sent >= 20) { deferred = true; break; }
      sent++;
      try {
        if (!job.payload) { job.payload = eventEmail(job, currentEvent, appOrigin); s.put('emailJobs', job.id, job); }
        await email.send({ to: current.email, ...job.payload, idempotencyKey: `theater-event-${job.id}-${recipient}` });
        accepted.add(recipient);
      } catch (error) {
        job.lastError = error.code ?? 'email_unavailable';
        if (error.retryable === false) permanent.add(recipient); else retry = true;
      }
      s.put('emailJobs', job.id, { ...job, acceptedRecipientIds: [...accepted], failedRecipientIds: [...permanent] });
    }
    const attempts = (job.attempts ?? 0) + (retry ? 1 : 0);
    const pending = deferred || retry && attempts < 6;
    s.put('emailJobs', job.id, { ...job, acceptedRecipientIds: [...accepted], failedRecipientIds: [...permanent], accepted: accepted.size, failed: permanent.size, attempts,
      status: pending ? 'pending' : retry || permanent.size ? 'failed' : accepted.size ? 'accepted_by_provider' : 'no_recipients', nextAttemptAt: new Date(at + 60000 * 2 ** Math.min(attempts - 1, 5)).toISOString(), finishedAt: pending ? null : now.toISOString() });
    if (sent >= 20) break;
  }
}
