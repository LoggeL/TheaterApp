import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../data/api_client.dart';
import '../data/demo_data.dart';
import '../data/local_store.dart';
import '../features/casting/domain/casting.dart';
import '../features/oauth/domain/oauth_request.dart';
import '../features/script_editor/data/script_backend.dart';
import '../features/script_editor/data/session_claim.dart';
import '../features/scripts/data/script_writing.dart';
import 'models.dart';
import 'identity.dart';
import 'private_web_caches.dart';
import 'passkeys.dart';

part 'controller/bot_check.dart';
part 'controller/projection.dart';
part 'controller/session.dart';
part 'controller/passkeys.dart';
part 'controller/sync.dart';
part '../features/absences/state/absences_controller.dart';
part '../features/events/state/events_controller.dart';
part '../features/oauth/state/oauth_controller.dart';
part '../features/polls/state/polls_controller.dart';
part '../features/profile/state/profile_controller.dart';
part '../features/rehearsal/state/checkin_controller.dart';
part '../features/script_editor/state/script_editor_account.dart';
part '../features/scripts/state/scripts_controller.dart';
part '../features/settings/state/settings_controller.dart';

/// A picture on its way, shared by all who ask for it meanwhile.
class _MediaRequest {
  _MediaRequest(this.path, this.generation);
  final String path;
  final int generation;
  final answer = Completer<MediaData>();

  /// Whether each of them still needs it; null: always.
  final wanted = <bool Function()?>[];
  bool get unwanted => wanted.every((still) => still != null && !still());
}

/// Owns one signed-in account. Screens listen to this controller; all requests,
/// cache writes and queued changes are fenced against a later account switch.
class AppController extends ChangeNotifier {
  AppController({
    ApiClient? apiClient,
    LocalStore? localStore,
    CredentialStore? credentialStore,
    IdentityService? identity,
    PasskeyDevice? passkeyDevice,
    DateTime Function()? clock,
  }) : _api = apiClient ?? ApiClient(),
       _store =
           localStore ??
           (kIsWeb ? PreferencesLocalStore() : SqliteLocalStore()),
       _credentials =
           credentialStore ??
           (kIsWeb ? PreferencesCredentialStore() : SecureCredentialStore()),
       _identity = identity,
       _passkeyDevice = passkeyDevice ?? PlatformPasskeyDevice(),
       _clock = clock ?? DateTime.now {
    // A cache-first start shows stored data before Firebase has restored
    // its sign-in; requests made meanwhile wait for it.
    _api.firebaseToken = identity == null
        ? null
        : (uid) async {
            if (_identityPending) await _identityReady;
            try {
              return await identity.token(uid);
            } catch (error) {
              // A disabled or deleted account signs out like a 401.
              throw identityTokenFailure(error) ?? error;
            }
          };
  }

  /// Whether a start may show the stored data of the last approved Firebase
  /// account before Firebase has confirmed the sign-in. The snapshot's
  /// `capabilities.features` can switch it off (`noCacheFirstStart`) or, with
  /// this default off, on (`cacheFirstStart`); the stored snapshot decides,
  /// so a change applies from the start after the next sync.
  static const cacheFirstStartByDefault = true;

  /// How long a confirmed access counts before the background sync asks
  /// `/auth/session` again. In between the snapshot itself proves the access:
  /// the server answers it with 403 `access` once it is gone.
  static const accessCheckInterval = Duration(minutes: 15);

  /// How long a change the server confirmed waits for the snapshot that
  /// follows, to be shown and stored in one go. Until then it is shown as
  /// still to be sent.
  static const settleDelay = Duration(milliseconds: 600);

  /// The server's small inboxes. The app looks into them each time it comes
  /// to the front (and the weekly results every minute while it is open),
  /// but their content changes a few times a year or at a time the answer
  /// names: [remote] repeats an answer for [inboxInterval].
  static const inboxPaths = {'/notices', '/games/runner/weekly/results'};
  static const inboxInterval = Duration(minutes: 15);

  /// A device token this account registered within this period is not sent
  /// again when push is restored at a start.
  static const deviceRegistrationInterval = Duration(hours: 24);

  final ApiClient _api;
  final LocalStore _store;
  final CredentialStore _credentials;
  final IdentityService? _identity;
  final PasskeyDevice _passkeyDevice;
  IdentityService? get identity => _identity;
  bool get usesFirebase => _identity != null;
  bool get hasAccess => _user?.isApproved == true;

