import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/benchmark_result.dart';
import '../models/photo.dart';
import '../services/cache_manager.dart';
import '../services/network_monitor.dart';
import '../services/perf_monitor.dart';
import '../widgets/metrics_cards.dart';
import '../widgets/network_timeline.dart';
import 'comparison_screen.dart';

const String kApi = 'https://jsonplaceholder.typicode.com';
const int kTotalRecords = 150; // Tập 150 bản ghi chuẩn (Kịch bản A & B)
const int kHeavyRecords = 5000; // Tập 5.000 bản ghi ~1MB JSON (Kịch bản C - Isolate Test)
const int kPageSize = 20; // 20 bản ghi/trang cho bản Optimized
const Duration kCacheTtl = Duration(minutes: 2);
const int kIsolateThresholdBytes = 50 * 1024; // Chỉ spawn compute() khi payload >= 50KB để tránh overhead Isolate
const double kTextRowHeight = 72.0;

class DataConfig {
  final bool paginate;
  final bool cache;
  final bool isolate;

  const DataConfig({
    required this.paginate,
    required this.cache,
    required this.isolate,
  });

  static const baseline = DataConfig(
    paginate: false,
    cache: false,
    isolate: false,
  );

  static const optimized = DataConfig(
    paginate: true,
    cache: true,
    isolate: true,
  );

  bool get isBaseline => !paginate && !cache && !isolate;
  bool get isOptimized => paginate && cache && isolate;

  String get configKey =>
      isBaseline ? 'baseline' : (isOptimized ? 'optimized' : 'custom');

  String get displayLabel =>
      isBaseline ? 'BASELINE' : (isOptimized ? 'OPTIMIZED' : 'CUSTOM');

  DataConfig copyWith({bool? paginate, bool? cache, bool? isolate}) {
    return DataConfig(
      paginate: paginate ?? this.paginate,
      cache: cache ?? this.cache,
      isolate: isolate ?? this.isolate,
    );
  }
}

class DataLoadingLabScreen extends StatefulWidget {
  final String title;
  final DataConfig initialConfig;

  const DataLoadingLabScreen({
    super.key,
    required this.title,
    required this.initialConfig,
  });

  @override
  State<DataLoadingLabScreen> createState() => _DataLoadingLabScreenState();
}

