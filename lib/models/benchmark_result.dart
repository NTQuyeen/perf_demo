/// Kết quả đo đạc một lần chạy cho Data Loading Lab.
class DataBenchmarkMetric {
  final int trialIndex;
  final int? firstContentTimeMs;
  final int? fullDatasetTimeMs;
  final int initialNetworkBytes;
  final int totalNetworkBytes;
  final int totalRequests;
  final int? jsonParseTimeMs;
  final String cacheStatus;
  final double worstFrameMs;
  final double jankPercent;

  const DataBenchmarkMetric({
    required this.trialIndex,
    this.firstContentTimeMs,
    this.fullDatasetTimeMs,
    required this.initialNetworkBytes,
    required this.totalNetworkBytes,
    required this.totalRequests,
    this.jsonParseTimeMs,
    required this.cacheStatus,
    this.worstFrameMs = 0.0,
    this.jankPercent = 0.0,
  });

  /// Tính trung vị (Median) từ danh sách các trials.
  static DataBenchmarkMetric computeMedian(List<DataBenchmarkMetric> list) {
    if (list.isEmpty) {
      return const DataBenchmarkMetric(
        trialIndex: 0,
        initialNetworkBytes: 0,
        totalNetworkBytes: 0,
        totalRequests: 0,
        cacheStatus: 'N/A',
      );
    }

    num? medianOfNullable(List<num?> values) {
      final nonNull = values.whereType<num>().toList()..sort();
      if (nonNull.isEmpty) return null;
      final mid = nonNull.length ~/ 2;
      if (nonNull.length % 2 == 1) {
        return nonNull[mid];
      }
      return (nonNull[mid - 1] + nonNull[mid]) / 2;
    }

    final firstContentMedian =
        medianOfNullable(list.map((m) => m.firstContentTimeMs).toList())?.round();
    final fullDatasetMedian =
        medianOfNullable(list.map((m) => m.fullDatasetTimeMs).toList())?.round();
    final initialBytesMedian =
        (medianOfNullable(list.map((m) => m.initialNetworkBytes).toList()) ?? 0).round();
    final totalBytesMedian =
        (medianOfNullable(list.map((m) => m.totalNetworkBytes).toList()) ?? 0).round();
    final requestsMedian =
        (medianOfNullable(list.map((m) => m.totalRequests).toList()) ?? 0).round();
    final parseMedian =
        medianOfNullable(list.map((m) => m.jsonParseTimeMs).toList())?.round();
    final worstFrameMedian =
        (medianOfNullable(list.map((m) => m.worstFrameMs).toList()) ?? 0.0).toDouble();
    final jankMedian =
        (medianOfNullable(list.map((m) => m.jankPercent).toList()) ?? 0.0).toDouble();

    return DataBenchmarkMetric(
      trialIndex: list.length, // Đánh dấu là kết quả gộp Median của N trials
      firstContentTimeMs: firstContentMedian,
      fullDatasetTimeMs: fullDatasetMedian,
      initialNetworkBytes: initialBytesMedian,
      totalNetworkBytes: totalBytesMedian,
      totalRequests: requestsMedian,
      jsonParseTimeMs: parseMedian,
      cacheStatus: 'Median (${list.length} trials)',
      worstFrameMs: worstFrameMedian,
      jankPercent: jankMedian,
    );
  }
}

/// Kết quả đo đạc một lần chạy cho Image Rendering Lab.
class ImageBenchmarkMetric {
  final int trialIndex;
  final int? firstImageTimeMs;
  final int? fullWorkloadTimeMs;
  final int networkBytes;
  final int decodedBytes;
  final double avgBuildMs;
  final double avgRasterMs;
  final double jankPercent;
  final double worstFrameMs;
  final double imageCacheMb;
  final double? processRssMb;

  const ImageBenchmarkMetric({
    required this.trialIndex,
    this.firstImageTimeMs,
    this.fullWorkloadTimeMs,
    required this.networkBytes,
    required this.decodedBytes,
    required this.avgBuildMs,
    required this.avgRasterMs,
    required this.jankPercent,
    this.worstFrameMs = 0.0,
    required this.imageCacheMb,
    this.processRssMb,
  });

