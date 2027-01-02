part of '../app_controller.dart';

/// A snapshot asked for alongside the check of the access, with the number of
/// changes the server had confirmed by then and the state it may repeat.
typedef _EarlySnapshot = ({
  int version,
  String? knownTag,
  Future<SnapshotAnswer> answer,
});

/// Changes the server confirmed that are neither shown as sent nor stored
/// yet, oldest first, with the snapshot from before them.
typedef _Acknowledged = ({JsonMap base, List<PendingAction> actions});

/// The outbox: queueing, draining, retrying and the snapshot refresh.
extension SyncController on AppController {
  /// Queues [body] and sends it right away when possible. Throws when the
  /// server rejected the change; otherwise says whether it is already
  /// confirmed ([ActionOutcome.synced]) or still waits in the outbox
  /// ([ActionOutcome.queued]).
  Future<ActionOutcome> performAction(JsonMap body) async =>
      (await performActionWithResult(body)).outcome;

  /// Like [performAction], but also hands over the server's reply (for
  /// example `pushQueued` or `recipients`) once the change is confirmed.
  Future<ActionResult> performActionWithResult(JsonMap body) async {
    final id = await _enqueue(body);
    return _resultOf(id);
  }

  /// Sends [body] straight to the server and never through the outbox, for
  /// admin changes that must not wait offline and apply later (account
  /// rights). Throws when the server refused it or could not be reached;
  /// after an [ApiException.retryable] error it is open whether the change
  /// arrived.
  Future<JsonMap> performActionOnline(JsonMap body) async {
    _mutationVersion++;
    final result = await remote(
      '/actions',
      method: 'POST',
      body: body,
      idempotencyKey: _uuid(),
    );
    _mutationVersion++;
    return result;
  }

  /// The result of the outbox entry [id] right after it was handed over:
  /// throws its rejection, else reports whether it is still queued.
  ActionResult _resultOf(String id) {
    final rejection = _rejections.remove(id);
    if (rejection != null) throw rejection;
    final pending = _outbox.where((a) => a.id == id).firstOrNull;
    if (pending != null && pending.failed) {
      throw ApiException(
        pending.lastErrorCode == 'version_conflict'
            ? 'Inzwischen geändert – aktueller Stand geladen.'
            : pending.lastError ?? 'Die Änderung wurde abgelehnt.',
        statusCode: pending.lastStatus ?? 409,
        code: pending.lastErrorCode,
      );
    }
    final data = _results.remove(id);
    // Demo changes never enter the outbox.
    if (!_isDemo && pending != null) {
      return const ActionResult(ActionOutcome.queued);
    }
    return ActionResult(ActionOutcome.synced, data);
  }

  /// Error codes that make a member's own change pointless to send again:
  /// it is dropped from the outbox right away instead of staying as failed.
  static const _selfResolvingCodes = {
    'closed',
    'not_found',
    'full',
    'nothing_open',
    'cooldown',
  };
  static const _selfResolvingActions = {
    'attendance',
    'poll.vote',
    'slot.book',
    'slot.cancel',
    'message.read',
    'absence.delete',
    'message.remind',
    'event.remindOpen',
    'poll.remindOpen',
    'slotPool.remindOpen',
  };

  /// Keeps only the newest [limit] entries of a transient result map.
  void _trim(Map<String, Object> entries, [int limit = 50]) {
    while (entries.length > limit) {
      entries.remove(entries.keys.first);
    }
  }

