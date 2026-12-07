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

    num medianOf(List<num?> values) {
      final nonNull = values.whereType<num>().toList()..sort();
      if (nonNull.isEmpty) return 0;
      final mid = nonNull.length ~/ 2;
      if (nonNull.length % 2 == 1) {
        return nonNull[mid];
      }
      return (nonNull[mid - 1] + nonNull[mid]) / 2;
    }

    final firstContentMedian =
        medianOf(list.map((m) => m.firstContentTimeMs).toList()).round();
    final fullDatasetMedian =
        medianOf(list.map((m) => m.fullDatasetTimeMs).toList()).round();
    final initialBytesMedian =
        medianOf(list.map((m) => m.initialNetworkBytes).toList()).round();
    final totalBytesMedian =
        medianOf(list.map((m) => m.totalNetworkBytes).toList()).round();
    final requestsMedian =
        medianOf(list.map((m) => m.totalRequests).toList()).round();
    final parseMedian =
        medianOf(list.map((m) => m.jsonParseTimeMs).toList()).round();
    final worstFrameMedian =
        medianOf(list.map((m) => m.worstFrameMs).toList()).toDouble();
    final jankMedian =
        medianOf(list.map((m) => m.jankPercent).toList()).toDouble();

    return DataBenchmarkMetric(
      trialIndex: list.length, // Đánh dấu là kết quả gộp Median của N trials
      firstContentTimeMs: firstContentMedian > 0 ? firstContentMedian : null,
      fullDatasetTimeMs: fullDatasetMedian > 0 ? fullDatasetMedian : null,
      initialNetworkBytes: initialBytesMedian,
      totalNetworkBytes: totalBytesMedian,
      totalRequests: requestsMedian,
      jsonParseTimeMs: parseMedian > 0 ? parseMedian : null,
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

    double medianOf(List<num?> values) {
      final nonNull = values.whereType<num>().toList()..sort();
      if (nonNull.isEmpty) return 0.0;
      final mid = nonNull.length ~/ 2;
      if (nonNull.length % 2 == 1) {
        return nonNull[mid].toDouble();
      }
      return ((nonNull[mid - 1] + nonNull[mid]) / 2).toDouble();
    }

    final firstImageMedian =
        medianOf(list.map((m) => m.firstImageTimeMs).toList()).round();
    final fullWorkloadMedian =
        medianOf(list.map((m) => m.fullWorkloadTimeMs).toList()).round();
    final netBytesMedian =
        medianOf(list.map((m) => m.networkBytes).toList()).round();
    final decBytesMedian =
        medianOf(list.map((m) => m.decodedBytes).toList()).round();
    final buildMedian = medianOf(list.map((m) => m.avgBuildMs).toList());
    final rasterMedian = medianOf(list.map((m) => m.avgRasterMs).toList());
    final jankMedian = medianOf(list.map((m) => m.jankPercent).toList());
    final worstFrameMedian = medianOf(list.map((m) => m.worstFrameMs).toList());
    final imgCacheMedian = medianOf(list.map((m) => m.imageCacheMb).toList());
    final rssMedian = medianOf(list.map((m) => m.processRssMb).toList());

    return ImageBenchmarkMetric(
      trialIndex: list.length,
      firstImageTimeMs: firstImageMedian > 0 ? firstImageMedian : null,
      fullWorkloadTimeMs: fullWorkloadMedian > 0 ? fullWorkloadMedian : null,
      networkBytes: netBytesMedian,
      decodedBytes: decBytesMedian,
      avgBuildMs: buildMedian,
      avgRasterMs: rasterMedian,
      jankPercent: jankMedian,
      worstFrameMs: worstFrameMedian,
      imageCacheMb: imgCacheMedian,
      processRssMb: rssMedian > 0 ? rssMedian : null,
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

  void saveDataResult(String configKey, String scenarioKey, DataBenchmarkMetric metric) {
    _dataResults['$configKey:$scenarioKey'] = metric;
  }

  DataBenchmarkMetric? getDataResult(String configKey, String scenarioKey) {
    return _dataResults['$configKey:$scenarioKey'];
  }

  void saveImageResult(String configKey, String workloadKey, ImageBenchmarkMetric metric) {
    _imageResults['$configKey:$workloadKey'] = metric;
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
    buffer.writeln('# MOBILE PERFORMANCE TESTING LAB - BENCHMARK REPORT (5-TRIAL MEDIAN)');
    buffer.writeln('# Exported At: ${DateTime.now().toIso8601String()}');
    buffer.writeln();

    String fmtNum(num? val, [String suffix = '']) =>
        val == null ? 'N/A' : '$val$suffix';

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
          'Worst Frame Time,${base != null ? base.worstFrameMs.toStringAsFixed(1) : "N/A"},${opt != null ? opt.worstFrameMs.toStringAsFixed(1) : "N/A"},ms,Khung hình dài nhất trong quá trình parse');
      buffer.writeln(
          'Jank Percentage,${base != null ? "${base.jankPercent.toStringAsFixed(1)}%" : "N/A"},${opt != null ? "${opt.jankPercent.toStringAsFixed(1)}%" : "N/A"},%,Tỷ lệ khung hình giật');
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
          'First Image Time,${fmtNum(base?.firstImageTimeMs)},${fmtNum(opt?.firstImageTimeMs)},ms,Thời gian hiển thị ảnh đầu tiên');
      buffer.writeln(
          'Full Workload Time,${fmtNum(base?.fullWorkloadTimeMs)},${fmtNum(opt?.fullWorkloadTimeMs)},ms,Thời gian hoàn tất toàn bộ ảnh');
      buffer.writeln(
          'Network Bytes,${fmtNum(base?.networkBytes)},${fmtNum(opt?.networkBytes)},bytes,Tổng dung lượng tải qua mạng');
      buffer.writeln(
          'Decoded Image Bytes,${fmtNum(base?.decodedBytes)},${fmtNum(opt?.decodedBytes)},bytes,Dung lượng bitmap sau giải mã');
      buffer.writeln(
          'Avg Build Time,${base != null ? base.avgBuildMs.toStringAsFixed(2) : "N/A"},${opt != null ? opt.avgBuildMs.toStringAsFixed(2) : "N/A"},ms,Thời gian UI Build trung bình');
      buffer.writeln(
          'Avg Raster Time,${base != null ? base.avgRasterMs.toStringAsFixed(2) : "N/A"},${opt != null ? opt.avgRasterMs.toStringAsFixed(2) : "N/A"},ms,Thời gian GPU Raster trung bình');
      buffer.writeln(
          'Worst Frame,${base != null ? "${base.worstFrameMs.toStringAsFixed(1)} ms" : "N/A"},${opt != null ? "${opt.worstFrameMs.toStringAsFixed(1)} ms" : "N/A"},ms,Khung hình chậm nhất');
      buffer.writeln(
          'Jank Percentage,${base != null ? "${base.jankPercent.toStringAsFixed(1)}%" : "N/A"},${opt != null ? "${opt.jankPercent.toStringAsFixed(1)}%" : "N/A"},%,Tỷ lệ khung hình vượt 16.7ms');
      buffer.writeln(
          'ImageCache Memory,${base != null ? base.imageCacheMb.toStringAsFixed(2) : "N/A"},${opt != null ? opt.imageCacheMb.toStringAsFixed(2) : "N/A"},MB,Bộ nhớ Flutter ImageCache');
      buffer.writeln(
          'Process RSS,${base?.processRssMb != null ? base!.processRssMb!.toStringAsFixed(2) : "N/A"},${opt?.processRssMb != null ? opt!.processRssMb!.toStringAsFixed(2) : "N/A"},MB,Bộ nhớ Resident Set Size của OS');
      buffer.writeln();
    }

    return buffer.toString();
  }
}
