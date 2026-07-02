import 'dart:async';

import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_dart/mcp_dart.dart';

import '../config.dart';
import '../format.dart';
import '../model/incident.dart';
import '../model/monitor_session.dart';
import '../model/stability_report.dart';
import 'handler_support.dart';
import 'spot.dart';

/// Sleeps for [duration]; injected so tests advance virtual time with no real
/// wait.
typedef Sleep = Future<void> Function(Duration duration);

Future<void> _realSleep(Duration duration) => Future<void>.delayed(duration);

// Incident-detection thresholds (design doc §5/§7).
const double _latencyCeilingMs = 200;
const double _latencyBaselineFactor = 3;
const double _throughputFloorMbps = 1;
const int _monitorDownloadBytes = 1000000; // 1 MB throughput sample

/// A background stability monitor: a periodic probe loop that detects
/// intermittent drops and accumulates rolling aggregates + incidents.
///
/// Latency percentiles are computed over the retained sample window
/// ([MonitorConfig.maxSamples]); when older samples or incidents are dropped the
/// corresponding `*_truncated` flag is set.
class Monitor {
  /// Creates (but does not start) a monitor. Call [run] to start the loop.
  Monitor({
    required this.id,
    required this.config,
    required this.probes,
    required this.clock,
    Sleep? sleep,
  }) : sleep = sleep ?? _realSleep {
    _startedAt = clock.now();
    _startElapsed = clock.elapsed;
  }

  /// Session id.
  final String id;

  /// Frozen configuration.
  final MonitorConfig config;

  /// Probes run each tick.
  final SpotProbes probes;

  /// Time source.
  final Clock clock;

  /// Sleep function between ticks.
  final Sleep sleep;

  late final DateTime _startedAt;
  late final Duration _startElapsed;
  final Completer<void> _done = Completer<void>();

  /// Completed by [requestStop] to interrupt the inter-tick sleep immediately.
  final Completer<void> _stopSignal = Completer<void>();

  SessionState _state = SessionState.running;
  bool _stop = false;
  int _ticks = 0;
  int _tickErrors = 0;

  /// Elapsed frozen at [_finish]; while running this is `null` and [elapsed] is
  /// computed live.
  Duration? _finalElapsed;

  final List<double> _rttMs = <double>[];
  int _latencyAttempts = 0;
  int _latencyFailures = 0;
  bool _samplesTruncated = false;

  int _dnsQueries = 0;
  int _dnsFailures = 0;
  double? _lastThroughputMbps;

  final List<Incident> _incidents = <Incident>[];
  final Map<IncidentType, Incident> _open = <IncidentType, Incident>{};
  int _incidentSeq = 0;
  bool _incidentsTruncated = false;

  /// Lifecycle state.
  SessionState get state => _state;

  /// When monitoring started.
  DateTime get startedAt => _startedAt;

  /// Monotonic elapsed since start. Frozen once the session has [_finish]ed so a
  /// finished session never reports an ever-growing elapsed.
  Duration get elapsed => _finalElapsed ?? (clock.elapsed - _startElapsed);

  /// Number of ticks executed.
  int get ticks => _ticks;

  /// Number of ticks in which a probe threw an unexpected error.
  int get tickErrors => _tickErrors;

  /// Number of incidents recorded.
  int get incidentCount => _incidents.length;

  /// Completes when the loop finishes.
  Future<void> get done => _done.future;

  /// Requests the loop to stop promptly, interrupting the inter-tick sleep so
  /// [run] returns without waiting out the remainder of the current interval.
  void requestStop() {
    _stop = true;
    if (!_stopSignal.isCompleted) _stopSignal.complete();
  }

  /// Runs the probe loop until the configured duration elapses or [requestStop]
  /// is called. Await [done] for completion.
  ///
  /// The loop is fully guarded: a probe that throws during a tick is recorded as
  /// a `probe-error` incident (and counted in [tickErrors]) and the loop
  /// continues; any residual/unexpected error still runs [_finish] and is
  /// swallowed rather than escaping as an unhandled async error (this runs
  /// unawaited via `unawaited(monitor.run())`).
  Future<void> run() async {
    try {
      while (!_stop && !_durationReached()) {
        try {
          await _tick(_ticks);
        } catch (e) {
          _tickErrors++;
          _openOrBump(IncidentType.probeError, '$e');
        }
        _ticks++;
        if (_stop || _durationReached()) break;
        // Race the inter-tick sleep against a stop signal so a stop mid-sleep
        // returns promptly instead of blocking up to `config.interval`.
        await Future.any(
          <Future<void>>[sleep(config.interval), _stopSignal.future],
        );
      }
    } catch (_) {
      // Defensive: a residual error (e.g. from the injected sleep) must not
      // become an unhandled async error; the session still finishes below.
    } finally {
      _finish();
    }
  }