  /// Queues [payload], sends it when possible and returns its outbox id.
  Future<String> _enqueue(JsonMap payload) async {
    if (_user == null) {
      throw const ApiException('Bitte zuerst anmelden.', statusCode: 401);
    }
    if (!_user!.isApproved) {
      throw const ApiException(
        'Dein Zugang ist noch nicht freigegeben.',
        statusCode: 403,
      );
    }
    if (_user!.mustChangePassword && !_isDemo) {
      throw const ApiException(
        'Bitte zuerst das vorläufige Passwort ändern.',
        statusCode: 403,
      );
    }
    final generation = _generation;
    final action = PendingAction(
      id: _uuid(),
      payload: payload,
      createdAt: _clock(),
    );
    _error = null;
    if (_isDemo) {
      _baseSnapshot = _applyAction(
        _baseSnapshot,
        action,
        createdId: 'demo-${action.id}',
      );
      _rebuild();
      await _persistCore(generation);
      _notify();
      return action.id;
    }
    _outbox.add(action);
    try {
      await _persistCore(generation);
    } catch (_) {
      if (_current(generation)) _outbox.removeWhere((e) => e.id == action.id);
      throw const ApiException(
        'Die Änderung konnte nicht sicher auf diesem Gerät gespeichert werden. Bitte erneut versuchen.',
      );
    }
    if (!_current(generation)) return action.id;
    _rebuild();
    _notify();
    await _drain(generation);
    // After a clean send the refresh only confirms the projection, so it
    // stays silent and redraws only when the server state differs. A
    // rejection keeps the visible refresh.
    if (_current(generation) && !_isOffline) {
      await refresh(silent: _error == null);
    }
    await _settle(generation);
    return action.id;
  }

  Future<void> _drain(int generation) {
    if (_drainTask != null) return _drainTask!;
    final task = _drainQueue(generation);
    _drainTask = task;
    return task.whenComplete(() {
      if (_current(generation)) _drainTask = null;
    });
  }

  Future<void> _drainQueue(int generation) async {
    if (_isDemo || _token == null) return;
    final origin = _apiBaseUrl, token = _token!;
    while (_current(generation)) {
      final action = _outbox.where((e) => !e.failed).firstOrNull;
      if (action == null) break;
      try {
        final result = await _api.action(origin, token, action);
        if (!_current(generation)) return;
        if (result['ok'] != true) {
          throw const ApiException(
            'Der Server hat die Änderung nicht eindeutig bestätigt.',
            statusCode: 502,
          );
        }
        final previousSnapshot = _baseSnapshot;
        _baseSnapshot = _applyAction(
          _baseSnapshot,
          action,
          createdId: result['id']?.toString(),
        );
        _snapshotTag = null;
        _mutationVersion++;
        _outbox.removeWhere((e) => e.id == action.id);
        _results[action.id] = result;
        _trim(_results);
        _isOffline = false;
        // The refresh after every send shows and stores it with the snapshot,
        // in one go. A slow one does not hold it up for long.
        final earlier = _acknowledged;
        _acknowledged = (
          base: earlier?.base ?? previousSnapshot,
          actions: [...?earlier?.actions, action],
        );
        _settleTimer ??= Timer(
          AppController.settleDelay,
          () => unawaited(_settle(_generation)),
        );
        continue;
      } catch (error) {
        if (!_current(generation)) return;
        _error = _message(error);
        if (error is ApiException && error.isUnauthorized) {
          await _expire(generation, error);
          return;
        }
        if (error is! ApiException || error.retryable) {
          _isOffline = true;
          _replaceOutbox(
            _outbox.map(
              (e) => e.id == action.id ? e.withStatus('pending', _error) : e,
            ),
          );
          await _persistCore(generation);
          _forgetAcknowledged();
          _rebuild();
          _notify();
          return;
        }
        final code = error.code;
        if (code != null &&
            _selfResolvingCodes.contains(code) &&
            _selfResolvingActions.contains(action.payload['action'])) {
          // A deadline passed, a slot filled up or the target is gone:
          // sending it again cannot help. Drop it (the refresh that follows
          // every send loads the current state) and report it to the caller.
          _outbox.removeWhere((e) => e.id == action.id);
          _rejections[action.id] = error;
          _trim(_rejections);
          await _persistCore(generation);
          if (_current(generation)) {
            _forgetAcknowledged();
            _rebuild();
            _notify();
          }
          continue;
        }
        // Invalid/forbidden/conflicting actions are visible and rolled back,
        // rather than retried forever or shown as successfully synchronized.
        // A `version_conflict` keeps the entry, too: its payload is the
        // member's draft. The refresh after sending loads the current state.
        var afterRejectedAction = false;
        final rejectedEventId = _versionedEventId(action.payload);
        _replaceOutbox(
          _outbox.map((pending) {
            if (pending.id == action.id) {
              afterRejectedAction = true;
              return pending.withStatus(
                'failed',
                _error,
                error.statusCode,
                error.code,
              );
            }
            if (afterRejectedAction &&
                !pending.failed &&
                rejectedEventId != null &&
                _versionedEventId(pending.payload) == rejectedEventId) {
              // Later projected versions depend on the preceding save succeeding.
              // Keep the original base version for explicit retry as well, so a
              // coincidentally matching foreign version cannot be overwritten.
              return PendingAction(
                id: pending.id,
                payload: {
                  ...pending.payload,
                  'version':
                      action.payload['version'] ??
                      jsonList(_baseSnapshot['events'])
                          .map(readJsonMap)
                          .where((e) => e['id'] == rejectedEventId)
                          .map((e) => intValue(e['version'], 1))
                          .firstOrNull ??
                      1,
                },
                createdAt: pending.createdAt,
                status: 'failed',
                lastError:
                    'Eine frühere Terminänderung wurde abgelehnt. Lade den aktuellen Termin und prüfe deinen Entwurf vor dem Speichern.',
              );
            }
            return pending;
          }),
        );
        await _persistCore(generation);
      }
      if (_current(generation)) {
        _forgetAcknowledged();
        _rebuild();
        _notify();
      }
    }
  }