  /// Tính trung vị (Median) từ danh sách các trials.
  static ImageBenchmarkMetric computeMedian(List<ImageBenchmarkMetric> list) {
    if (list.isEmpty) {
      return const ImageBenchmarkMetric(
        trialIndex: 0,
        networkBytes: 0,
        decodedBytes: 0,
        avgBuildMs: 0,
        avgRasterMs: 0,
        jankPercent: 0,
        imageCacheMb: 0,
      );
    }

    double? medianOfNullable(List<num?> values) {
      final nonNull = values.whereType<num>().toList()..sort();
      if (nonNull.isEmpty) return null;
      final mid = nonNull.length ~/ 2;
      if (nonNull.length % 2 == 1) {
        return nonNull[mid].toDouble();
      }
      return ((nonNull[mid - 1] + nonNull[mid]) / 2).toDouble();
    }

    final firstImageMedian =
        medianOfNullable(list.map((m) => m.firstImageTimeMs).toList())?.round();
    final fullWorkloadMedian =
        medianOfNullable(list.map((m) => m.fullWorkloadTimeMs).toList())?.round();
    final netBytesMedian =
        (medianOfNullable(list.map((m) => m.networkBytes).toList()) ?? 0).round();
    final decBytesMedian =
        (medianOfNullable(list.map((m) => m.decodedBytes).toList()) ?? 0).round();
    final buildMedian =
        medianOfNullable(list.map((m) => m.avgBuildMs).toList()) ?? 0.0;
    final rasterMedian =
        medianOfNullable(list.map((m) => m.avgRasterMs).toList()) ?? 0.0;
    final jankMedian =
        medianOfNullable(list.map((m) => m.jankPercent).toList()) ?? 0.0;
    final worstFrameMedian =
        medianOfNullable(list.map((m) => m.worstFrameMs).toList()) ?? 0.0;
    final imgCacheMedian =
        medianOfNullable(list.map((m) => m.imageCacheMb).toList()) ?? 0.0;
    final rssMedian =
        medianOfNullable(list.map((m) => m.processRssMb).toList());

    return ImageBenchmarkMetric(
      trialIndex: list.length,
      firstImageTimeMs: firstImageMedian,
      fullWorkloadTimeMs: fullWorkloadMedian,
      networkBytes: netBytesMedian,
      decodedBytes: decBytesMedian,
      avgBuildMs: buildMedian,
      avgRasterMs: rasterMedian,
      jankPercent: jankMedian,
      worstFrameMs: worstFrameMedian,
      imageCacheMb: imgCacheMedian,
      processRssMb: rssMedian,
    );
  }
}

/// Kho lưu trữ dùng chung để đối chiếu Baseline và Optimized giữa các màn hình.
/// Lưu theo khóa dạng: 'config:scenario' (VD: 'baseline:scenarioA', 'optimized:scenarioB')
/// Chỉ lưu các lượt chạy chính thức từ 5 trials trở lên để tránh ghi đè tùy tiện.
class BenchmarkRepository {
  static final BenchmarkRepository instance = BenchmarkRepository._();
  BenchmarkRepository._();

  final Map<String, DataBenchmarkMetric> _dataResults = {};
  final Map<String, ImageBenchmarkMetric> _imageResults = {};

  /// Lưu kết quả Data Benchmark.
  /// Bảo vệ kết quả chính thức (>= 5 trials) không bị ghi đè bởi lượt chạy đơn (1 trial),
  /// trừ khi truyền `forceOverwrite: true`.
  void saveDataResult(
    String configKey,
    String scenarioKey,
    DataBenchmarkMetric metric, {
    bool forceOverwrite = false,
  }) {
    final key = '$configKey:$scenarioKey';
    final existing = _dataResults[key];
    if (!forceOverwrite &&
        existing != null &&
        existing.trialIndex >= 5 &&
        metric.trialIndex < 5) {
      return;
    }
    _dataResults[key] = metric;
  }

  DataBenchmarkMetric? getDataResult(String configKey, String scenarioKey) {
    return _dataResults['$configKey:$scenarioKey'];
  }

  /// Lưu kết quả Image Benchmark.
  /// Bảo vệ kết quả chính thức (>= 5 trials) không bị ghi đè bởi lượt chạy đơn (1 trial).
  void saveImageResult(
    String configKey,
    String workloadKey,
    ImageBenchmarkMetric metric, {
    bool forceOverwrite = false,
  }) {
    final key = '$configKey:$workloadKey';
    final existing = _imageResults[key];
    if (!forceOverwrite &&
        existing != null &&
        existing.trialIndex >= 5 &&
        metric.trialIndex < 5) {
      return;
    }
    _imageResults[key] = metric;
  }

  ImageBenchmarkMetric? getImageResult(String configKey, String workloadKey) {
    return _imageResults['$configKey:$workloadKey'];
  }

  void resetAll() {
    _dataResults.clear();
    _imageResults.clear();
  }