  void _finish() {
    _finalElapsed ??= clock.elapsed - _startElapsed;
    final now = clock.now();
    for (final incident in _open.values) {
      incident.endedAt ??= now;
    }
    _open.clear();
    _state = SessionState.finished;
    if (!_done.isCompleted) _done.complete();
  }

  bool _durationReached() {
    final duration = config.duration;
    return duration != null && elapsed >= duration;
  }

  Future<void> _tick(int tick) async {
    if (config.probes.contains('latency')) await _latencyTick();
    if (config.probes.contains('dns')) await _dnsTick();
    if (config.includeThroughput && _throughputDue(tick)) {
      await _throughputTick();
    }
  }

  bool _throughputDue(int tick) {
    final intervalMicros = config.interval.inMicroseconds;
    final everyTicks = intervalMicros <= 0
        ? 1
        : (config.throughputEvery.inMicroseconds / intervalMicros).round();
    final n = everyTicks < 1 ? 1 : everyTicks;
    return tick % n == 0;
  }

  Future<void> _latencyTick() async {
    _latencyAttempts++;
    final result = await probes.latency.probe(config.target);
    if (result.success && result.rtt != null) {
      final ms = result.rtt!.inMicroseconds / 1000.0;
      final baseline = _rttMs.isEmpty
          ? null
          : _rttMs.reduce((a, b) => a + b) / _rttMs.length;
      _addRtt(ms);
      _closeIncident(IncidentType.lossSpike);
      final spike = ms > _latencyCeilingMs ||
          (baseline != null && ms > baseline * _latencyBaselineFactor);
      if (spike) {
        _openOrBump(IncidentType.latencySpike, '${ms.round()}ms');
      } else {
        _closeIncident(IncidentType.latencySpike);
      }
    } else {
      _latencyFailures++;
      _openOrBump(IncidentType.lossSpike, result.error ?? 'loss');
    }
  }

  Future<void> _dnsTick() async {
    _dnsQueries++;
    final result =
        await probes.dns.resolve(config.domain, resolver: config.resolver);
    if (result.success) {
      _closeIncident(IncidentType.dnsFailure);
    } else {
      _dnsFailures++;
      _openOrBump(IncidentType.dnsFailure, result.error ?? 'dns failure');
    }
  }

  Future<void> _throughputTick() async {
    final result = await probes.throughput.download(_monitorDownloadBytes);
    if (result.success && result.mbps >= _throughputFloorMbps) {
      _lastThroughputMbps = result.mbps;
      _closeIncident(IncidentType.throughputDrop);
    } else if (result.success) {
      _lastThroughputMbps = result.mbps;
      _openOrBump(
        IncidentType.throughputDrop,
        '${result.mbps.toStringAsFixed(1)} Mbps',
      );
    } else {
      _openOrBump(
        IncidentType.throughputDrop,
        result.error ?? 'throughput failure',
      );
    }
  }

  void _addRtt(double ms) {
    _rttMs.add(ms);
    while (_rttMs.length > config.maxSamples) {
      _rttMs.removeAt(0);
      _samplesTruncated = true;
    }
  }

  void _openOrBump(IncidentType type, String detail) {
    final existing = _open[type];
    if (existing != null) {
      existing.severity++;
      return;
    }
    if (_incidents.length >= config.maxIncidents) {
      _incidentsTruncated = true;
      return;
    }
    final incident = Incident(
      id: ++_incidentSeq,
      type: type,
      startedAt: clock.now(),
      detail: detail,
    );
    _incidents.add(incident);
    _open[type] = incident;
  }

  void _closeIncident(IncidentType type) {
    final existing = _open.remove(type);
    if (existing != null) existing.endedAt = clock.now();
  }

  double get _lossPercent =>
      _latencyAttempts == 0 ? 0 : _latencyFailures / _latencyAttempts * 100;

  double get _dnsFailurePercent =>
      _dnsQueries == 0 ? 0 : _dnsFailures / _dnsQueries * 100;