  void _forgetAcknowledged() {
    _acknowledged = null;
    _settleTimer?.cancel();
    _settleTimer = null;
  }

  /// Shows and stores what the server confirmed, unless a refresh already
  /// did. Until then the stored outbox still holds the change; sent again
  /// with the same key after a restart, the server only repeats its answer.
  Future<void> _settle(int generation) async {
    if (!_current(generation) || _acknowledged == null) return;
    await _storeAcknowledged(generation);
    if (!_current(generation)) return;
    _rebuild();
    _notify();
  }

  /// Stores the state with the changes the server confirmed. Returns false
  /// when that failed: they are pending again, as in the stored copy, and
  /// keep their keys, so sending them again is safe server-side.
  Future<bool> _storeAcknowledged(int generation) async {
    final acknowledged = _acknowledged;
    _forgetAcknowledged();
    try {
      await _persistCore(generation);
      return true;
    } catch (_) {
      if (acknowledged == null) rethrow;
      if (!_current(generation)) return false;
      _baseSnapshot = {
        ...acknowledged.base,
        // The access check updates it on its own.
        if (_baseSnapshot.containsKey('user')) 'user': _baseSnapshot['user'],
      };
      _snapshotTag = null;
      for (final action in acknowledged.actions) {
        _results.remove(action.id);
      }
      _outbox.insertAll(0, acknowledged.actions);
      _error =
          'Die Serverbestätigung konnte lokal nicht gespeichert werden. Die Änderung bleibt zur sicheren Wiederholung vorgemerkt.';
      _isOffline = true;
      return false;
    }
  }

  Future<void> retryPending() => refresh();
  Future<void> retryFailed(String id) async {
    final generation = _generation;
    // A new idempotency key is required: the server may cache a rejected result.
    final action = _outbox.where((e) => e.id == id && e.failed).firstOrNull;
    if (action == null) return;
    final replacement = PendingAction(
      id: _uuid(),
      payload: action.payload,
      createdAt: _clock(),
    );
    _replaceOutbox(_outbox.map((e) => e.id == id ? replacement : e));
    try {
      await _persistCore(generation);
    } catch (_) {
      if (_current(generation)) {
        _replaceOutbox(_outbox.map((e) => e.id == replacement.id ? action : e));
      }
      rethrow;
    }
    if (!_current(generation)) return;
    _rebuild();
    _notify();
    await _drain(generation);
    if (_current(generation) && !_isOffline) await refresh();
    await _settle(generation);
  }

  Future<void> discardAction(String id) async {
    final generation = _generation;
    if (_drainTask != null) await _drainTask;
    if (!_current(generation)) return;
    _outbox.removeWhere((e) => e.id == id);
    _rebuild();
    await _persistCore(generation);
    _notify();
  }