  /// Xuất báo cáo kết quả sang định dạng CSV hoàn chỉnh, phân theo từng kịch bản và workload.
  String exportCsv() {
    final buffer = StringBuffer();
    buffer.writeln('# MOBILE PERFORMANCE TESTING LAB - BENCHMARK REPORT');
    buffer.writeln('# Exported At: ${DateTime.now().toIso8601String()}');
    buffer.writeln();

    String fmtNum(num? val) => val == null ? 'N/A' : '$val';
    String fmtFixed(double? val, int digits) =>
        val == null ? 'N/A' : val.toStringAsFixed(digits);

    // 1. Data Loading Scenarios
    final dataScenarios = [
      ('scenarioA', 'Kịch bản A: First Content (Trang đầu 20 items / 150 items)'),
      ('scenarioB', 'Kịch bản B: Full Dataset (150 items)'),
      ('scenarioC', 'Kịch bản C: Heavy Payload (5.000 items - Isolate Test)'),
    ];

    for (final s in dataScenarios) {
      final base = getDataResult('baseline', s.$1);
      final opt = getDataResult('optimized', s.$1);

      buffer.writeln('=== DATA LOADING LAB: ${s.$2} ===');
      buffer.writeln('Metric,Baseline,Optimized,Unit,Ghi chú');
      buffer.writeln(
          'Trials,${fmtNum(base?.trialIndex)},${fmtNum(opt?.trialIndex)},trials,Số lượt đo (5 = Median chuẩn)');
      buffer.writeln(
          'First Content Time,${fmtNum(base?.firstContentTimeMs)},${fmtNum(opt?.firstContentTimeMs)},ms,Thời gian hiển thị 20 bản ghi đầu');
      buffer.writeln(
          'Full Dataset Time,${fmtNum(base?.fullDatasetTimeMs)},${fmtNum(opt?.fullDatasetTimeMs)},ms,Thời gian hoàn tất toàn bộ');
      buffer.writeln(
          'Initial Network Bytes,${fmtNum(base?.initialNetworkBytes)},${fmtNum(opt?.initialNetworkBytes)},bytes,Dung lượng mạng nội dung đầu');
      buffer.writeln(
          'Total Network Bytes,${fmtNum(base?.totalNetworkBytes)},${fmtNum(opt?.totalNetworkBytes)},bytes,Tổng dung lượng mạng toàn bộ');
      buffer.writeln(
          'Request Count,${fmtNum(base?.totalRequests)},${fmtNum(opt?.totalRequests)},requests,Tổng số HTTP requests');
      buffer.writeln(
          'JSON Parse Time,${fmtNum(base?.jsonParseTimeMs)},${fmtNum(opt?.jsonParseTimeMs)},ms,Thời gian giải mã JSON');
      buffer.writeln(
          'Worst Frame Time,${fmtFixed(base?.worstFrameMs, 1)},${fmtFixed(opt?.worstFrameMs, 1)},ms,Khung hình dài nhất trong quá trình parse');
      buffer.writeln(
          'Jank Percentage,${fmtFixed(base?.jankPercent, 1)},${fmtFixed(opt?.jankPercent, 1)},%,Tỷ lệ khung hình giật');
      buffer.writeln();
    }

    // 2. Image Rendering Workloads
    final imageWorkloads = [
      ('viewport', 'Workload 1: Viewport (Ảnh ban đầu)'),
      ('fullDataset', 'Workload 2: Full Dataset (Cuộn 100 ảnh)'),
    ];

    for (final w in imageWorkloads) {
      final base = getImageResult('baseline', w.$1);
      final opt = getImageResult('optimized', w.$1);

      buffer.writeln('=== IMAGE RENDERING LAB: ${w.$2} ===');
      buffer.writeln('Metric,Baseline,Optimized,Unit,Ghi chú');
      buffer.writeln(
          'Trials,${fmtNum(base?.trialIndex)},${fmtNum(opt?.trialIndex)},trials,Số lượt đo (5 = Median chuẩn)');
      buffer.writeln(
          'First Image Time,${fmtNum(base?.firstImageTimeMs)},${fmtNum(opt?.firstImageTimeMs)},ms,Thời gian hiển thị ảnh đầu tiên');
      buffer.writeln(
          'Full Workload Time,${fmtNum(base?.fullWorkloadTimeMs)},${fmtNum(opt?.fullWorkloadTimeMs)},ms,Thời gian hoàn tất toàn bộ ảnh');
      buffer.writeln(
          'Network Bytes,${fmtNum(base?.networkBytes)},${fmtNum(opt?.networkBytes)},bytes,Tổng dung lượng tải qua mạng');
      buffer.writeln(
          'Decoded Image Bytes,${fmtNum(base?.decodedBytes)},${fmtNum(opt?.decodedBytes)},bytes,Dung lượng bitmap sau giải mã');
      buffer.writeln(
          'Avg Build Time,${fmtFixed(base?.avgBuildMs, 2)},${fmtFixed(opt?.avgBuildMs, 2)},ms,Thời gian UI Build trung bình');
      buffer.writeln(
          'Avg Raster Time,${fmtFixed(base?.avgRasterMs, 2)},${fmtFixed(opt?.avgRasterMs, 2)},ms,Thời gian GPU Raster trung bình');
      buffer.writeln(
          'Worst Frame,${fmtFixed(base?.worstFrameMs, 1)},${fmtFixed(opt?.worstFrameMs, 1)},ms,Khung hình chậm nhất');
      buffer.writeln(
          'Jank Percentage,${fmtFixed(base?.jankPercent, 1)},${fmtFixed(opt?.jankPercent, 1)},%,Tỷ lệ khung hình vượt ngưỡng');
      buffer.writeln(
          'ImageCache Memory,${fmtFixed(base?.imageCacheMb, 2)},${fmtFixed(opt?.imageCacheMb, 2)},MB,Bộ nhớ Flutter ImageCache');
      buffer.writeln(
          'Process RSS,${fmtFixed(base?.processRssMb, 2)},${fmtFixed(opt?.processRssMb, 2)},MB,Bộ nhớ Resident Set Size của OS');
      buffer.writeln();
    }

    return buffer.toString();
  }
}
