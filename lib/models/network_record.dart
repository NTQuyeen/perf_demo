/// Đại diện cho bản ghi của một HTTP request trong Network Monitor.
class NetworkRequestRecord {
  final int id;
  final String url;
  final String endpoint;
  final String method;
  final DateTime startTime;
  final DateTime endTime;
  final int durationMs;
  final int statusCode;
  final int responseBytes;
  final int relativeStartMs; // Thời điểm bắt đầu tính từ lúc benchmark chạy (t=0)

  const NetworkRequestRecord({
    required this.id,
    required this.url,
    required this.endpoint,
    required this.method,
    required this.startTime,
    required this.endTime,
    required this.durationMs,
    required this.statusCode,
    required this.responseBytes,
    required this.relativeStartMs,
  });

  String get summary {
    final kb = (responseBytes / 1024).toStringAsFixed(1);
    return '$endpoint -> $statusCode (${durationMs}ms, ${kb}KB)';
  }
}