  /// Sends queued changes and loads a fresh snapshot. A [silent] refresh (the
  /// automatic background sync) leaves [busy] untouched; [isRefreshing] still
  /// reports it. [accessChecked] skips the `/auth/session` check of a
  /// Firebase account because the caller has just made it.
  Future<void> refresh({bool silent = false, bool accessChecked = false}) =>
      _startRefresh(silent: silent, accessChecked: accessChecked);

  /// [refresh] with the snapshot the caller has [early] asked for.
  Future<void> _startRefresh({
    required bool silent,
    required bool accessChecked,
    _EarlySnapshot? early,
  }) {
    if (_user == null) return Future.value();
    // The first sync after a cache-first start waits for Firebase.
    final starting = _startSync;
    if (starting != null) {
      if (!silent) _busyUntil(starting);
      return starting;
    }
    final running = _refreshTask;
    if (running != null) {
      // Someone waits for a silent refresh: show its progress from now on.
      if (!silent && _refreshSilent) _busyUntil(running);
      return running;
    }
    final generation = _generation;
    _refreshSilent = silent;
    final task = _refresh(
      generation,
      silent: silent,
      accessChecked: accessChecked,
      early: early,
    );
    _refreshTask = task;
    return task.whenComplete(() {
      if (_current(generation)) _refreshTask = null;
    });
  }

  void _busyUntil(Future<void> task) {
    final generation = _generation;
    _refreshSilent = false;
    _busyCount++;
    _notify();
    unawaited(
      task.catchError((Object _) {}).whenComplete(() {
        if (_current(generation)) {
          _busyCount = max(0, _busyCount - 1);
          _notify();
        }
      }),
    );
  }

  /// Whether the background sync asks `/auth/session` again; in between the
  /// snapshot itself proves the access (see [_refresh]).
  bool get _accessCheckDue {
    final at = _accessCheckedAt;
    if (at == null || !hasAccess) return true;
    final age = _clock().difference(at);
    return age.isNegative || age >= AppController.accessCheckInterval;
  }

  /// Checks the access and meanwhile asks for the snapshot, which would
  /// otherwise wait for it. The answer is used only after the check went
  /// well: whoever calls this must look at the session and [hasAccess] first
  /// and drops it otherwise, unread. [_refresh] makes sure that it belongs to
  /// the signed-in user and is not older than a change or the check itself.
  ///
  /// Null when there is nothing to ask ahead: without access so far, or while
  /// changes wait to be sent, which come first.
  Future<_EarlySnapshot?> _checkAccessAndAsk() async {
    final access = refreshAccess(refreshData: false);
    final token = _token;
    final early = token == null || !hasAccess || _outbox.any((e) => !e.failed)
        ? null
        : _askSnapshot(_apiBaseUrl, token);
    // An error is reported by the refresh that uses the answer.
    early?.answer.ignore();
    await access;
    return early;
  }

  _EarlySnapshot _askSnapshot(String origin, String token) => (
    version: _mutationVersion,
    knownTag: _snapshotTag,
    answer: _api.snapshot(origin, token, knownTag: _snapshotTag),
  );