  /// Monotonic counter incremented whenever projected data changes, so
  /// selectors and screens can memoize derived views cheaply.
  int get dataVersion => _dataVersion;
  int _dataVersion = 0;

  List<JsonMap> get messages => _messagesView;
  List<JsonMap> _messagesView = const [];

  /// Slot pools ("Terminfinder"), newest first; includes queued bookings.
  List<JsonMap> get slotPools => _slotPools;
  List<JsonMap> _slotPools = const [];
  List<JsonMap> get pendingAccounts => _pendingAccountsView;
  List<JsonMap> _pendingAccountsView = const [];

  /// Registrations an admin can link now (confirmed identity). A missing
  /// self-supplied name does not block linking; the provider name is shown.
  int get openRegistrationCount => _openRegistrationCount;
  int _openRegistrationCount = 0;

  JsonMap get memberAttendanceByEvent => _memberAttendanceByEventView;
  JsonMap _memberAttendanceByEventView = const {};

  /// Leaders only: per auto-accepted event the people who attend implicitly
  /// (no own yes, late or no and no covering absence). Kept apart from
  /// [memberAttendanceByEvent], which only holds real answers.
  JsonMap get implicitAttendanceByEvent => _implicitAttendanceByEventView;
  JsonMap _implicitAttendanceByEventView = const {};

  JsonMap get arrivalsByEvent => _arrivalsByEventView;
  JsonMap _arrivalsByEventView = const {};

  JsonMap get checkinVersions => _checkinVersionsView;
  JsonMap _checkinVersionsView = const {};
  JsonMap _checkinVersions = {};

  /// Leaders only: the people of [eventId] whose attendance was adopted from
  /// their own commitment (Termin-Kisten) instead of recorded by hand.
  Set<int> autoCheckins(String eventId) =>
      _autoCheckinsByEvent[eventId] ?? const {};
  Map<String, Set<int>> _autoCheckinsByEvent = const {};

  List<JsonMap> get productionRecords => _productionRecordsView;
  List<JsonMap> _productionRecordsView = const [];

  List<JsonMap> get memberRecords => _memberRecordsView;
  List<JsonMap> _memberRecordsView = const [];

  List<JsonMap> get personRoles => _personRolesView;
  List<JsonMap> _personRolesView = const [];

  /// Fast O(1) lookups built alongside the projected lists.
  TheaterMember? memberById(int id) => _memberById[id];
  TheaterEvent? eventById(String id) => _eventById[id];
  Production? productionById(String id) => _productionById[id];

  /// Readable target audience; no roles, productions or people = everyone.
  String audienceLabel(
    Iterable<String> roleIds, [
    Iterable<int> personIds = const [],
    Iterable<String> productionIds = const [],
  ]) {
    if (roleIds.isEmpty && personIds.isEmpty && productionIds.isEmpty) {
      return 'Alle';
    }
    final names = roleNames(roleIds);
    final parts = <String>[
      if (roleIds.isNotEmpty) names.isEmpty ? 'Gelöschte Rolle' : names,
      for (final id in productionIds)
        'Ensemble ${_productionById[id]?.title ?? 'Gelöschtes Stück'}',
    ];
    if (personIds.isNotEmpty) {
      final wanted = personIds is Set<int> ? personIds : personIds.toSet();
      for (final m in _members) {
        if (wanted.contains(m.id)) parts.add(m.name);
      }
    }
    return parts.join(' · ');
  }

  /// Active members reached by roles, production ensembles and named people;
  /// [everyone] reaches all active members.
  List<TheaterMember> recipientsOf(
    Iterable<String> roleIds,
    Iterable<int> personIds,
    Iterable<String> productionIds, {
    bool everyone = false,
  }) {
    final roleSet = roleIds.isEmpty
        ? const <String>{}
        : (roleIds is Set<String> ? roleIds : roleIds.toSet());
    final personSet = personIds.isEmpty
        ? const <int>{}
        : (personIds is Set<int> ? personIds : personIds.toSet());
    final ensembles = productionIds.isEmpty
        ? const <int>{}
        : {for (final id in productionIds) ...?_productionById[id]?.ensemble};
    return [
      for (final m in _members)
        if (m.active &&
            (everyone ||
                (roleSet.isNotEmpty && m.roleIds.any(roleSet.contains)) ||
                personSet.contains(m.id) ||
                ensembles.contains(m.id)))
          m,
    ];
  }

