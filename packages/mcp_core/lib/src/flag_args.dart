/// The outcome of scanning `--flag value` / `--flag=value` style CLI arguments.
///
/// - [scalars]: single-valued flags, last value wins.
/// - [lists]: repeatable flags declared in `listFlags`, in encounter order.
/// - [booleans]: presence-only flags declared in `booleanFlags` that resolved
///   to true (`--flag` or `--flag=true`); a flag set to `--flag=false` is
///   absent from the set.
typedef FlagArgs = ({
  Map<String, String> scalars,
  Map<String, List<String>> lists,
  Set<String> booleans,
});

/// Scans [args] into scalar, list and boolean flags.
///
/// Supports `--flag value` and `--flag=value`. A flag named in [listFlags] is
/// repeatable and collects every value in order; a flag named in [booleanFlags]
/// is presence-only (`--flag` ⇒ true, `--flag=false` ⇒ false) and never
/// consumes a following token. Every other `--flag` is scalar.
///
/// Value-consumption safety: a scalar/list `--flag` that expects a value but is
/// immediately followed by another `--flag` is treated as having NO value — the
/// pending flag is dropped rather than swallowing the next flag as its value.
/// This prevents `--host --username admin` from setting `host` to
/// `"--username"`; here `host` is left unset and `username` is `admin`. Supply a
/// value that must begin with `--` using the `--flag=--value` form.
///
/// Security note: values passed as CLI flags (e.g. `--password`) are visible in
/// process listings (`ps`) and shell history. Prefer environment variables such
/// as `TELTONIKA_PASSWORD` / `NETQUALITY_*` for secrets where possible.
FlagArgs parseFlagArgs(
  List<String> args, {
  Set<String> booleanFlags = const <String>{},
  Set<String> listFlags = const <String>{},
}) {
  final scalars = <String, String>{};
  final lists = <String, List<String>>{};
  final booleans = <String>{};

  void applyValue(String key, String value) {
    if (listFlags.contains(key)) {
      (lists[key] ??= <String>[]).add(value);
    } else {
      scalars[key] = value;
    }
  }

  String? pendingKey;
  for (final arg in args) {
    if (pendingKey != null) {
      if (!arg.startsWith('--')) {
        applyValue(pendingKey, arg);
        pendingKey = null;
        continue;
      }
      // The pending flag was followed by another flag: it has no value. Drop it
      // and fall through to process `arg` as a fresh flag.
      pendingKey = null;
    }
    if (!arg.startsWith('--')) continue;
    final body = arg.substring(2);
    final eq = body.indexOf('=');
    if (eq >= 0) {
      final key = body.substring(0, eq);
      final value = body.substring(eq + 1);
      if (booleanFlags.contains(key)) {
        if (value.toLowerCase() == 'false') {
          booleans.remove(key);
        } else {
          booleans.add(key);
        }
      } else {
        applyValue(key, value);
      }
    } else if (booleanFlags.contains(body)) {
      booleans.add(body);
    } else {
      pendingKey = body;
    }
  }

  return (scalars: scalars, lists: lists, booleans: booleans);
}
