import { io } from 'socket.io-client';
import { toScriptDocument } from './mobile-scripts.mjs';
import { takeoverRows } from './script-source.mjs';
import { AppError } from './theater.mjs';

// The live session of a play, shared with the pages of the old Skript service (docs/operations.md).
// One connection per requested play; no shared-room traffic until somebody opens the session.
//
// A play that is not taken over is directed there: the app waits for the answer, and cue ids and
// revisions must match. A play taken over is directed in the app: `focus` answers at once, and
// `follow` brings the mark to the old stage view in the background, however long that takes. The
// two texts drift apart from then on, so only cue ids count and no revision is sent or compared.
export class ScriptFocusBridge {
  constructor(theater, { url, password, socketFactory = io }) {
    this.theater = theater; this.url = url; this.password = password; this.socketFactory = socketFactory; this.rooms = new Map(); this.tables = new Map();
    this.timer = setInterval(() => { for (const [id, r] of this.rooms) if (Date.now() - r.touched > 600000) { r.socket.disconnect(); this.rooms.delete(id); } }, 60000);
    this.timer.unref?.();
  }
  close() { clearInterval(this.timer); for (const r of this.rooms.values()) r.socket.disconnect(); this.rooms.clear(); }
  wait(socket, event, predicate = () => true) {
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => { socket.off(event, listener); reject(new AppError(502, 'Die Verbindung zum Skriptdienst antwortet nicht.')); }, 7000);
      const listener = data => { if (!predicate(data)) return; clearTimeout(timer); socket.off(event, listener); resolve(data); };
      socket.on(event, listener);
    });
  }
  /**
   * The room of a play, not connected yet. For a play taken over, `marked` counts the marks set in
   * the app and `sent` is the last of them the old service has confirmed; `joined`: it has told where
   * it stands; `led`: the app directed there when the connection broke; `busy`: `sync` is running.
   */
  open(productionId) {
    const socket = this.socketFactory(this.url, { transports: ['websocket', 'polling'], forceNew: true, autoConnect: false, reconnection: true });
    const r = { socket, touched: Date.now(), director: null, isDirector: false, joined: false, led: false, marked: 0, sent: 0, busy: false }; this.rooms.set(productionId, r);
    const director = data => { if (data.success === false) return; r.director = data.director === 'Niemand' ? null : data.director; r.isDirector = data.isDirector === true; };
    socket.on('set_director', director);
    socket.on('director_takeover', data => { r.director = data.newDirector; r.isDirector = data.isDirector === true; });
    socket.on('unset_director', () => { r.director = null; r.isDirector = false; });
    socket.on('disconnect', () => { r.led ||= r.isDirector; r.isDirector = false; r.joined = false; });
    socket.on('connect_error', e => { if (this.inApp(productionId)) this.complain(`not reachable (${e?.message})`); });
    socket.on('connect', () => {
      r.lastSequence = null;
      if (this.inApp(productionId)) { this.sync(productionId, r); return; }
      this.accept(productionId, r, { playId: productionId, cueId: null }, true);
      socket.emit('join_play', { playId: productionId });
    });
    socket.on('marker_update', data => this.accept(productionId, r, data));
    socket.on('marker_clear', data => this.accept(productionId, r, { ...data, cueId: null }, true));
    return r;
  }
  async room(productionId) {
    let r = this.rooms.get(productionId);
    if (r) { r.touched = Date.now(); if (!r.socket.connected) throw new AppError(502, 'Die Skriptsitzung wird neu verbunden. Bitte erneut versuchen.'); return r; }
    r = this.open(productionId);
    const joined = this.wait(r.socket, 'set_director');
    r.socket.connect();
    try { await joined; return r; } catch (e) { r.socket.disconnect(); this.rooms.delete(productionId); throw e; }
  }
  accept(productionId, room, data, cleared = false) {
    if (data.playId !== productionId) return;
    const s = this.theater.store, doc = s.get('scripts', productionId), app = this.inApp(productionId);
    // For a play taken over the app goes first. What was marked over there before we joined is old,
    // while we direct every mark is our own coming back, and one of ours may still be on its way.
    if (app && (!room.joined || room.isDirector || room.sent !== room.marked)) return;
    if (!doc || (!app && !cleared && data.scriptRevision !== doc.revision)) return;
    const cue = !cleared ? doc.cues.find(c => c.id === data.cueId) : null;
    if (!cleared && !cue) return;
    if (Number.isSafeInteger(data.sequence) && room.lastSequence != null && data.sequence <= room.lastSequence) return;
    room.lastSequence = Number.isSafeInteger(data.sequence) ? data.sequence : null;
    const old = s.get('focus', productionId);
    s.put('focus', productionId, { productionId, revision: doc.revision, sequence: (old?.sequence ?? 0) + 1, cueId: cue?.id ?? null, cueOrdinal: cue?.ordinal ?? null, sceneId: cue?.sceneId ?? null, director: room.director ? { id: 'skript', name: room.director } : null, updatedAt: new Date().toISOString(), source: 'skript' });
  }
  /** Whether the app is where the script is written, and so where the play is directed. */
  inApp(productionId) { return this.theater.store.get('productions', productionId)?.scriptSource === 'app'; }
  /**
   * Where the cues stand on the old page, which keeps showing the table that was taken over. Null
   * for a play that began in the app: the old service does not know it.
   */
  table(productionId) {
    if (!this.tables.has(productionId)) {
      const rows = takeoverRows(this.theater.store, productionId);
      if (!rows) return null;
      this.tables.set(productionId, new Map(toScriptDocument(productionId, rows).cues.map(c => [c.id, c.ordinal])));
    }
    return this.tables.get(productionId);
  }
  /** The cue that marks `cueId` on the old page: the same one, or the last before it that is known there. */
  stageCue(productionId, cueId) {
    const places = this.table(productionId), { cues } = this.theater.store.get('scripts', productionId);
    const end = cues.findIndex(c => c.id === cueId) + 1, known = c => !c.isAutoMic && places.has(c.id);
    const before = cues.slice(0, end).findLast(known), after = cues.slice(end).find(known);
    // An automatic microphone cue keeps its id while the lines around it change. It only counts if
    // it stands between the same lines there, or the stage view would jump.
    const from = before ? places.get(before.id) : -1, to = after ? places.get(after.id) : Infinity;
    const mic = cues.slice(cues.indexOf(before) + 1, end).findLast(c => places.get(c.id) > from && places.get(c.id) < to);
    return (mic ?? before)?.id ?? null;
  }
  /** Keeps the old pages at the mark of a play taken over. Never fails and nobody waits for it. */
  follow(productionId, marked) {
    try {
      if (!this.table(productionId)) return;
      const r = this.rooms.get(productionId) ?? this.open(productionId);
      r.touched = Date.now();
      if (marked) r.marked++;
      // New, or sent away by the old service: only then does the client not connect again by itself.
      if (!r.socket.active) r.socket.connect();
      this.sync(productionId, r);
    } catch (e) { this.complain(e.message); }
  }
  /**
   * Joins the room and sends the mark of the app until the old service has it. One step at a time,
   * because it handles messages side by side, and always the mark as it is by then: whatever was
   * marked in between is left out. Ends without a connection; `connect` starts it again.
   */
  async sync(productionId, r) {
    if (r.busy) return;
    r.busy = true;
    try {
      while (r.socket.connected && (!r.joined || r.sent !== r.marked)) {
        if (!r.joined) {
          // The answer comes after the mark the old service still has, see accept().
          if (!await this.ask(r, 'join_play', { playId: productionId })) continue;
          r.joined = true; this.reason = null;
          // The connection broke while the app directed, and the old service may have started anew:
          // the mark again, unless somebody directs there by now.
          if (r.led && !r.director) r.marked++;
          r.led = false;
          continue;
        }
        const { marked } = r, mark = () => this.theater.store.get('focus', productionId), name = mark()?.director?.name || 'Theater-App';
        if (!r.isDirector || r.director !== name) {
          if (!await this.ask(r, 'set_director', { name, password: this.password })) continue;
          // Tried again with the next mark.
          if (!r.isDirector) { r.sent = marked; this.complain('it does not let the app direct (director password?)'); continue; }
        }
        const cueId = this.stageCue(productionId, mark()?.cueId);
        if (!await (cueId ? this.ask(r, 'set_marker', { protocolVersion: 2, playId: productionId, cueId }) : this.ask(r, 'clear_marker'))) continue;
        r.sent = marked;
      }
    } catch (e) { this.complain(e.message); } finally { r.busy = false; }
  }
  /**
   * Sends a message and waits until the old service has dealt with it. False if the connection
   * broke; without an answer it is given up and a new one begins.
   */
  ask(r, event, ...data) {
    return new Promise(resolve => {
      const done = answered => { clearTimeout(timer); r.socket.off('disconnect', lost); resolve(answered); };
      const lost = () => done(false);
      const timer = setTimeout(() => { done(false); this.complain(`no answer to ${event}`); r.socket.disconnect().connect(); }, 7000);
      r.socket.on('disconnect', lost);
      r.socket.emit(event, ...data, () => done(true));
    });
  }
  /** Says in the log why the old pages do not follow, once until they do again. */
  complain(reason) { if (this.reason !== reason) console.error('Skript service:', this.reason = reason); }
  async focus(uid, productionId, body) {
    if (this.inApp(productionId)) {
      const focus = this.theater.focus(uid, productionId, body);
      this.follow(productionId, !!body);
      return focus;
    }
    const t = this.theater, current = t.focus(uid, productionId);
    const r = await this.room(productionId);
    if (body) {
      const doc = t.store.get('scripts', productionId);
      if (!current.canDirect) throw new AppError(403, 'Du hast keine Regieberechtigung für dieses Stück.');
      if (body.revision !== doc.revision || (body.sequence != null && body.sequence !== t.focus(uid, productionId).sequence)) throw new AppError(409, 'Fassung oder Regiemarkierung wurde zwischenzeitlich geändert.', 'version_conflict');
      const cue = doc.cues.find(c => c.id === body.cueId);
      if (body.cueId != null && !cue) throw new AppError(400, 'Textstelle nicht gefunden.');
      if (!this.password) throw new AppError(409, 'Für die gemeinsame Skript-Regie fehlt die Serverkonfiguration.');
      const name = t.profile(t.account(uid)).displayName;
      if (!r.isDirector || r.director !== name) {
        // Both a first director and a takeover have explicit server responses.
        const result = new Promise((resolve, reject) => {
          const timer = setTimeout(() => { cleanup(); reject(new AppError(502, 'Die Regie konnte nicht übernommen werden.')); }, 7000);
          const cleanup = () => { clearTimeout(timer); r.socket.off('set_director', accept); r.socket.off('director_takeover', accept); };
          const accept = data => { if (data.isDirector === true || data.success === false) { cleanup(); resolve(data); } };
          r.socket.on('set_director', accept); r.socket.on('director_takeover', accept);
        });
        r.socket.emit('set_director', { name, password: this.password });
        const response = await result;
        if (response.success === false) throw new AppError(502, 'Der Skriptdienst hat die Regieanmeldung abgelehnt.');
      }
      const event = cue ? 'marker_update' : 'marker_clear';
      const ack = this.wait(r.socket, event, d => d.playId === productionId && (!cue || d.cueId === cue.id));
      r.socket.emit(cue ? 'set_marker' : 'clear_marker', cue ? { protocolVersion: 2, playId: productionId, scriptRevision: doc.revision, cueId: cue.id, ordinal: cue.ordinal } : undefined);
      await ack;
    }
    return { ...t.focus(uid, productionId), connected: r.socket.connected, source: 'skript', director: r.director ? { id: 'skript', name: r.director } : null };
  }
}