  Future<void> _refresh(
    int generation, {
    bool silent = false,
    bool accessChecked = false,
    _EarlySnapshot? early,
  }) async {
    if (_isDemo) {
      _error = null;
      _lastSync = _clock();
      _notify();
      return;
    }
    final origin = _apiBaseUrl, token = _token!;
    if (!silent) _busyCount++;
    _refreshing = true;
    // A background refresh shows nothing while it runs. Every notification
    // rebuilds the visible screen, which made scrolling on the web stutter.
    final quietStart = silent && _error == null;
    var quietEnd = false;
    _error = null;
    if (!quietStart) _notify();
    try {
      if (_identity != null && !accessChecked && _accessCheckDue) {
        early = await _checkAccessAndAsk();
        if (!_current(generation) || !hasAccess) return;
      }
      await _drain(generation);
      if (!_current(generation)) return;
      SnapshotAnswer answer;
      // If an action commits while an older snapshot is in flight, fetch again
      // before installing it. Otherwise that stale response would erase the
      // already acknowledged change after its outbox entry had been removed.
      // The same goes for a snapshot asked for before the access was checked:
      // with another user than the check reported (a role taken away, a name
      // changed) it is outdated.
      // And "nothing changed" only says something about the state it names.
      while (true) {
        final ahead = early != null;
        final asked = early ?? _askSnapshot(origin, token);
        early = null;
        answer = await asked.answer;
        if (!_current(generation)) return;
        if (asked.version != _mutationVersion) continue;
        final data = answer.data;
        if (data == null
            ? asked.knownTag == _snapshotTag
            : !ahead || _sameJson(data['user'], _baseSnapshot['user'])) {
          break;
        }
      }
      final snapshot = answer.data ?? _baseSnapshot;
      if (snapshot['apiVersion'] != 1 ||
          jsonMap(snapshot['user'])['userId'] != _user?.id) {
        throw const ApiException(
          'Die Serverantwort passt nicht zu dieser Anmeldung oder API-Version.',
          statusCode: 502,
        );
      }
      var tag = answer.tag;
      // Whether the plays are those of now.
      var complete = snapshot['productions'] is List;
      if (jsonMap(snapshot['scriptService'])['available'] == false) {
        complete = false;
        snapshot['productions'] = jsonList(_baseSnapshot['productions']);
        tag = null;
      }
      final unchanged =
          silent &&
          !_isOffline &&
          _acknowledged == null &&
          _sameSnapshot(snapshot, _baseSnapshot);
      final lastSync = _lastSync;
      final renamed = tag != null && tag != _snapshotTag;
      _baseSnapshot = snapshot;
      _snapshotTag = tag;
      _lastSync = _clock();
      _isOffline = false;
      // Nothing new: keep the projected view and the stored copy. Only the
      // in-memory time of the last check moves on.
      if (unchanged) {
        quietEnd = quietStart && !_timeChangedView();
        if (renamed) {
          try {
            // Once, so that the next start can name it, too.
            await _persistCore(generation);
          } catch (_) {
            /* The stored copy stays valid without it. */
          }
        }
        // Something may have been left by an earlier start.
        if (complete && _scriptsLookedAt != generation) {
          await _forgetClosedScripts(generation);
        }
        return;
      }
      _rebuild();
      if (!await _storeAcknowledged(generation)) {
        if (!_current(generation)) return;
        _lastSync = lastSync;
        _rebuild();
        return;
      }
      if (complete) await _forgetClosedScripts(generation);
      if (_identity != null && hasAccess && _current(generation)) {
        try {
          await _storeFirebaseUser(generation, _user!);
        } catch (_) {
          /* The next changed sync or access check writes it again. */
        }
      }
    } catch (error) {
      if (_current(generation) &&
          _identity != null &&
          error is ApiException &&
          error.statusCode == 403 &&
          error.code == 'access') {
        // The access is gone: the session says how (waiting, suspended).
        try {
          await refreshAccess(refreshData: false);
        } catch (_) {
          /* The snapshot's error below stays. */
        }
        if (!_current(generation) || !hasAccess) return;
      }
      if (_current(generation)) {
        _isOffline = error is ApiException && error.retryable;
        _error = _message(error);
        if (error is ApiException && error.isUnauthorized) {
          await _expire(generation, error);
        }
      }
    } finally {
      // Without a snapshot the confirmed changes are still to be shown.
      if (_current(generation) && _acknowledged != null) {
        await _storeAcknowledged(generation);
        if (_current(generation)) _rebuild();
        quietEnd = false;
      }
      if (_current(generation)) {
        if (!silent) _busyCount = max(0, _busyCount - 1);
        _refreshing = false;
        if (!quietEnd) _notify();
      }
    }
  }

  /// Whether the time alone changed what is shown since the listeners were
  /// last told: a new day, or an event or poll that began or ended. Screens
  /// do not rebuild just for being shown again.
  bool _timeChangedView() {
    final from = _notifiedAt, now = _clock();
    if (from == null) return false;
    final before = from.toLocal(), today = now.toLocal();
    if (before.day != today.day ||
        before.month != today.month ||
        before.year != today.year) {
      return true;
    }
    bool passed(DateTime? at) =>
        at != null && at.isAfter(from) && !at.isAfter(now);
    return _events.any((e) => passed(e.startsAt) || passed(e.endsAt)) ||
        _polls.any((p) => passed(p.closesAt));
  }

