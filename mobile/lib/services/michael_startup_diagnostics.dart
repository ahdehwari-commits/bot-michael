import 'dart:developer' as developer;
import 'dart:io';

/// Offline, timestamped startup/error trace for diagnosing the first failing
/// Michael module. It deliberately uses dart:io only: no platform channel,
/// SharedPreferences, or path_provider is touched by the logger itself.
abstract final class MichaelStartupDiagnostics {
  static final Stopwatch _clock = Stopwatch()..start();
  static final String _session = DateTime.now().toIso8601String();
  static int _sequence = 0;
  static Future<void> _writeQueue = Future<void>.value();

  static File get _file =>
      File('${Directory.systemTemp.path}/michael-startup-diagnostics.log');

  static Future<void> mark(
    String code,
    String stage, {
    String severity = 'INFO',
  }) {
    final sequence = ++_sequence;
    final safeStage = stage.replaceAll('\n', r'\n').replaceAll('\r', r'\r');
    final line = '${DateTime.now().toIso8601String()}'
        ' | +${_clock.elapsedMilliseconds}ms'
        ' | session=$_session'
        ' | pid=$pid'
        ' | #$sequence'
        ' | $severity'
        ' | $code'
        ' | $safeStage';

    // Logcat receives the marker immediately; the private file is flushed
    // before this Future completes so a native crash cannot lose prior stages.
    developer.log(line, name: 'MICHAEL_STARTUP');
    _writeQueue = _writeQueue.then((_) async {
      try {
        final file = _file;
        if (await file.exists() && await file.length() > 512 * 1024) {
          await file.writeAsString(
            '--- previous startup trace rotated at ${DateTime.now().toIso8601String()} ---\n',
            flush: true,
          );
        }
        await file.writeAsString('$line\n', mode: FileMode.append, flush: true);
      } catch (error) {
        developer.log('STARTUP_LOG_WRITE_FAILED: $error', name: 'MICHAEL_STARTUP');
      }
    });
    return _writeQueue;
  }

  static Future<void> recordError(
    String code,
    String stage,
    Object error,
    StackTrace stackTrace, {
    String severity = 'ERROR',
  }) {
    final compactStack = stackTrace.toString().split('\n').take(12).join(' <- ');
    return mark(code, '$stage | error=$error | stack=$compactStack', severity: severity);
  }

  static Future<String> readAll() async {
    await _writeQueue;
    try {
      if (!await _file.exists()) return '';
      return await _file.readAsString();
    } catch (error) {
      return 'خواندن گزارش ناموفق بود: $error';
    }
  }

  static Future<void> clear() async {
    await _writeQueue;
    try {
      if (await _file.exists()) await _file.delete();
    } catch (error) {
      developer.log('STARTUP_LOG_CLEAR_FAILED: $error', name: 'MICHAEL_STARTUP');
    }
  }
}