  /// A point-in-time status map, returning incidents newer than [cursor].
  ///
  /// Mirrors the `mcp_core` pagination convention (`returned`/`next_cursor`/
  /// `truncated`) so callers can poll incrementally.
  Map<String, dynamic> statusJson({int? cursor}) {
    final after = cursor ?? 0;
    final newer = _incidents.where((i) => i.id > after).toList();
    return <String, dynamic>{
      'session_id': id,
      'label': config.label,
      'state': _state.name,
      'elapsed_seconds': elapsed.inSeconds,
      'ticks': _ticks,
      'tick_errors': _tickErrors,
      'latency': <String, dynamic>{
        'samples': _rttMs.length,
        'attempts': _latencyAttempts,
        'loss_percent': roundTo(_lossPercent),
        'stats': statsToJson(summarize(_rttMs)),
      },
      'dns': <String, dynamic>{
        'queries': _dnsQueries,
        'failures': _dnsFailures,
        'failure_percent': roundTo(_dnsFailurePercent),
      },
      'throughput_mbps':
          _lastThroughputMbps == null ? null : roundTo(_lastThroughputMbps!),
      'incidents': newer.map((i) => i.toJson()).toList(),
      'returned': newer.length,
      'next_cursor': _incidents.isEmpty ? null : _incidents.last.id.toString(),
      'truncated': _incidentsTruncated || _samplesTruncated,
      'poll_after_seconds': config.interval.inSeconds,
    };
  }

  /// Builds the final (or point-in-time) report.
  StabilityReport report() {
    final verdict = _verdict();
    return StabilityReport(
      sessionId: id,
      label: config.label,
      state: _state.name,
      startedAt: _startedAt,
      elapsed: elapsed,
      ticks: _ticks,
      tickErrors: _tickErrors,
      latencyStats: summarize(_rttMs),
      latencySampleCount: _rttMs.length,
      lossPercent: _lossPercent,
      dnsQueries: _dnsQueries,
      dnsFailurePercent: _dnsFailurePercent,
      throughputMbps: _lastThroughputMbps,
      incidents: List<Incident>.unmodifiable(_incidents),
      incidentsTruncated: _incidentsTruncated,
      samplesTruncated: _samplesTruncated,
      verdict: verdict,
      summary: _summary(verdict),
    );
  }

  StabilityVerdict _verdict() {
    if (_incidents.isEmpty) return StabilityVerdict.stable;
    final drops = _incidents
        .where((i) =>
            i.type == IncidentType.lossSpike ||
            i.type == IncidentType.dnsFailure ||
            i.type == IncidentType.throughputDrop)
        .length;
    if (drops >= 3 || _lossPercent >= 5) return StabilityVerdict.unstable;
    return StabilityVerdict.marginal;
  }

  String _summary(StabilityVerdict verdict) {
    final minutes = (elapsed.inSeconds / 60).toStringAsFixed(1);
    final n = _incidents.length;
    final loss = roundTo(_lossPercent);
    final head = switch (verdict) {
      StabilityVerdict.stable => 'Stable: no connectivity incidents',
      StabilityVerdict.marginal => 'Marginal: $n incident(s)',
      StabilityVerdict.unstable =>
        'Unstable: $n incident(s), frequent intermittent drops',
    };
    return '$head over $minutes min (loss $loss%).';
  }
}

/// An in-memory registry of monitor sessions, shared by the stability handlers.
///
/// Bounds memory on a long-lived server: at most [maxFinished] finished sessions
/// are retained (oldest evicted first); running sessions are never evicted.
/// Eviction is applied lazily whenever a session is registered or [sessions] is
/// read.
class MonitorRegistry {
  /// Creates a registry capped at [maxActive] concurrently-running sessions and
  /// retaining at most [maxFinished] finished sessions.
  MonitorRegistry({this.maxActive = 4, this.maxFinished = 20});

  /// Maximum concurrent running sessions.
  final int maxActive;

  /// Maximum retained finished sessions (oldest evicted first).
  final int maxFinished;

  final Map<String, Monitor> _sessions = <String, Monitor>{};
  int _seq = 0;

  /// Number of currently-running sessions.
  int get activeCount =>
      _sessions.values.where((m) => m.state == SessionState.running).length;

  /// Whether the active-session cap is reached.
  bool get atCapacity => activeCount >= maxActive;

  /// All sessions (running + finished), in creation order. Reading this prunes
  /// finished sessions beyond [maxFinished].
  Iterable<Monitor> get sessions {
    _evictFinished();
    return _sessions.values;
  }

