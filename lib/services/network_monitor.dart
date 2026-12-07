import 'dart:async';
import 'package:http/http.dart' as http;
import '../models/network_record.dart';

/// Service quản lý và theo dõi toàn diện các request mạng phục vụ Network Monitoring.
class NetworkMonitor {
  final List<NetworkRequestRecord> _records = [];
  Stopwatch? _benchmarkTimer;
  int _requestCounter = 0;

  /// Bắt đầu một session benchmark mới.
  void startSession() {
    _records.clear();
    _requestCounter = 0;
    _benchmarkTimer = Stopwatch()..start();
  }

  /// Dừng session benchmark hiện tại.
  void stopSession() {
    _benchmarkTimer?.stop();
  }

  /// Reset toàn bộ số liệu.
  void reset() {
    _records.clear();
    _requestCounter = 0;
    _benchmarkTimer?.reset();
    _benchmarkTimer = null;
  }

  /// Thực hiện HTTP GET có đo lường chi tiết.
  Future<http.Response> get(Uri uri, {Map<String, String>? headers}) async {
    final reqId = ++_requestCounter;
    final relativeStartMs = _benchmarkTimer?.elapsedMilliseconds ?? 0;
    final startTime = DateTime.now();
    final stopwatch = Stopwatch()..start();

    http.Response response;
    try {
      response = await http.get(uri, headers: headers);
    } finally {
      stopwatch.stop();
    }

    final endTime = DateTime.now();
    final durationMs = stopwatch.elapsedMilliseconds;
    final responseBytes = response.bodyBytes.length;

    // Trích xuất path + query để hiển thị ngắn gọn trên timeline
    final endpoint = uri.hasQuery ? '${uri.path}?${uri.query}' : uri.path;

    final record = NetworkRequestRecord(
      id: reqId,
      url: uri.toString(),
      endpoint: endpoint,
      method: 'GET',
      startTime: startTime,
      endTime: endTime,
      durationMs: durationMs,
      statusCode: response.statusCode,
      responseBytes: responseBytes,
      relativeStartMs: relativeStartMs,
    );

    _records.add(record);
    return response;
  }

  /// Danh sách các bản ghi request.
  List<NetworkRequestRecord> get records => List.unmodifiable(_records);

  /// Tổng số request đã thực hiện.
  int get totalRequests => _records.length;

  /// Tổng dung lượng response nhận được (bytes).
  int get totalReceivedBytes =>
      _records.fold(0, (sum, item) => sum + item.responseBytes);

  /// Tổng thời gian thực thi các request mạng (cộng dồn durationMs).
  int get totalRequestTimeMs =>
      _records.fold(0, (sum, item) => sum + item.durationMs);

  /// Thời gian wall-clock từ lúc bắt đầu session.
  int get sessionElapsedMs => _benchmarkTimer?.elapsedMilliseconds ?? 0;
}