  /// The ensembles of the given productions, one list per production.
  List<List<int>> ensemblesOf(Iterable<String> productionIds) =>
      productionIds.isEmpty
      ? const []
      : [
          for (final id in productionIds)
            _productionById[id]?.ensemble ?? const [],
        ];

  String roleNames(Iterable<String> ids) {
    if (ids.isEmpty || _personRolesView.isEmpty) return '';
    final wanted = ids is Set<String> ? ids : ids.toSet();
    final parts = <String>[];
    for (final r in _personRolesView) {
      if (wanted.contains(r['id'])) parts.add(textValue(r['name']));
    }
    return parts.join(' · ');
  }

  final DateTime Function() _clock;
  Future<void> _writeTail = Future.value();
  Future<void>? _refreshTask, _drainTask;
  _Acknowledged? _acknowledged;
  Timer? _settleTimer;

  /// The first sync after a cache-first start; it waits for Firebase, and
  /// refreshes started meanwhile join it.
  Future<void>? _startSync;
  final _firstSyncPending = ValueNotifier(false);
  final _unsentScripts = ValueNotifier(const UnsentScripts());

  /// Completes (never with an error) once Firebase has restored its sign-in.
  Future<void> _identityReady = Future.value();
  bool _identityPending = false;
  bool _refreshSilent = false, _refreshing = false;
  int _generation = 0, _busyCount = 0, _mutationVersion = 0;

  /// The session in which the stored scripts were last compared with what the
  /// server says, see [_forgetClosedScripts].
  int? _scriptsLookedAt;
  bool _initialized = false,
      _isDemo = false,
      _isOffline = false,
      _storeReady = false,
      _disposed = false;
  String _apiBaseUrl = const String.fromEnvironment('API_BASE_URL');
  String? _token, _account, _error, _deviceToken;
  DateTime? _lastSync, _expiresAt, _deviceRegisteredAt, _accessCheckedAt;
  Future<void>? _deviceRegistration;
  String? _deviceRegistrationToken;
  AppUser? _user;

  /// The user in the stored Firebase sign-in, as last read or written; a
  /// cache-first start shows it until the server answers.
  JsonMap? _storedUser;
  JsonMap _baseSnapshot = {};

  /// The server's name for exactly the state in [_baseSnapshot]; null as soon
  /// as anything in it changes on this device, and with older servers.
  String? _snapshotTag;
  List<TheaterEvent> _events = [];
  List<Absence> _absences = [];
  List<Poll> _polls = [];
  List<Production> _productions = [];
  List<TheaterMember> _members = [];
  final List<PendingAction> _outbox = [];
  List<TheaterEvent> _eventsView = const [];
  List<Absence> _absencesView = const [];
  List<Poll> _pollsView = const [];
  List<Production> _productionsView = const [];
  List<Production> _activeProductionsView = const [];
  List<Production> _archivedProductionsView = const [];
  List<TheaterMember> _membersView = const [];
  Map<int, TheaterMember> _memberById = const {};
  Map<String, TheaterEvent> _eventById = const {};
  Map<String, Production> _productionById = const {};
  late final List<PendingAction> _outboxView = UnmodifiableListView(_outbox);

  /// Server replies of confirmed changes, by outbox id, until they are read.
  final Map<String, JsonMap> _results = {};

  /// Rejections whose outbox entry was removed right away because sending
  /// it again cannot help, by outbox id, until they are read.
  final Map<String, ApiException> _rejections = {};
  final Map<String, ScriptDocument> _scripts = {};
  late final Map<String, ScriptDocument> _scriptsView = UnmodifiableMapView(
    _scripts,
  );
  final Map<String, FocusState> _demoFocus = {};
  final Set<String> _loadingScripts = {};
  late final Set<String> _loadingScriptsView = UnmodifiableSetView(
    _loadingScripts,
  );
  final JsonMap _preferences = {};
  late final Map<String, dynamic> _preferencesView = UnmodifiableMapView(
    _preferences,
  );
  Future<void> _identityTransition = Future<void>.value();

  /// Bot check state of this device, see `controller/bot_check.dart`.
  bool _botCheckPassed = false, _botCheckUnsupported = false;
  String? _botCheckAnswer, _botProof;
  DateTime? _botProofExpiresAt;

  /// Current time of the injected clock, e.g. whether a slot has started.
  DateTime get now => _clock();

  Map<String, bool> _reminders = {..._defaultReminders};
  Map<String, bool> _remindersView = _defaultReminders;