  /// Whether two snapshots carry the same data; `serverTime` differs on
  /// every response and is not shown.
  bool _sameSnapshot(JsonMap next, JsonMap previous) {
    bool shown(String key) => key != 'serverTime';
    if (next.keys.where(shown).length != previous.keys.where(shown).length) {
      return false;
    }
    for (final entry in next.entries) {
      if (!shown(entry.key)) continue;
      if (!previous.containsKey(entry.key) ||
          !_sameJson(entry.value, previous[entry.key])) {
        return false;
      }
    }
    return true;
  }

  void _rebuild() {
    // Nothing mutates `view` in place, and [_applyAction] is copy-on-write,
    // so an empty outbox avoids cloning the entire snapshot altogether.
    var view = _baseSnapshot;
    for (final action in _outbox) {
      if (!action.failed) view = _applyAction(view, action);
    }
    final userJson = readJsonMap(view['user']);
    if (userJson.isNotEmpty) {
      _user = AppUser.fromJson(userJson);
    }
    final attendance = readJsonMap(view['attendanceByEvent']),
        reasons = readJsonMap(view['declineReasons']);
    final arrivals = readJsonMap(view['expectedArrivals']);
    // Ensembles and the own member record decide the audience fallback below.
    final productionPairs = <(Production, JsonMap)>[
      for (final raw in jsonList(view['productions']))
        () {
          final record = readJsonMap(raw);
          final parsed = Production.fromJson(record);
          final script = _scripts[parsed.id];
          return (script == null ? parsed : parsed.withScript(script), record);
        }(),
    ]..sort((a, b) => Production.compareNewestFirst(a.$1, b.$1));
    _productions = [for (final pair in productionPairs) pair.$1];
    _productionById = {for (final p in _productions) p.id: p};
    _productionsView = List.unmodifiable(_productions);
    _activeProductionsView = List.unmodifiable(
      _productions.where((p) => !p.archived),
    );
    _archivedProductionsView = List.unmodifiable(
      _productions.where((p) => p.archived),
    );
    _productionRecordsView = List.unmodifiable([
      for (final pair in productionPairs) pair.$2,
    ]);
    final rawMembers = jsonList(view['members']);
    final memberRecords = <JsonMap>[];
    final members = <TheaterMember>[];
    for (final raw in rawMembers) {
      final record = readJsonMap(raw);
      memberRecords.add(record);
      members.add(TheaterMember.fromJson(record));
    }
    _members = members;
    _memberById = {for (final m in members) m.id: m};
    _membersView = List.unmodifiable(members);
    _memberRecordsView = List.unmodifiable(memberRecords);
    final me = _audienceMember();
    // Before the events: own absences decide implicit attendance below.
    _absences = [
      for (final raw in jsonList(view['absences']))
        Absence.fromJson(readJsonMap(raw)),
    ]..sort((a, b) => a.from.compareTo(b.from));
    _absencesView = List.unmodifiable(_absences);
    _events =
        [
          for (final raw in jsonList(view['events']))
            () {
              final json = readJsonMap(raw);
              final event = TheaterEvent.fromJson(json);
              final projected = event.copyWith(
                // Older servers send no `addressedToMe`; admins receive every
                // event there, so the event's audience decides for them.
                addressedToMe: json.containsKey('addressedToMe') || me == null
                    ? null
                    : me.inAudience(
                        event.roleIds,
                        event.personIds,
                        ensemblesOf(event.productionIds),
                      ),
                response: textValue(attendance[event.id], event.response),
                declineReason: textValue(
                  reasons[event.id],
                  event.declineReason,
                ),
                expectedArrivalAt: dateValue(arrivals[event.id])?.toLocal(),
                clearExpectedArrival:
                    arrivals.containsKey(event.id) &&
                    arrivals[event.id] == null,
              );
              // Mirrors the server's `implicitYes` (theater.mjs): queued answers
              // and absences change it offline, so the local rule decides.
              final start = projected.startsAt;
              return projected.copyWith(
                implicitYes:
                    projected.autoAccept &&
                    !projected.cancelled &&
                    !projected.fromSlotPool &&
                    projected.addressedToMe &&
                    !const {'yes', 'late', 'no'}.contains(projected.response) &&
                    !(start != null &&
                        _absences.any((a) => a.coversDay(start))),
              );
            }(),
        ]..sort(
          (a, b) => (a.startsAt ?? DateTime(9999)).compareTo(
            b.startsAt ?? DateTime(9999),
          ),
        );
    _eventById = {for (final e in _events) e.id: e};
    _eventsView = List.unmodifiable(_events);
    _polls = [
      for (final raw in jsonList(view['polls']))
        Poll.fromJson(readJsonMap(raw)),
    ];
    _pollsView = List.unmodifiable(_polls);
    _slotPools = List.unmodifiable(
      jsonList(view['slotPools']).map(readJsonMap),
    );
    _messagesView = List.unmodifiable(
      jsonList(view['messages']).map(readJsonMap),
    );
    final pendingAccounts = [
      for (final raw in jsonList(view['pendingAccounts'])) readJsonMap(raw),
    ];
    _pendingAccountsView = List.unmodifiable(pendingAccounts);
    var openRegs = 0;
    for (final a in pendingAccounts) {
      if (a['status'] == 'pending' && a['identityReady'] == true) openRegs++;
    }
    _openRegistrationCount = openRegs;
    _personRolesView = List.unmodifiable(
      jsonList(view['personRoles']).map(readJsonMap),
    );
    _memberAttendanceByEventView = Map.unmodifiable(
      readJsonMap(_baseSnapshot['memberAttendanceByEvent']),
    );
    _implicitAttendanceByEventView = Map.unmodifiable(
      readJsonMap(_baseSnapshot['implicitAttendanceByEvent']),
    );
    _arrivalsByEventView = Map.unmodifiable(
      readJsonMap(_baseSnapshot['arrivalsByEvent']),
    );
    final autoRaw = readJsonMap(view['autoCheckinsByEvent']);
    _autoCheckinsByEvent = autoRaw.isEmpty
        ? const {}
        : {
            for (final entry in autoRaw.entries)
              entry.key: Set.unmodifiable({
                for (final id in jsonList(entry.value)) intValue(id),
              }),
          };
    final reminders = readJsonMap(view['reminders']);
    _reminders = {
      for (final key in ['dayBefore', 'twoHours', 'changes', 'emailEnabled'])
        key: reminders[key] == true,
      // Push kinds are on unless switched off.
      for (final key in ['lateDeclines', ...memberPushKeys, ...adminPushKeys])
        key: reminders[key] != false,
    };
    _remindersView = Map.unmodifiable(_reminders);
    final customMinutes = reminders['customMinutes'];
    _customReminderMinutes = customMinutes is num
        ? customMinutes.toInt()
        : null;
    _checkinsByEvent = jsonMap(view['checkinsByEvent']);
    _checkinsByEventView = Map.unmodifiable(_checkinsByEvent);
    _checkinVersions = jsonMap(view['checkinVersions']);
    _checkinVersionsView = Map.unmodifiable(_checkinVersions);
    _capabilities = jsonMap(view['capabilities']);
    _capabilitiesView = Map.unmodifiable(_capabilities);
    _features = {
      for (final f in jsonList(_capabilities['features'])) f.toString(),
    };
    _dataVersion++;
  }

  /// The signed-in admin as a member, to decide audiences that older servers
  /// do not decide for them; null for members (the server only sends what
  /// they are invited to) and for admins without a person record.
  TheaterMember? _audienceMember() {
    final user = _user, personId = user?.personId;
    if (user == null || !user.isAdmin || personId == null) return null;
    return _memberById[personId] ??
        TheaterMember(id: personId, name: user.name, roleIds: user.roleIds);
  }
}

bool _sameJson(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (!b.containsKey(entry.key) || !_sameJson(entry.value, b[entry.key])) {
        return false;
      }
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_sameJson(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}