  /// Registers a monitor built by [build] under a fresh id and returns it.
  Monitor register(Monitor Function(String id) build) {
    final id = 'sess-${++_seq}';
    final monitor = build(id);
    _sessions[id] = monitor;
    _evictFinished();
    return monitor;
  }

  /// Looks up a session by id.
  Monitor? get(String id) => _sessions[id];

  /// Evicts the oldest finished sessions beyond [maxFinished]. Running sessions
  /// are never evicted. Relies on `_sessions` preserving insertion (creation)
  /// order.
  void _evictFinished() {
    final finishedIds = <String>[
      for (final entry in _sessions.entries)
        if (entry.value.state == SessionState.finished) entry.key,
    ];
    final excess = finishedIds.length - maxFinished;
    for (var i = 0; i < excess; i++) {
      _sessions.remove(finishedIds[i]);
    }
  }
}

String? _strArg(Object? raw) {
  if (raw is String) {
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
  return null;
}

Duration _unit(int value, String unit) => switch (unit) {
      'h' => Duration(hours: value),
      'm' => Duration(minutes: value),
      _ => Duration(seconds: value),
    };

/// Parses a duration from an int (in [bareUnit]) or a string like `30m`/`2h`/
/// `45s`. Returns `null` when absent or unparseable.
Duration? parseFlexibleDuration(Object? raw, {required String bareUnit}) {
  if (raw == null) return null;
  if (raw is num) return _unit(raw.toInt(), bareUnit);
  if (raw is String) {
    final value = raw.trim().toLowerCase();
    if (value.isEmpty) return null;
    final match = RegExp(r'^(\d+)\s*([smh]?)$').firstMatch(value);
    if (match == null) return null;
    final unit = match.group(2)!.isEmpty ? bareUnit : match.group(2)!;
    return _unit(int.parse(match.group(1)!), unit);
  }
  return null;
}

Set<String> _parseProbes(Object? raw) {
  const allowed = {'latency', 'dns'};
  if (raw == null) return {'latency', 'dns'};
  final Iterable<String> parts =
      raw is List ? raw.map((e) => '$e') : '$raw'.split(',');
  final set = parts
      .map((p) => p.trim().toLowerCase())
      .where(allowed.contains)
      .toSet();
  return set.isEmpty ? {'latency', 'dns'} : set;
}

Duration _clampDuration(
  Duration value, {
  required Duration min,
  required Duration max,
}) {
  if (value < min) return min;
  if (value > max) return max;
  return value;
}

Future<CallToolResult> _start(
  NetQualityConfig netConfig,
  SpotProbes probes,
  Clock clock,
  MonitorRegistry registry,
  Sleep sleep,
  Map<String, dynamic> args,
) async {
  if (registry.atCapacity) {
    return actionableError(
      'Too many active stability sessions (max ${registry.maxActive}).',
      suggestion:
          'Stop one with stability-stop, or wait for a session to finish.',
    );
  }
  final interval = _clampDuration(
    parseFlexibleDuration(args['interval'], bareUnit: 's') ??
        const Duration(seconds: 15),
    min: const Duration(seconds: 1),
    max: const Duration(hours: 1),
  );
  final rawDuration = parseFlexibleDuration(args['duration'], bareUnit: 'm');
  final duration = rawDuration == null
      ? null
      : _clampDuration(rawDuration, min: interval, max: const Duration(days: 1));

  final config = MonitorConfig(
    interval: interval,
    duration: duration,
    probes: _parseProbes(args['probes']),
    includeThroughput: args['include_throughput'] == true,
    throughputEvery: const Duration(minutes: 5),
    target: _strArg(args['target']) ??
        (netConfig.latencyTargets.isNotEmpty
            ? netConfig.latencyTargets.first
            : NetQualityConfig.defaultLatencyTargets.first),
    resolver: _strArg(args['resolver']) ??
        (netConfig.dohResolvers.isNotEmpty
            ? netConfig.dohResolvers.first
            : NetQualityConfig.defaultDohResolvers.first),
    domain: _strArg(args['domain']) ??
        (netConfig.dnsTestDomains.isNotEmpty
            ? netConfig.dnsTestDomains.first
            : NetQualityConfig.defaultDnsTestDomains.first),
    label: _strArg(args['label']),
  );

  final monitor = registry.register(
    (id) => Monitor(
      id: id,
      config: config,
      probes: probes,
      clock: clock,
      sleep: sleep,
    ),
  );
  unawaited(monitor.run());

  return jsonResult(<String, dynamic>{
    'operation': 'stability-start',
    'session_id': monitor.id,
    'started_at': monitor.startedAt.toIso8601String(),
    'state': monitor.state.name,
    'config': config.toJson(),
    'poll_after_seconds': interval.inSeconds,
  });
}

Future<CallToolResult> _list(MonitorRegistry registry) async {
  return jsonResult(<String, dynamic>{
    'operation': 'stability-list',
    'sessions': registry.sessions
        .map((m) => <String, dynamic>{
              'session_id': m.id,
              'label': m.config.label,
              'state': m.state.name,
              'elapsed_seconds': m.elapsed.inSeconds,
              'ticks': m.ticks,
              'incident_count': m.incidentCount,
            })
        .toList(),
  });
}

Future<CallToolResult> _status(
  MonitorRegistry registry,
  Map<String, dynamic> args,
) async {
  final monitor = _lookup(registry, args);
  if (monitor == null) return _unknownSession(args);
  final cursor = (args['cursor'] as num?)?.toInt();
  return jsonResult(<String, dynamic>{
    'operation': 'stability-status',
    ...monitor.statusJson(cursor: cursor),
  });
}

Future<CallToolResult> _stop(
  MonitorRegistry registry,
  Map<String, dynamic> args,
) async {
  final monitor = _lookup(registry, args);
  if (monitor == null) return _unknownSession(args);
  monitor.requestStop();
  await monitor.done;
  return jsonResult(<String, dynamic>{
    'operation': 'stability-stop',
    ...monitor.report().toJson(),
  });
}

Monitor? _lookup(MonitorRegistry registry, Map<String, dynamic> args) {
  final id = _strArg(args['session_id']);
  return id == null ? null : registry.get(id);
}

CallToolResult _unknownSession(Map<String, dynamic> args) {
  final id = _strArg(args['session_id']);
  if (id == null) {
    return actionableError(
      'session_id is required.',
      suggestion: 'Use stability-list to find a session.',
    );
  }
  return actionableError(
    'Unknown session "$id".',
    suggestion: 'Use stability-list to see active sessions.',
  );
}

/// The stability-mode operations (`stability-start/status/stop/list`) bound to
/// [config], [probes], [clock] and a shared [registry]. [sleep] defaults to a
/// real delay; tests inject an immediate one.
List<Operation> stabilityOperations(
  NetQualityConfig config,
  SpotProbes probes,
  Clock clock,
  MonitorRegistry registry, {
  Sleep? sleep,
}) {
  final activeSleep = sleep ?? _realSleep;
  return <Operation>[
    Operation(
      name: 'stability-start',
      description:
          'Start a background stability monitor and return a session_id.',
      schema: {
        'duration': JsonSchema.string(
          description: 'How long to run (e.g. 30m, 2h, or a number of '
              'minutes). Omit to run until stopped.',
        ),
        'interval': JsonSchema.string(
          description: 'Probe cadence (e.g. 15s, 1m). Default: 15s.',
        ),
        'probes': JsonSchema.string(
          description: 'Comma-separated probes to run: latency,dns. Default: '
              'both.',
        ),
        'include_throughput': JsonSchema.boolean(
          description: 'Also sample throughput periodically (consumes data). '
              'Default: false.',
        ),
        'target': JsonSchema.string(
          description: 'Override the latency target host:port.',
        ),
        'resolver': JsonSchema.string(
          description: 'Override the DoH resolver URL.',
        ),
        'domain': JsonSchema.string(
          description: 'Override the domain to resolve.',
        ),
        'label': JsonSchema.string(
          description: 'Optional label for the session.',
        ),
      },
      handler:
          guarded((args) => _start(config, probes, clock, registry, activeSleep, args)),
    ),
    Operation(
      name: 'stability-status',
      description:
          'Report a session\'s rolling stats and new incidents since a cursor.',
      schema: {
        'session_id': JsonSchema.string(
          description: 'The session returned by stability-start.',
        ),
        'cursor': JsonSchema.integer(
          description: 'Return only incidents with an id greater than this '
              'cursor.',
        ),
      },
      handler: guarded((args) => _status(registry, args)),
    ),
    Operation(
      name: 'stability-stop',
      description: 'Stop a monitor session and return its final verdict.',
      schema: {
        'session_id': JsonSchema.string(
          description: 'The session returned by stability-start.',
        ),
      },
      handler: guarded((args) => _stop(registry, args)),
    ),
    Operation(
      name: 'stability-list',
      description: 'List known stability-monitor sessions and their state.',
      handler: guarded((args) => _list(registry)),
    ),
  ];
}