class _DataLoadingLabScreenState extends State<DataLoadingLabScreen>
    with SingleTickerProviderStateMixin {
  final NetworkMonitor _networkMonitor = NetworkMonitor();
  final FrameTimingMonitor _frameMonitor = FrameTimingMonitor();
  final ScrollController _scrollController = ScrollController();
  final Stopwatch _sessionTimer = Stopwatch();
  late final AnimationController _pulseController;

  late DataConfig _cfg = widget.initialConfig;

  final List<Photo> _photos = [];
  int _datasetTarget = kTotalRecords; // 150 (A/B) hoặc 5000 (C - 1MB JSON)
  int _page = 1;
  bool _isRunning = false;
  bool _isLoadingInitial = false;
  bool _isLoadingMore = false;
  bool _hasMore = true;
  bool _isFromCache = false;
  String? _errorMessage;
  String _statusMessage = 'Sẵn sàng';

  int? _firstContentTimeMs;
  int? _fullDatasetTimeMs;
  int _initialNetworkBytes = 0;
  int _totalNetworkBytes = 0;
  int _totalParseTimeUs = 0;
  int _completedRequests = 0;
  bool _usedBackgroundIsolate = false;

  final List<DataBenchmarkMetric> _scenarioATrials = [];
  final List<DataBenchmarkMetric> _scenarioBTrials = [];
  DataBenchmarkMetric? _latestMedianSummary;

  int _runId = 0;

  int get _totalParseTimeMs => (_totalParseTimeUs / 1000.0).round();

  /// Tiền tố 'cache.' giúp AppCacheManager.clearDataCache() xóa sạch đúng các key này.
  String _cacheKey() =>
      'cache.data_lab_${_datasetTarget}_${_cfg.paginate ? "paged" : "full"}';
  String _cacheTsKey() => '${_cacheKey()}.ts';

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    )..repeat();
    _scrollController.addListener(_onScroll);
    _startBenchmark(isCold: false, trialCount: 1);
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _scrollController.dispose();
    _frameMonitor.stop();
    _networkMonitor.stopSession();
    super.dispose();
  }

  bool _isAlive(int runId) => mounted && runId == _runId;

  void _applyConfig(DataConfig newConfig) {
    if (_isRunning) return;
    setState(() => _cfg = newConfig);
    _startBenchmark(isCold: true, trialCount: 1);
  }

  void _onScroll() {
    if (_isRunning ||
        !_cfg.paginate ||
        !_scrollController.hasClients ||
        !_hasMore) {
      return;
    }
    if (_isLoadingInitial || _isLoadingMore) return;

    final position = _scrollController.position;
    if (position.pixels > position.maxScrollExtent - 350) {
      _fetchNextPage();
    }
  }

  Future<void> _startBenchmark({
    required bool isCold,
    required int trialCount,
  }) async {
    if (_isRunning) return;

    final runId = ++_runId;
    final modeLabel = _cfg.displayLabel;

    setState(() {
      _isRunning = true;
      _errorMessage = null;
      _scenarioATrials.clear();
      _scenarioBTrials.clear();
      _latestMedianSummary = null;
      _statusMessage = trialCount > 1
          ? 'Đang đo $modeLabel: 0/$trialCount lượt...'
          : 'Đang nạp $modeLabel (${isCold ? "COLD" : "WARM"})...';
    });

    for (int t = 1; t <= trialCount; t++) {
      if (!_isAlive(runId)) break;

      if (trialCount > 1) {
        setState(() {
          _statusMessage = 'Đang đo $modeLabel (Lượt $t/$trialCount)...';
        });
      }

      await _executeSingleTrial(
        runId: runId,
        isCold: isCold,
        trialIndex: t,
        autoLoadAllPages: trialCount > 1 && _datasetTarget == kTotalRecords && _cfg.paginate,
      );

      if (!_isAlive(runId)) break;

      if (t < trialCount) {
        await Future.delayed(const Duration(milliseconds: 300));
      }
    }

    if (!_isAlive(runId)) return;

    final configKey = _cfg.configKey;

    if (_datasetTarget == kHeavyRecords) {
      final result = _scenarioATrials.length > 1
          ? DataBenchmarkMetric.computeMedian(_scenarioATrials)
          : (_scenarioATrials.isNotEmpty ? _scenarioATrials.first : null);
      if (result != null) {
        BenchmarkRepository.instance.saveDataResult(
          configKey,
          'scenarioC',
          result,
          forceOverwrite: trialCount >= 5,
        );
        _latestMedianSummary = result;
      }
    } else {
      final resA = _scenarioATrials.length > 1
          ? DataBenchmarkMetric.computeMedian(_scenarioATrials)
          : (_scenarioATrials.isNotEmpty ? _scenarioATrials.first : null);
      final resB = _scenarioBTrials.length > 1
          ? DataBenchmarkMetric.computeMedian(_scenarioBTrials)
          : (_scenarioBTrials.isNotEmpty ? _scenarioBTrials.first : null);

      if (resA != null) {
        BenchmarkRepository.instance.saveDataResult(
          configKey,
          'scenarioA',
          resA,
          forceOverwrite: trialCount >= 5,
        );
        _latestMedianSummary = resA;
      }
      if (resB != null) {
        BenchmarkRepository.instance.saveDataResult(
          configKey,
          'scenarioB',
          resB,
          forceOverwrite: trialCount >= 5,
        );
      }
    }

    setState(() {
      _isRunning = false;
      _statusMessage = trialCount > 1
          ? 'Đã đo xong $trialCount lượt $modeLabel (Trung vị - Median)'
          : 'Hoàn tất nạp $modeLabel (${isCold ? "COLD" : "WARM"})';
    });
  }

  Future<void> _executeSingleTrial({
    required int runId,
    required bool isCold,
    required int trialIndex,
    required bool autoLoadAllPages,
  }) async {
    if (isCold) {
      await AppCacheManager.clearCold();
    } else {
      AppCacheManager.clearWarm();
    }

    // Nạp sẵn SharedPreferences trước khi bắt đầu bấm giờ để không tính phí khởi tạo plugin vào First Content
    final SharedPreferences? prefs =
        _cfg.cache ? await SharedPreferences.getInstance() : null;

    if (!_isAlive(runId)) return;

    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0.0);
    }

    _frameMonitor.reset();
    _frameMonitor.start();
    _networkMonitor.startSession();

    setState(() {
      _photos.clear();
      _page = 1;
      _isLoadingInitial = true;
      _isLoadingMore = false;
      _hasMore = true;
      _isFromCache = false;
      _errorMessage = null;
      _firstContentTimeMs = null;
      _fullDatasetTimeMs = null;
      _initialNetworkBytes = 0;
      _totalNetworkBytes = 0;
      _totalParseTimeUs = 0;
      _completedRequests = 0;
      _usedBackgroundIsolate = false;
    });

    _sessionTimer.reset();
    _sessionTimer.start();

    try {
      if (!_cfg.paginate) {
        // BASELINE (KHÔNG PHÂN TRANG / KHÔNG GOM REQUEST) cho cả 150 và 5.000 items:
        // Gửi từng HTTP request riêng biệt (/photos/1 .. /photos/N),
        // parse JSON trực tiếp trên UI Thread và dựng danh sách eager bằng Column.
        await _loadBaselineIndividualRequests(
          runId,
          trialIndex: trialIndex,
          prefs: prefs,
        );
      } else {
        // OPTIMIZED (PHÂN TRANG 20/TRANG + CACHE + ADAPTIVE ISOLATE) cho cả 150 và 5.000 items:
        await _loadPaginatedFirstPage(
          runId,
          trialIndex: trialIndex,
          prefs: prefs,
        );

        if (autoLoadAllPages && _isAlive(runId)) {
          while (_hasMore && _isAlive(runId)) {
            await _fetchNextPage(
              recordAsTrial: true,
              trialIndex: trialIndex,
            );
          }
        }
      }
    } catch (e) {
      if (_isAlive(runId)) {
        setState(() {
          _errorMessage = '$e';
          _isLoadingInitial = false;
        });
      }
    } finally {
      _networkMonitor.stopSession();
      if (!_cfg.paginate || autoLoadAllPages) {
        _frameMonitor.stop();
        _sessionTimer.stop();
      }
    }
  }

  /// Baseline (Không phân trang) cho cả 150 và 5.000 items:
  /// Gửi từng HTTP request riêng lẻ cho từng bản ghi (/photos/1 .. /photos/N).
  Future<void> _loadBaselineIndividualRequests(
    int runId, {
    required int trialIndex,
    required SharedPreferences? prefs,
  }) async {
    // Nếu người dùng bật thử Cache riêng lẻ (Ablation), kiểm tra cache hợp lệ trước
    if (_cfg.cache && prefs != null && _datasetTarget != kHeavyRecords) {
      final cached = _readValidCache(prefs);
      if (cached != null) {
        final items = await _parseJsonAdaptive(cached);
        if (!_isAlive(runId)) return;

        setState(() {
          _photos
            ..clear()
            ..addAll(items);
          _completedRequests = items.length;
          _hasMore = false;
          _isFromCache = true;
          _isLoadingInitial = false;
        });

        await WidgetsBinding.instance.endOfFrame;
        if (!_isAlive(runId)) return;

        final elapsedMs = _sessionTimer.elapsedMilliseconds;
        setState(() {
          _firstContentTimeMs = elapsedMs;
          _fullDatasetTimeMs = elapsedMs;
        });

        final metric = _buildCurrentMetric(trialIndex);
        _scenarioATrials.add(metric);
        _scenarioBTrials.add(metric);
        return;
      }
    }

    final totalToFetch = _datasetTarget; // 150 hoặc 5.000 requests riêng biệt
    final List<Photo> loadedPhotos = [];
    int completed = 0;
    int totalBytes = 0;
    int parseTimeUs = 0;

    // 150 items: gửi đồng thời 150 requests; 5.000 items: gửi theo pool 100 concurrent connections tránh chạm giới hạn socket OS
    final poolSize = totalToFetch <= 150 ? totalToFetch : 100;
    final ids = List.generate(totalToFetch, (i) => i + 1);

    for (int i = 0; i < ids.length; i += poolSize) {
      if (!_isAlive(runId)) return;
      final chunk = ids.sublist(i, (i + poolSize).clamp(0, ids.length));

      final chunkFutures = chunk.map((id) async {
        final uri = Uri.parse('$kApi/photos/$id');
        final response = await _networkMonitor.get(uri);
        if (!_isAlive(runId)) return null;

        if (response.statusCode == 200) {
          totalBytes += response.bodyBytes.length;

          // Parse JSON từng bản ghi ngay trên UI Thread (đo bằng microsecond để không mất số lẻ < 1ms)
          final sw = Stopwatch()..start();
          final jsonMap = jsonDecode(response.body) as Map<String, dynamic>;
          final photo = Photo.fromJson(jsonMap);
          sw.stop();
          parseTimeUs += sw.elapsedMicroseconds;

          return photo;
        }
        return null;
      });

      final results = await Future.wait(chunkFutures);
      if (!_isAlive(runId)) return;

      for (final p in results) {
        if (p != null) loadedPhotos.add(p);
      }

      completed += chunk.length;
      if (mounted) {
        setState(() {
          _completedRequests = completed;
          _initialNetworkBytes = totalBytes;
          _totalNetworkBytes = totalBytes;
          _totalParseTimeUs = parseTimeUs;
        });
      }
    }

    if (!_isAlive(runId)) return;

    // Với 5.000 items trong Column eager, giới hạn hiển thị 200 item để tránh crash tràn RAM (OOM) widget tree
    final displayItems = _datasetTarget == kHeavyRecords
        ? loadedPhotos.take(200).toList()
        : loadedPhotos;

    setState(() {
      _photos
        ..clear()
        ..addAll(displayItems);
      _hasMore = false;
      _isFromCache = false;
      _isLoadingInitial = false;
    });

    await WidgetsBinding.instance.endOfFrame;
    if (!_isAlive(runId)) return;

    final elapsedMs = _sessionTimer.elapsedMilliseconds;
    setState(() {
      _firstContentTimeMs = elapsedMs;
      _fullDatasetTimeMs = elapsedMs;
    });

    final metric = _buildCurrentMetric(trialIndex);
    _scenarioATrials.add(metric);
    if (_datasetTarget == kTotalRecords) {
      _scenarioBTrials.add(metric);
    }

    // Nếu bật cache trong chế độ Ablation (tập 150), lưu cache ngầm sau khi đã render UI
    if (_cfg.cache &&
        prefs != null &&
        _datasetTarget != kHeavyRecords &&
        loadedPhotos.isNotEmpty) {
      unawaited(
        _writeCache(
          prefs,
          jsonEncode(loadedPhotos.map((p) => p.toJson()).toList()),
        ),
      );
    }
  }

  /// Tải trang đầu 20 bản ghi (Phân trang + Cache không chặn UI + Adaptive Isolate).
  Future<void> _loadPaginatedFirstPage(
    int runId, {
    required int trialIndex,
    required SharedPreferences? prefs,
  }) async {
    String? rawBody;
    bool fromCache = false;

    // 1. Kiểm tra Cache hợp lệ (trong thời hạn kCacheTtl) -> 0 request, 0 bytes mạng!
    if (_cfg.cache && prefs != null) {
      final cached = _readValidCache(prefs);
      if (cached != null) {
        rawBody = cached;
        fromCache = true;
      }
    }

    // 2. Nếu Cache Miss hoặc đã hết TTL -> Tải trang 1 từ API
    if (rawBody == null) {
      final uri = Uri.parse('$kApi/photos?_page=1&_limit=$kPageSize');
      final response = await _networkMonitor.get(uri);

      if (!_isAlive(runId)) return;
      if (response.statusCode != 200) {
        throw Exception('HTTP Error ${response.statusCode}');
      }

      rawBody = response.body;
      _initialNetworkBytes = response.bodyBytes.length;
      _totalNetworkBytes += response.bodyBytes.length;
    }

    // 3. Parse JSON (chỉ dùng compute() khi payload đủ lớn để không tốn phí spawn Isolate cho 4KB)
    final items = await _parseJsonAdaptive(rawBody);
    if (!_isAlive(runId)) return;

    setState(() {
      _photos
        ..clear()
        ..addAll(items);
      _page = 1;
      _hasMore = _photos.length < _datasetTarget;
      _isFromCache = fromCache;
      _isLoadingInitial = false;
    });

    await WidgetsBinding.instance.endOfFrame;
    if (!_isAlive(runId)) return;

    setState(() {
      _firstContentTimeMs = _sessionTimer.elapsedMilliseconds;
    });

    _scenarioATrials.add(_buildCurrentMetric(trialIndex));

    // 4. Ghi Cache bất đồng bộ ở nền (Fire-and-forget) SAU KHI đã hiển thị UI -> không làm chậm First Content!
    if (!fromCache && _cfg.cache && prefs != null) {
      unawaited(_writeCache(prefs, rawBody));
    }
  }

  /// Parse JSON thông minh: chỉ đẩy sang background isolate (`compute`) khi bật `isolate`
  /// VÀ payload vượt ngưỡng `kIsolateThresholdBytes` (50KB) để tránh overhead khởi tạo Isolate trên JSON nhỏ.
  Future<List<Photo>> _parseJsonAdaptive(String rawBody) async {
    final shouldSpawnIsolate =
        _cfg.isolate && rawBody.length >= kIsolateThresholdBytes;
    _usedBackgroundIsolate = shouldSpawnIsolate;

    final sw = Stopwatch()..start();
    final items = shouldSpawnIsolate
        ? await compute(parsePhotos, rawBody)
        : parsePhotos(rawBody);
    sw.stop();
    _totalParseTimeUs += sw.elapsedMicroseconds;
    return items;
  }

  /// Tải trang kế tiếp khi người dùng cuộn hoặc khi benchmark tự động chạy Kịch bản B.
  Future<void> _fetchNextPage({
    bool recordAsTrial = false,
    int trialIndex = 1,
  }) async {
    if (_isLoadingMore || !_hasMore || !_cfg.paginate) return;

    final runId = _runId;
    final nextPage = _page + 1;
    final totalPages = (_datasetTarget / kPageSize).ceil();

    setState(() => _isLoadingMore = true);

    try {
      final isLastPage = nextPage == totalPages;
      final limit = isLastPage
          ? (_datasetTarget - (totalPages - 1) * kPageSize)
          : kPageSize;
      final start = (nextPage - 1) * kPageSize;

      final uri = Uri.parse('$kApi/photos?_start=$start&_limit=$limit');
      final response = await _networkMonitor.get(uri);

      if (!_isAlive(runId)) return;
      if (response.statusCode != 200) {
        throw Exception('Lỗi trang $nextPage: HTTP ${response.statusCode}');
      }

      _totalNetworkBytes += response.bodyBytes.length;

      final items = await _parseJsonAdaptive(response.body);
      if (!_isAlive(runId)) return;

      setState(() {
        _photos.addAll(items);
        _page = nextPage;
        _hasMore = _photos.length < _datasetTarget;
      });

      if (_photos.length >= _datasetTarget) {
        await WidgetsBinding.instance.endOfFrame;
        if (!_isAlive(runId)) return;

        setState(() {
          _fullDatasetTimeMs = _sessionTimer.elapsedMilliseconds;
        });

        final metric = _buildCurrentMetric(trialIndex);
        if (recordAsTrial) {
          _scenarioBTrials.add(metric);
        } else {
          BenchmarkRepository.instance.saveDataResult(
            _cfg.configKey,
            'scenarioB',
            metric,
          );
        }
      }
    } catch (e) {
      if (_isAlive(runId) && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Lỗi tải thêm dữ liệu: $e')),
        );
      }
    } finally {
      if (_isAlive(runId)) {
        setState(() => _isLoadingMore = false);
      }
    }
  }

  String? _readValidCache(SharedPreferences prefs) {
    final cached = prefs.getString(_cacheKey());
    final cachedTs = prefs.getInt(_cacheTsKey());
    if (cached == null || cachedTs == null) return null;

    final ageMs = DateTime.now().millisecondsSinceEpoch - cachedTs;
    if (ageMs >= kCacheTtl.inMilliseconds) {
      return null; // Hết hạn TTL
    }
    return cached;
  }

  Future<void> _writeCache(SharedPreferences prefs, String body) async {
    await prefs.setString(_cacheKey(), body);
    await prefs.setInt(_cacheTsKey(), DateTime.now().millisecondsSinceEpoch);
  }

  DataBenchmarkMetric _buildCurrentMetric(int trialIndex) {
    return DataBenchmarkMetric(
      trialIndex: trialIndex,
      firstContentTimeMs: _firstContentTimeMs,
      fullDatasetTimeMs: _fullDatasetTimeMs,
      initialNetworkBytes: _initialNetworkBytes,
      totalNetworkBytes: _totalNetworkBytes,
      totalRequests: _networkMonitor.totalRequests,
      jsonParseTimeMs: _totalParseTimeMs,
      cacheStatus: _isFromCache ? 'From Cache' : 'From Network',
      worstFrameMs: _frameMonitor.worstFrameMs,
      jankPercent: _frameMonitor.jankPercentage,
    );
  }

  void _showTimelineBottomSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.65,
          maxChildSize: 0.9,
          minChildSize: 0.4,
          expand: false,
          builder: (_, scrollController) {
            return Padding(
              padding: const EdgeInsets.all(16),
              child: ListView(
                controller: scrollController,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.grey.shade400,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Trục thời gian yêu cầu mạng (Network Timeline)',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Quan sát chi tiết từng HTTP Request diễn ra trong phiên đo:',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                  ),
                  const SizedBox(height: 12),
                  NetworkTimelineWidget(
                    records: _networkMonitor.records,
                    totalSessionMs:
                        _fullDatasetTimeMs ?? _sessionTimer.elapsedMilliseconds,
                  ),
                  const SizedBox(height: 16),
                  FrameMetricsCard(monitor: _frameMonitor),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isBaseline = _cfg.isBaseline;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          isBaseline
              ? '1A. Data Lab (Baseline)'
              : (_cfg.isOptimized
                  ? '1B. Data Lab (Optimized)'
                  : '1. Data Lab (Custom)'),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.table_chart),
            tooltip: 'Xem Bảng so sánh đối chiếu',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ComparisonScreen()),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.timeline),
            tooltip: 'Xem Network Timeline & Frame Timing',
            onPressed: () => _showTimelineBottomSheet(context),
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Tải lại từ đầu (COLD)',
            onPressed: _isRunning
                ? null
                : () => _startBenchmark(isCold: true, trialCount: 1),
          ),
        ],
      ),
      body: Column(
        children: [
          // 1. Selector quy mô dữ liệu: 150 items vs 5.000 items
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            color: theme.colorScheme.surfaceContainerHighest.withValues(
              alpha: 0.4,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: SegmentedButton<int>(
                        style: SegmentedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                        ),
                        segments: const [
                          ButtonSegment(
                            value: kTotalRecords,
                            label: Text(
                              '150 items (A/B)',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          ButtonSegment(
                            value: kHeavyRecords,
                            label: Text(
                              '5.000 items (C - 1MB)',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                        selected: {_datasetTarget},
                        onSelectionChanged: (val) {
                          if (_isRunning) return;
                          setState(() => _datasetTarget = val.first);
                          _startBenchmark(isCold: true, trialCount: 1);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),

                // 2. Điều khiển nhanh: Preset + COLD / WARM / Chạy 5 lần
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ChoiceChip(
                      label: const Text(
                        'BASELINE',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 11,
                        ),
                      ),
                      selected: _cfg.isBaseline,
                      onSelected: _isRunning
                          ? null
                          : (_) => _applyConfig(DataConfig.baseline),
                    ),
                    ChoiceChip(
                      label: const Text(
                        'OPTIMIZED',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 11,
                        ),
                      ),
                      selected: _cfg.isOptimized,
                      onSelected: _isRunning
                          ? null
                          : (_) => _applyConfig(DataConfig.optimized),
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.ac_unit, size: 14),
                      label: const Text('COLD', style: TextStyle(fontSize: 11)),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: _isRunning
                          ? null
                          : () => _startBenchmark(isCold: true, trialCount: 1),
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.local_fire_department, size: 14),
                      label: const Text('WARM', style: TextStyle(fontSize: 11)),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: _isRunning
                          ? null
                          : () => _startBenchmark(isCold: false, trialCount: 1),
                    ),
                    FilledButton.icon(
                      icon: const Icon(Icons.repeat, size: 14),
                      label: const Text(
                        'Chạy 5 Lần',
                        style: TextStyle(fontSize: 11),
                      ),
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: _isRunning
                          ? null
                          : () => _startBenchmark(isCold: true, trialCount: 5),
                    ),
                  ],
                ),
                const SizedBox(height: 6),

                // 3. Bóc tách kỹ thuật độc lập (Ablation FilterChips)
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    FilterChip(
                      label: const Text(
                        'Phân trang (20/trang)',
                        style: TextStyle(fontSize: 11),
                      ),
                      visualDensity: VisualDensity.compact,
                      selected: _cfg.paginate,
                      onSelected: _isRunning
                          ? null
                          : (v) => _applyConfig(_cfg.copyWith(paginate: v)),
                    ),
                    FilterChip(
                      label: const Text(
                        'Cache cục bộ (TTL 2p)',
                        style: TextStyle(fontSize: 11),
                      ),
                      visualDensity: VisualDensity.compact,
                      selected: _cfg.cache,
                      onSelected: _isRunning
                          ? null
                          : (v) => _applyConfig(_cfg.copyWith(cache: v)),
                    ),
                    FilterChip(
                      label: const Text(
                        'Isolate compute()',
                        style: TextStyle(fontSize: 11),
                      ),
                      visualDensity: VisualDensity.compact,
                      selected: _cfg.isolate,
                      onSelected: _isRunning
                          ? null
                          : (v) => _applyConfig(_cfg.copyWith(isolate: v)),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // 4. Thanh chỉ số đo đạc nổi bật
          _buildMetricsBar(theme),

          // 5. Khu vực hiển thị dữ liệu thực tế
          Expanded(child: _buildMainContent()),
        ],
      ),
    );
  }

  Widget _buildMetricsBar(ThemeData theme) {
    final isBaseline = _cfg.isBaseline;
    final summary = _latestMedianSummary;
    final displayFirstMs = summary?.firstContentTimeMs ?? _firstContentTimeMs;
    final displayNetBytes = summary?.totalNetworkBytes ?? _totalNetworkBytes;
    final displayWorstFrame = summary?.worstFrameMs ?? _frameMonitor.worstFrameMs;
    final displayParseMs = summary?.jsonParseTimeMs ?? _totalParseTimeMs;

    final firstMsStr = displayFirstMs == null ? '...' : '$displayFirstMs ms';
    final netKb = (displayNetBytes / 1024.0).toStringAsFixed(1);
    final count = _photos.length;
    final totalPages = (_datasetTarget / kPageSize).ceil();
    final jankBudget = _frameMonitor.jankThresholdMs;

    String subtitleNote;
    if (_isRunning && _isLoadingInitial) {
      subtitleNote = !_cfg.paginate
          ? '⏳ Đang gửi $_datasetTarget requests riêng biệt ($_completedRequests/$_datasetTarget)...'
          : '⚡ Đang tải trang 1 ($kPageSize items trong 1 request duy nhất)...';
    } else if (_isFromCache) {
      subtitleNote =
          '🚀 Hiển thị từ CACHE đĩa (0 HTTP request, 0.0 KB mạng — TTL ${kCacheTtl.inMinutes} phút)';
    } else if (!_cfg.paginate) {
      subtitleNote =
          '📦 Baseline: Đã gửi $_datasetTarget requests riêng lẻ (${_networkMonitor.totalRequests} reqs, $netKb KB, parse ${displayParseMs}ms).';
    } else {
      subtitleNote = _hasMore
          ? '👇 Cuộn xuống để tải thêm (Trang $_page/$totalPages) — $_statusMessage'
          : '✅ Đã tải đủ $_datasetTarget bản ghi qua $totalPages trang — $_statusMessage';
    }

    return Container(
      width: double.infinity,
      color: isBaseline ? const Color(0xFFFFF3E0) : const Color(0xFFE0F2F1),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Dòng 1: Tiêu đề phiên bản & Badge
          Row(
            children: [
              if (_isRunning)
                const Padding(
                  padding: EdgeInsets.only(right: 6),
                  child: SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              Expanded(
                child: Text(
                  _statusMessage,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 12.5,
                    color: isBaseline
                        ? Colors.deepOrange.shade900
                        : Colors.teal.shade900,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: isBaseline
                      ? Colors.deepOrange
                      : (_cfg.isOptimized ? Colors.teal : Colors.indigo),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  _cfg.displayLabel,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Dòng 2: 3 Hộp số liệu
          Row(
            children: [
              Expanded(
                child: _metricBox(
                  label: 'First Content',
                  value: firstMsStr,
                  borderColor: isBaseline
                      ? Colors.orange.shade300
                      : Colors.teal.shade300,
                  valueColor: isBaseline
                      ? Colors.deepOrange.shade800
                      : Colors.teal.shade800,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _metricBox(
                  label: 'Mạng & Bản ghi',
                  value: '$netKb KB | $count/$_datasetTarget',
                  borderColor: isBaseline
                      ? Colors.orange.shade300
                      : Colors.teal.shade300,
                  valueColor: Colors.black87,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _metricBox(
                  label: 'Worst Frame',
                  value: '${displayWorstFrame.toStringAsFixed(1)} ms',
                  borderColor: displayWorstFrame > jankBudget
                      ? Colors.red.shade400
                      : Colors.green.shade400,
                  valueColor: displayWorstFrame > jankBudget
                      ? Colors.red.shade800
                      : Colors.green.shade800,
                  monospace: true,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Dòng 3: Ghi chú trạng thái
          Text(
            subtitleNote,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: isBaseline ? Colors.brown.shade900 : Colors.teal.shade900,
            ),
          ),
          const SizedBox(height: 6),

          // Dòng 4: Vạch theo dõi sức khỏe UI Isolate
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: !_cfg.isolate
                  ? (displayWorstFrame > jankBudget * 2
                      ? Colors.red.shade50
                      : Colors.amber.shade100)
                  : Colors.teal.shade50,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: !_cfg.isolate
                    ? (displayWorstFrame > jankBudget * 2
                        ? Colors.red.shade400
                        : Colors.amber.shade500)
                    : Colors.teal.shade400,
                width: 1.2,
              ),
            ),
            child: Row(
              children: [
                RotationTransition(
                  turns: _pulseController,
                  child: Icon(
                    Icons.sync,
                    size: 18,
                    color: !_cfg.isolate
                        ? (displayWorstFrame > jankBudget * 2
                            ? Colors.red.shade900
                            : Colors.brown.shade900)
                        : Colors.teal.shade900,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    !_cfg.isolate
                        ? (displayWorstFrame > jankBudget * 2
                            ? '⛔ UI Thread bị khựng (Worst Frame: ${displayWorstFrame.toStringAsFixed(1)}ms, Parse: ${displayParseMs}ms)!'
                            : 'UI Isolate: Luồng chính parse JSON (${displayParseMs}ms)')
                        : (_usedBackgroundIsolate
                            ? 'compute() Isolate (${displayParseMs}ms ngầm, không chặn luồng UI)'
                            : 'Smart Isolate: Payload < 50KB -> parse trực tiếp (${displayParseMs}ms, tránh phí spawn Isolate)'),
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                      color: !_cfg.isolate
                          ? (displayWorstFrame > jankBudget * 2
                              ? Colors.red.shade900
                              : Colors.brown.shade900)
                          : Colors.teal.shade900,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _metricBox({
    required String label,
    required String value,
    required Color borderColor,
    required Color valueColor,
    bool monospace = false,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 10,
              color: Colors.black54,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              fontFamily: monospace ? 'monospace' : null,
              color: valueColor,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMainContent() {
    final isEager = !_cfg.paginate;
    final totalPages = (_datasetTarget / kPageSize).ceil();

    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, size: 40, color: Colors.red),
              const SizedBox(height: 8),
              Text('Lỗi: $_errorMessage', textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => _startBenchmark(isCold: true, trialCount: 1),
                child: const Text('Thử lại'),
              ),
            ],
          ),
        ),
      );
    }

    if (_isLoadingInitial) {
      if (isEager) {
        final progressRatio =
            (_completedRequests / _datasetTarget).clamp(0.0, 1.0);
        final progressPercent = (progressRatio * 100).toStringAsFixed(0);
        return Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(),
                const SizedBox(height: 16),
                Text(
                  _completedRequests > 0
                      ? 'Đang gửi đồng thời $_datasetTarget requests riêng biệt...\n(Đã hoàn tất: $_completedRequests/$_datasetTarget - $progressPercent%)'
                      : 'Đang gửi đồng thời $_datasetTarget requests riêng biệt đến server...\n(Giao diện chờ tải & parse xong toàn bộ mới hiển thị)',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: SizedBox(
                    width: 220,
                    height: 6,
                    child: LinearProgressIndicator(
                      value: _completedRequests > 0 ? progressRatio : null,
                      backgroundColor: Colors.grey.shade300,
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        Colors.deepOrange,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      }
      return const _SkeletonListView();
    }

    if (isEager) {
      return SingleChildScrollView(
        controller: _scrollController,
        child: Column(
          children: [
            for (int i = 0; i < _photos.length; i++)
              _buildPhotoCard(_photos[i], index: i),
          ],
        ),
      );
    }

    return ListView.builder(
      controller: _scrollController,
      itemCount: _photos.length + (_hasMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index >= _photos.length) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    'Đang tải thêm trang ${_page + 1}/$totalPages...',
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ],
              ),
            ),
          );
        }

        return _buildPhotoCard(_photos[index], index: index);
      },
    );
  }

  Widget _buildPhotoCard(Photo photo, {required int index}) {
    final isBaseline = _cfg.isBaseline;
    final pageNum = ((index / kPageSize).floor()) + 1;
    final totalPages = (_datasetTarget / kPageSize).ceil();
    final itemNum = index + 1;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: isBaseline ? Colors.amber.shade300 : Colors.teal.shade200,
          width: 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: isBaseline ? Colors.amber.shade100 : Colors.teal.shade50,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: isBaseline
                      ? Colors.amber.shade400
                      : Colors.teal.shade300,
                ),
              ),
              child: Center(
                child: Text(
                  '#${photo.id}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: isBaseline
                        ? Colors.brown.shade900
                        : Colors.teal.shade900,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    photo.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: !_cfg.paginate
                              ? Colors.orange.shade50
                              : Colors.green.shade50,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          !_cfg.paginate
                              ? 'Req #$itemNum'
                              : 'Trang $pageNum/$totalPages',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: !_cfg.paginate
                                ? Colors.deepOrange.shade800
                                : Colors.green.shade800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        _cfg.isolate
                            ? 'Isolate nền | Item #$itemNum'
                            : 'UI Thread | Item #$itemNum',
                        style: TextStyle(
                          fontSize: 11,
                          color: Colors.grey.shade600,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                isBaseline
                    ? Icons.cloud_download_outlined
                    : Icons.check_circle_outline,
                size: 20,
                color: isBaseline ? Colors.deepOrange : Colors.teal,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Skeleton loading placeholder khi đang chờ tải dữ liệu (Optimized)
class _SkeletonListView extends StatelessWidget {
  const _SkeletonListView();

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      physics: const NeverScrollableScrollPhysics(),
      itemCount: 8,
      itemBuilder: (_, index) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Container(
          height: 64,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Colors.grey.shade100,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.grey.shade200),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      height: 12,
                      width: double.infinity,
                      color: Colors.grey.shade300,
                    ),
                    const SizedBox(height: 8),
                    Container(
                      height: 10,
                      width: 120,
                      color: Colors.grey.shade200,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
