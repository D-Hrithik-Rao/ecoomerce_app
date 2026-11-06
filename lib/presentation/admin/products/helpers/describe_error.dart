import 'dart:async';

/// Readable message for an unexpected error, unwrapping the error raised
/// when waiting on a pair of futures with `.wait`.
String describeAsyncError(Object error) {
  if (error is ParallelWaitError) {
    var errors = error.errors;
    if (errors is (AsyncError?, AsyncError?)) {
      var first = errors.$1 ?? errors.$2;
      if (first != null) return '${first.error}';
    }
  }
  return '$error';
}