  /// Personal reminder lead time in minutes; null when switched off.
  int? _customReminderMinutes;
  JsonMap _checkinsByEvent = {}, _capabilities = {};
  JsonMap _checkinsByEventView = const {}, _capabilitiesView = const {};
  Set<String> _features = const {};

  bool get initialized => _initialized;
  int get sessionEpoch => _generation;
  bool get busy => _busyCount > 0;

  /// True while any refresh runs, also a silent background refresh.
  bool get isRefreshing => _refreshing;

  /// True until a cache-first start has finished its first sync: what the
  /// stored data lacks may simply be new. Its own listenable, because an
  /// unchanged start must not redraw the app.
  ValueListenable<bool> get firstSyncPending => _firstSyncPending;
  bool get isDemo => _isDemo;
  bool get isOffline => _isOffline;
  bool get isAuthenticated => _user != null;
  String get apiBaseUrl => _apiBaseUrl;
  AppUser? get user => _user;
  String? get error => _error;
  DateTime? get lastSync => _lastSync;
  DateTime? get expiresAt => _expiresAt;
  List<TheaterEvent> get events => _eventsView;
  List<Absence> get absences => _absencesView;
  List<Poll> get polls => _pollsView;
  List<Production> get productions => _productionsView;
  List<Production> get activeProductions => _activeProductionsView;
  List<Production> get archivedProductions => _archivedProductionsView;
  List<TheaterMember> get members => _membersView;
  List<PendingAction> get outbox => _outboxView;
  Map<String, ScriptDocument> get scripts => _scriptsView;
  Map<String, dynamic> get preferences => _preferencesView;
  Map<String, bool> get reminders => _remindersView;
  int? get customReminderMinutes => _customReminderMinutes;
  JsonMap get checkinsByEvent => _checkinsByEventView;
  JsonMap get capabilities => _capabilitiesView;
  Set<String> get loadingScripts => _loadingScriptsView;
  int get pendingCount {
    if (_outbox.isEmpty) return 0;
    var count = 0;
    for (final e in _outbox) {
      if (!e.failed) count++;
    }
    return count;
  }

  int get failedCount {
    if (_outbox.isEmpty) return 0;
    var count = 0;
    for (final e in _outbox) {
      if (e.failed) count++;
    }
    return count;
  }

  bool get pushConfigured =>
      _capabilities['pushConfigured'] == true ||
      _capabilities['pushEnabled'] == true ||
      _capabilities['push'] == true;

  bool get emailConfigured => _capabilities['emailConfigured'] == true;

  /// Whether the server announced [feature] in `capabilities.features`.
  /// Older servers announce nothing, so new options stay hidden there.
  bool supports(String feature) => _features.contains(feature);

  void _replaceOutbox(Iterable<PendingAction> items) {
    final next = items.toList();
    _outbox
      ..clear()
      ..addAll(next);
  }

  /// When listeners were last told to show the current state.
  DateTime? _notifiedAt;

  void _notify() {
    if (_disposed) return;
    _notifiedAt = _clock();
    notifyListeners();
  }

  void clearError() {
    _error = null;
    _notify();
  }

  bool _current(int generation) => !_disposed && generation == _generation;

  Future<void> _write(Future<void> Function() work) {
    final task = _writeTail.catchError((Object _) {}).then((_) => work());
    _writeTail = task;
    return task;
  }

  Future<void> _persist(int generation, String key, JsonMap Function() value) =>
      _write(() async {
        if (_current(generation) && _account != null) {
          await _store.write(_account!, key, value());
        }
      });
  Future<void> _persistCore(int generation) => _persist(
    generation,
    'state',
    () => {
      'snapshot': _baseSnapshot,
      'snapshotTag': ?_snapshotTag,
      'outbox': _outbox.map((e) => e.toJson()).toList(),
      'lastSync': _lastSync?.toIso8601String(),
      'deviceToken': _deviceToken,
      'deviceRegisteredAt': _deviceRegisteredAt?.toIso8601String(),
    },
  );

  /// The last answers of [inboxPaths], for one session.
  final _inboxes = <String, ({int generation, DateTime at, JsonMap answer})>{};

  JsonMap? _restingInbox(String path) {
    final last = _inboxes[path];
    if (last == null || last.generation != _generation) return null;
    final now = _clock(), age = now.difference(last.at);
    // The end of the week, for example, must not be missed.
    final next = dateValue(last.answer['nextCheckAt']);
    return age.isNegative ||
            age >= inboxInterval ||
            next != null && !next.isAfter(now)
        ? null
        : cloneJson(last.answer);
  }

  Future<JsonMap> remote(
    String path, {
    String method = 'GET',
    JsonMap? body,
    String? idempotencyKey,
  }) async {
    if (_isDemo) {
      throw const ApiException(
        'Diese Funktion benötigt ein verbundenes Theaterkonto.',
      );
    }
    if (!hasAccess) {
      throw const ApiException(
        'Der Zugang ist noch nicht freigegeben.',
        statusCode: 403,
      );
    }
    final inbox = method == 'GET' && inboxPaths.contains(path);
    if (inbox) {
      final last = _restingInbox(path);
      if (last != null) return last;
    }
    final generation = _generation;
    final JsonMap result;
    try {
      result = await _api.request(
        _apiBaseUrl,
        method,
        path,
        token: _token,
        body: body,
        idempotencyKey: idempotencyKey,
      );
    } on ApiException catch (error) {
      // An expired session signs out here just like during a refresh.
      if (error.isUnauthorized) await _expire(generation, error);
      rethrow;
    }
    if (!_current(generation)) {
      throw const ApiException('Das Konto hat sich geändert.', statusCode: 401);
    }
    // Writing a script saves every few seconds and changes nothing in the
    // snapshot, unless the published script changes with it.
    final draft = path.endsWith('/script/ops') && body?['live'] != true;
    if (method != 'GET' && !path.startsWith('/telemetry/') && !draft) {
      // A snapshot already on its way may lack this change (see [_refresh]).
      _mutationVersion++;
      // Nor does an inbox still hold what was just confirmed.
      _inboxes.clear();
    }
    if (inbox) {
      _inboxes[path] = (
        generation: generation,
        at: _clock(),
        answer: cloneJson(result),
      );
    }
    return result;
  }

  final _mediaCache = <String, MediaData>{};
  int _mediaCacheBytes = 0;

  /// Pictures kept in memory: a long gallery scrolled back and forth, or
  /// everyone's portraits. The bytes decide, not the number.
  static const mediaCacheEntries = 400, mediaCacheBytes = 32 * 1024 * 1024;

  /// Pictures loaded at the same time; the others wait in [_mediaWaiting].
  static const parallelMedia = 6;
  final _mediaLoading = <String, _MediaRequest>{};
  final _mediaActive = <_MediaRequest>{};

  /// The requests of each frame, the newest frame last: what came into view
  /// last loads first, and the pictures of one screen in their order.
  final _mediaWaiting = <List<_MediaRequest>>[];
  bool _mediaFrameOpen = false;

  /// The already loaded media at [path], so images can show it in their
  /// first frame instead of a placeholder. Bumps LRU order synchronously.
  MediaData? cachedMedia(String path) {
    if (_isDemo || !hasAccess || _token == null) return null;
    final value = _mediaCache.remove(path);
    if (value != null) _mediaCache[path] = value;
    return value;
  }

  /// The media at [path], from memory or the server. Not more than
  /// [parallelMedia] load at a time; one that waits is dropped, with an
  /// error, when nobody who asked for it has it [wanted] any more. Without
  /// [cache] it loads at once and is not kept (a download, a sound).
  Future<MediaData> mediaBytes(
    String path, {
    bool cache = true,
    bool Function()? wanted,
  }) async {
    if (_isDemo || !hasAccess || _token == null) {
      throw const ApiException(
        'Bitte mit einem freigegebenen Theaterkonto anmelden.',
      );
    }
    if (!cache) return _fetchMedia(path, _generation);
    final hit = cachedMedia(path);
    if (hit != null) return hit;
    var request = _mediaLoading[path];
    if (request == null || !_current(request.generation)) {
      request = _mediaLoading[path] = _MediaRequest(path, _generation);
    }
    request.wanted.add(wanted);
    if (!_mediaActive.contains(request)) {
      // Asked for again: it comes with the pictures of this frame.
      for (final frame in _mediaWaiting) {
        frame.remove(request);
      }
      if (!_mediaFrameOpen || _mediaWaiting.isEmpty) {
        _mediaWaiting.add([]);
        _mediaFrameOpen = true;
        scheduleMicrotask(() => _mediaFrameOpen = false);
      }
      _mediaWaiting.last.add(request);
      _startMedia();
    }
    return request.answer.future;
  }

  void _startMedia() {
    while (_mediaActive.length < parallelMedia && _mediaWaiting.isNotEmpty) {
      final frame = _mediaWaiting.last;
      if (frame.isEmpty) {
        _mediaWaiting.removeLast();
        continue;
      }
      final request = frame.removeAt(0);
      final dropped = !_current(request.generation)
          ? _accountChanged
          : request.unwanted
          ? const ApiException('Das Bild wird nicht mehr angezeigt.')
          : null;
      if (dropped == null) {
        _mediaActive.add(request);
        unawaited(_loadMedia(request));
      } else {
        _forgetMedia(request);
        request.answer.completeError(dropped);
      }
    }
  }

  void _forgetMedia(_MediaRequest request) {
    _mediaActive.remove(request);
    if (identical(_mediaLoading[request.path], request)) {
      _mediaLoading.remove(request.path);
    }
  }

  Future<void> _loadMedia(_MediaRequest request) async {
    try {
      final result = await _fetchMedia(request.path, request.generation);
      final previous = _mediaCache.remove(request.path);
      if (previous != null) _mediaCacheBytes -= previous.bytes.length;
      _mediaCache[request.path] = result;
      _mediaCacheBytes += result.bytes.length;
      while (_mediaCache.length > mediaCacheEntries ||
          _mediaCacheBytes > mediaCacheBytes) {
        final evicted = _mediaCache.remove(_mediaCache.keys.first);
        if (evicted != null) _mediaCacheBytes -= evicted.bytes.length;
      }
      request.answer.complete(result);
    } catch (error, stack) {
      request.answer.completeError(error, stack);
    } finally {
      _forgetMedia(request);
      _startMedia();
    }
  }

  static const _accountChanged = ApiException(
    'Das Konto hat sich geändert.',
    statusCode: 401,
  );

  Future<MediaData> _fetchMedia(String path, int generation) async {
    final result = await _api.binary(_apiBaseUrl, path, token: _token!);
    if (!_current(generation) || !hasAccess) throw _accountChanged;
    return result;
  }

  Future<void> Function()? beforeLogout;

  /// Registers [token] for push. With [ifStale] (restoring push at a start)
  /// a token this account registered within [deviceRegistrationInterval] is
  /// not sent again, and a registration of the same token already running is
  /// shared.
  Future<void> registerDevice(
    String token,
    String platform, {
    bool notificationActions = false,
    bool ifStale = false,
  }) {
    if (_isDemo || _user == null) return Future.value();
    if (ifStale) {
      final running = _deviceRegistration;
      if (running != null && _deviceRegistrationToken == token) return running;
      final at = _deviceRegisteredAt;
      final age = at == null ? null : _clock().difference(at);
      if (token == _deviceToken &&
          age != null &&
          !age.isNegative &&
          age < deviceRegistrationInterval) {
        return Future.value();
      }
    }
    final task = _registerDevice(token, platform, notificationActions);
    _deviceRegistration = task;
    _deviceRegistrationToken = token;
    return task.whenComplete(() {
      if (identical(_deviceRegistration, task)) {
        _deviceRegistration = null;
        _deviceRegistrationToken = null;
      }
    });
  }

  Future<void> _registerDevice(
    String token,
    String platform,
    bool notificationActions,
  ) async {
    final generation = _generation;
    final response = await _api.request(
      _apiBaseUrl,
      'POST',
      '/devices',
      token: _token,
      body: {
        'token': token,
        'platform': platform,
        'notificationActions': notificationActions,
      },
    );
    if (!_current(generation)) return;
    _deviceToken = token;
    _deviceRegisteredAt = _clock();
    _capabilities['pushConfigured'] = response['pushEnabled'] == true;
    _capabilitiesView = Map.unmodifiable(_capabilities);
    await _persistCore(generation);
    _notify();
  }

  Future<void> unregisterDevice(String token) async {
    if (_isDemo || _user == null) return;
    final generation = _generation;
    await _api.request(
      _apiBaseUrl,
      'DELETE',
      '/devices',
      token: _token,
      body: {'token': token},
    );
    if (!_current(generation)) return;
    if (_deviceToken == token) {
      _deviceToken = null;
      _deviceRegisteredAt = null;
    }
    await _persistCore(generation);
  }

  String _message(Object error) => identityError(error);

  String _uuid() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final h = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }

  @override
  void dispose() {
    _disposed = true;
    ++_generation;
    _settleTimer?.cancel();
    _api.close();
    _firstSyncPending.dispose();
    _unsentScripts.dispose();
    super.dispose();
  }
}
