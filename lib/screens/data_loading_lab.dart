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

const String kApi = 'https://jsonplaceholder.typicode.com';
const int kTotalRecords = 150; // Tập 150 bản ghi đồng nhất
const int kPageSize = 20; // 20 bản ghi/trang cho bản Optimized
const Duration kCacheTtl = Duration(minutes: 2);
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
  int _datasetTarget = 150; // 150 (chuẩn) hoặc 5000 (toàn bộ API)
  int _page = 1;
  bool _isLoadingInitial = false;
  bool _isLoadingMore = false;
  bool _hasMore = true;
  bool _isFromCache = false;
  String? _errorMessage;

  int? _firstContentTimeMs;
  int? _fullDatasetTimeMs;
  int _totalNetworkBytes = 0;
  int _totalParseTimeMs = 0;
  int _completedRequests = 0;

  int _runId = 0;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    )..repeat();
    _scrollController.addListener(_onScroll);
    // Mở màn hình: Giữ nguyên Cache (isCold: false) để mở lần 2 hiển thị tức thì 0ms
    _startSession(isCold: false);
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

  void _onScroll() {
    if (!_cfg.paginate || !_scrollController.hasClients || !_hasMore) return;
    if (_isLoadingInitial || _isLoadingMore) return;

    // Khi cuộn gần đến cuối danh sách (cách đáy 350px), tự động tải trang kế tiếp
    final position = _scrollController.position;
    if (position.pixels > position.maxScrollExtent - 350) {
      _fetchNextPage();
    }
  }

  Future<void> _startSession({required bool isCold}) async {
    final runId = ++_runId;

    if (isCold) {
      await AppCacheManager.clearCold();
    } else {
      AppCacheManager.clearWarm();
    }

    if (!_isAlive(runId)) return;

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
      _totalNetworkBytes = 0;
      _totalParseTimeMs = 0;
      _completedRequests = 0;
    });

    _sessionTimer.reset();
    _sessionTimer.start();

    if (!_cfg.paginate) {
      // ======================================================================
      // BẢN BASELINE (CHƯA TỐI ƯU):
      // - Gửi đồng thời toàn bộ 150 (hoặc 5.000) requests riêng biệt
      // - Parse JSON từng bản ghi ngay trên UI Isolate (chặn luồng giao diện)
      // - Dựng toàn bộ danh sách bằng Column trong SingleChildScrollView
      // ======================================================================
      await _loadBaseline(runId);
    } else {
      // ======================================================================
      // BẢN OPTIMIZED (ĐÃ TỐI ƯU):
      // - Kiểm tra cache trước (hiển thị tức thì nếu có)
      // - Chỉ tải trang đầu 20 bản ghi trong 1 request duy nhất
      // - Parse JSON trong background isolate qua compute()
      // - Lướt tới đâu thì tự động tải trang kế tiếp tới đó (On-demand)
      // ======================================================================
      await _loadOptimizedFirstPage(runId);
    }
  }

  Future<void> _loadBaseline(int runId) async {
    try {
      final totalToFetch = _datasetTarget; // 150 hoặc 5000 requests
      final List<Photo> loadedPhotos = [];
      int completed = 0;
      int totalBytes = 0;
      int parseTimeMs = 0;

      // Với 150 bản ghi: Gửi toàn bộ 150 requests riêng biệt cùng 1 lúc (Future.wait)
      // Với 5000 bản ghi: Gửi theo pool 100 concurrent connections để tránh chạm giới hạn socket HĐH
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

            // Parse JSON trực tiếp trên Main Thread (UI Isolate) -> Tác vụ nặng chặn UI
            final sw = Stopwatch()..start();
            final jsonMap = jsonDecode(response.body) as Map<String, dynamic>;
            final photo = Photo.fromJson(jsonMap);
            sw.stop();
            parseTimeMs += sw.elapsedMilliseconds;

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
            _totalNetworkBytes = totalBytes;
            _totalParseTimeMs = parseTimeMs;
          });
        }
      }

      if (!_isAlive(runId)) return;

      setState(() {
        _photos.clear();
        // Render danh sách trong Column eager
        // Nếu 5000 bản ghi, hiển thị 200 item trong Column để tránh crash tràn RAM (OOM) của Flutter widget tree
        _photos.addAll(
          loadedPhotos.take(_datasetTarget == 5000 ? 200 : _datasetTarget),
        );
        _hasMore = false;
        _isLoadingInitial = false;
      });

      // Đo thời điểm toàn bộ dữ liệu xuất hiện trên màn hình
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_isAlive(runId)) {
          setState(() {
            _firstContentTimeMs = _sessionTimer.elapsedMilliseconds;
            _fullDatasetTimeMs = _firstContentTimeMs;
          });
          _saveBenchmarkResult(runId);
        }
      });
    } catch (e) {
      if (_isAlive(runId)) {
        setState(() {
          _errorMessage = '$e';
          _isLoadingInitial = false;
        });
      }
    }
  }

  Future<void> _loadOptimizedFirstPage(int runId) async {
    try {
      final SharedPreferences? prefs = _cfg.cache
          ? await SharedPreferences.getInstance()
          : null;
      const cacheKey = 'page1_cache_v2';

      // 1. Kiểm tra Cache SharedPreferences (hiển thị tức thì)
      if (_cfg.cache && prefs != null) {
        final cached = prefs.getString(cacheKey);
        if (cached != null) {
          final items = _cfg.isolate
              ? await compute(parsePhotos, cached)
              : parsePhotos(cached);

          if (!_isAlive(runId)) return;

          setState(() {
            _photos.addAll(items);
            _isFromCache = true;
            _isLoadingInitial = false;
          });

          _markFirstContentRendered(runId);
        }
      }

      // 2. Tải trang 1 (20 bản ghi) từ API
      final uri = Uri.parse('$kApi/photos?_page=1&_limit=$kPageSize');
      final response = await _networkMonitor.get(uri);

      if (!_isAlive(runId)) return;
      if (response.statusCode != 200) {
        throw Exception('HTTP Error ${response.statusCode}');
      }

      _totalNetworkBytes += response.bodyBytes.length;

      // Lưu cache trang 1
      if (_cfg.cache && prefs != null) {
        await prefs.setString(cacheKey, response.body);
      }

      // Parse JSON trên Isolate nền qua compute()
      final sw = Stopwatch()..start();
      final items = _cfg.isolate
          ? await compute(parsePhotos, response.body)
          : parsePhotos(response.body);
      sw.stop();
      _totalParseTimeMs += sw.elapsedMilliseconds;

      if (!_isAlive(runId)) return;

      setState(() {
        _photos.clear();
        _photos.addAll(items);
        _page = 1;
        _hasMore = _photos.length < _datasetTarget;
        _isFromCache = false;
        _isLoadingInitial = false;
      });

      _markFirstContentRendered(runId);
    } catch (e) {
      if (_isAlive(runId)) {
        setState(() {
          _errorMessage = '$e';
          _isLoadingInitial = false;
        });
      }
    }
  }

  /// Tải trang kế tiếp khi người dùng cuộn đến gần cuối danh sách
  Future<void> _fetchNextPage() async {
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

      // Parse JSON qua compute() isolate
      final sw = Stopwatch()..start();
      final items = _cfg.isolate
          ? await compute(parsePhotos, response.body)
          : parsePhotos(response.body);
      sw.stop();
      _totalParseTimeMs += sw.elapsedMilliseconds;

      if (!_isAlive(runId)) return;

      setState(() {
        _photos.addAll(items);
        _page = nextPage;
        _hasMore = _photos.length < _datasetTarget;
      });

      // Nếu đã tải đủ toàn bộ tập dữ liệu mục tiêu
      if (_photos.length >= _datasetTarget) {
        _fullDatasetTimeMs = _sessionTimer.elapsedMilliseconds;
        _saveBenchmarkResult(runId);
      }
    } catch (e) {
      if (_isAlive(runId) && mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Lỗi tải thêm dữ liệu: $e')));
      }
    } finally {
      if (_isAlive(runId)) {
        setState(() => _isLoadingMore = false);
      }
    }
  }

  void _markFirstContentRendered(int runId) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_isAlive(runId) && _firstContentTimeMs == null) {
        setState(() {
          _firstContentTimeMs = _sessionTimer.elapsedMilliseconds;
        });
        _saveBenchmarkResult(runId);
      }
    });
  }

  void _saveBenchmarkResult(int runId) {
    final metric = DataBenchmarkMetric(
      trialIndex: 1,
      firstContentTimeMs: _firstContentTimeMs,
      fullDatasetTimeMs: _fullDatasetTimeMs,
      initialNetworkBytes: _cfg.paginate
          ? (_totalNetworkBytes ~/ _page)
          : _totalNetworkBytes,
      totalNetworkBytes: _totalNetworkBytes,
      totalRequests: _networkMonitor.totalRequests,
      jsonParseTimeMs: _totalParseTimeMs,
      cacheStatus: _isFromCache ? 'From Cache' : 'From Network',
      worstFrameMs: _frameMonitor.worstFrameMs,
      jankPercent: _frameMonitor.jankPercentage,
    );

    final configKey = !_cfg.paginate ? 'baseline' : 'optimized';
    if (_datasetTarget == 5000) {
      // Kịch bản C: Đo lường quy mô lớn 5.000 bản ghi (~1 MB JSON)
      BenchmarkRepository.instance.saveDataResult(
        configKey,
        'scenarioC',
        metric,
      );
    } else {
      if (!_cfg.paginate) {
        // Baseline: 1 request gom là First Content (scenarioA) và cũng là Full Dataset (scenarioB)
        BenchmarkRepository.instance.saveDataResult(
          configKey,
          'scenarioA',
          metric,
        );
        BenchmarkRepository.instance.saveDataResult(
          configKey,
          'scenarioB',
          metric,
        );
      } else {
        // Optimized: Trang 1 chốt First Content cho scenarioA
        BenchmarkRepository.instance.saveDataResult(
          configKey,
          'scenarioA',
          metric,
        );
        // Khi lướt tải đủ 150 bản ghi thì lưu Full Dataset cho scenarioB
        if (_photos.length >= _datasetTarget) {
          BenchmarkRepository.instance.saveDataResult(
            configKey,
            'scenarioB',
            metric,
          );
        }
      }
    }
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
          initialChildSize: 0.6,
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
                    'Quan sát chi tiết từng HTTP Request diễn ra khi bạn lướt danh sách:',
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
    final isBaseline = !_cfg.paginate;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          isBaseline
              ? '1A. Chưa tối ưu (Baseline)'
              : '1B. Đã tối ưu (Optimized)',
        ),
        actions: [
          // Nút mở bảng Network Timeline
          IconButton(
            icon: const Icon(Icons.timeline),
            tooltip: 'Xem Network Timeline',
            onPressed: () => _showTimelineBottomSheet(context),
          ),
          // Nút chuyển nhanh giữa 2 phiên bản
          IconButton(
            icon: Icon(isBaseline ? Icons.bolt : Icons.history),
            tooltip: isBaseline ? 'Đổi sang Đã tối ưu' : 'Đổi sang Chưa tối ưu',
            onPressed: () {
              setState(() {
                _cfg = isBaseline ? DataConfig.optimized : DataConfig.baseline;
              });
              _startSession(isCold: true);
            },
          ),
          // Nút chạy lại
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Tải lại từ đầu (COLD)',
            onPressed: () => _startSession(isCold: true),
          ),
        ],
      ),
      body: Column(
        children: [
          // Selector quy mô dữ liệu: 150 items vs 5.000 items
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            color: theme.colorScheme.surfaceContainerHighest.withValues(
              alpha: 0.4,
            ),
            child: Row(
              children: [
                Expanded(
                  child: SegmentedButton<int>(
                    style: SegmentedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                    ),
                    segments: const [
                      ButtonSegment(
                        value: 150,
                        label: Text(
                          '150 items (A/B)',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      ButtonSegment(
                        value: 5000,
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
                      setState(() => _datasetTarget = val.first);
                      _startSession(isCold: true);
                    },
                  ),
                ),
              ],
            ),
          ),

          // ==================================================================
          // THANH CHỈ SỐ ĐO ĐẠC NỔI BẬT (METRICS BAR)
          // ==================================================================
          _buildMetricsBar(theme, isBaseline),

          // ==================================================================
          // KHU VỰC HIỂN THỊ DỮ LIỆU THỰC TẾ
          // ==================================================================
          Expanded(child: _buildMainContent(isBaseline)),
        ],
      ),
    );
  }

  Widget _buildMetricsBar(ThemeData theme, bool isBaseline) {
    final firstMs = _firstContentTimeMs == null
        ? '...'
        : '$_firstContentTimeMs ms';
    final netKb = (_totalNetworkBytes / 1024.0).toStringAsFixed(1);
    final count = _photos.length;
    final totalPages = (_datasetTarget / kPageSize).ceil();

    String subtitleNote;
    if (_isLoadingInitial) {
      subtitleNote = isBaseline
          ? '⏳ Đang bắn đồng thời $_datasetTarget requests riêng biệt đến server ($_completedRequests/$_datasetTarget)...'
          : '⚡ Đang tải trang 1 (20 items trong 1 request duy nhất)...';
    } else if (_isFromCache) {
      subtitleNote =
          '🚀 Đang hiển thị từ CACHE đĩa (phản hồi tức thì 0ms, 0 request)';
    } else if (isBaseline) {
      subtitleNote = _datasetTarget == 5000
          ? '🔥 Đã gửi đủ 5.000 requests riêng biệt! Luồng chính parse hết ${_totalParseTimeMs}ms!'
          : '📦 Đã gửi đủ 150 requests riêng biệt cùng lúc (${_networkMonitor.totalRequests} requests)!';
    } else {
      subtitleNote = _hasMore
          ? '👇 Cuộn xuống dưới để tải thêm (Trang $_page/$totalPages)...'
          : '✅ Đã tải đủ toàn bộ $_datasetTarget bản ghi qua $totalPages trang!';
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
              Expanded(
                child: Text(
                  isBaseline
                      ? '1A. BẢN CHƯA TỐI ƯU (BASELINE)'
                      : '1B. BẢN ĐÃ TỐI ƯU (OPTIMIZED)',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: isBaseline
                        ? Colors.deepOrange.shade900
                        : Colors.teal.shade900,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: isBaseline ? Colors.deepOrange : Colors.teal,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  isBaseline ? 'BASELINE' : 'OPTIMIZED',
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

          // Dòng 2: 3 Hộp số liệu to, rõ ràng, tương phản cao, tự co dãn (Flex) - Không bao giờ tràn viền
          Row(
            children: [
              // Hộp 1: First Content
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    vertical: 6,
                    horizontal: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: isBaseline
                          ? Colors.orange.shade300
                          : Colors.teal.shade300,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'First Content',
                        style: TextStyle(
                          fontSize: 10,
                          color: Colors.black54,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        firstMs,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: isBaseline
                              ? Colors.deepOrange.shade800
                              : Colors.teal.shade800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),

              // Hộp 2: Dữ liệu mạng & Số lượng
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    vertical: 6,
                    horizontal: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: isBaseline
                          ? Colors.orange.shade300
                          : Colors.teal.shade300,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Mạng & Bản ghi',
                        style: TextStyle(
                          fontSize: 10,
                          color: Colors.black54,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$netKb KB | $count/$_datasetTarget',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                          color: Colors.black87,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),

              // Hộp 3: Worst Frame
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    vertical: 6,
                    horizontal: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: _frameMonitor.worstFrameMs > 16.7
                          ? Colors.red.shade400
                          : Colors.green.shade400,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Worst Frame',
                        style: TextStyle(
                          fontSize: 10,
                          color: Colors.black54,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${_frameMonitor.worstFrameMs.toStringAsFixed(1)} ms',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          fontFamily: 'monospace',
                          color: _frameMonitor.worstFrameMs > 16.7
                              ? Colors.red.shade800
                              : Colors.green.shade800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Dòng 3: Ghi chú trạng thái rõ nét, dễ nhìn
          Text(
            subtitleNote,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: isBaseline ? Colors.brown.shade900 : Colors.teal.shade900,
            ),
          ),
          const SizedBox(height: 6),

          // Dòng 4: Vạch theo dõi sức khỏe luồng chính (UI Responsiveness Monitor)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: isBaseline
                  ? (_totalParseTimeMs > 40
                        ? Colors.red.shade50
                        : Colors.amber.shade100)
                  : Colors.teal.shade50,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: isBaseline
                    ? (_totalParseTimeMs > 40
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
                    color: isBaseline
                        ? (_totalParseTimeMs > 40
                              ? Colors.red.shade900
                              : Colors.brown.shade900)
                        : Colors.teal.shade900,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isBaseline
                        ? (_totalParseTimeMs > 40
                              ? '⛔ LUỒNG CHÍNH BỊ ĐƠ ${_totalParseTimeMs}ms (Con quay bị khựng khi parse)!'
                              : 'UI Isolate: Luồng chính parse JSON (${_totalParseTimeMs}ms)')
                        : 'compute() Isolate (${_totalParseTimeMs}ms ngầm, UI không đơ)',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                      color: isBaseline
                          ? (_totalParseTimeMs > 40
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

  Widget _buildMainContent(bool isBaseline) {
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
                onPressed: () => _startSession(isCold: true),
                child: const Text('Thử lại'),
              ),
            ],
          ),
        ),
      );
    }

    // Khi đang tải ban đầu
    if (_isLoadingInitial) {
      if (isBaseline) {
        // Baseline: Chờ toàn bộ items với spinner và bộ đếm tiến độ
        final progressRatio = (_completedRequests / _datasetTarget).clamp(
          0.0,
          1.0,
        );
        final progressPercent = (progressRatio * 100).toStringAsFixed(0);

        return Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(),
                const SizedBox(height: 18),
                Text(
                  _completedRequests > 0
                      ? 'Đang gửi đồng thời $_datasetTarget requests riêng biệt...\n(Đã hoàn tất: $_completedRequests/$_datasetTarget requests - $progressPercent%)'
                      : 'Đang gửi đồng thời $_datasetTarget requests riêng biệt đến server...\n(Giao diện phải chờ toàn bộ requests tải và parse xong mới hiển thị)',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 13,
                    color: Colors.black87,
                    fontWeight: FontWeight.w600,
                    height: 1.4,
                  ),
                ),
                if (_datasetTarget > 150) ...[
                  const SizedBox(height: 14),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: SizedBox(
                      width: 220,
                      height: 6,
                      child: LinearProgressIndicator(
                        value: progressRatio,
                        backgroundColor: Colors.grey.shade300,
                        valueColor: const AlwaysStoppedAnimation<Color>(
                          Colors.deepOrange,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      } else {
        // Optimized: Skeleton Loading mượt mà
        return const _SkeletonListView();
      }
    }

    if (isBaseline) {
      // BASELINE: Dựng tất cả widget trong Column + SingleChildScrollView
      return SingleChildScrollView(
        controller: _scrollController,
        child: Column(
          children: [
            for (int i = 0; i < _photos.length; i++)
              _buildPhotoCard(_photos[i], index: i, isBaseline: true),
          ],
        ),
      );
    } else {
      // OPTIMIZED: ListView.builder - Lướt tới đâu hiển thị và tải tới đó
      return ListView.builder(
        controller: _scrollController,
        itemCount: _photos.length + (_hasMore ? 1 : 0),
        itemBuilder: (context, index) {
          if (index >= _photos.length) {
            // Footer báo hiệu đang tải thêm trang tiếp theo khi cuộn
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
                      'Đang tải thêm trang ${_page + 1}/8...',
                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                  ],
                ),
              ),
            );
          }

          return _buildPhotoCard(
            _photos[index],
            index: index,
            isBaseline: false,
          );
        },
      );
    }
  }

  Widget _buildPhotoCard(
    Photo photo, {
    required int index,
    required bool isBaseline,
  }) {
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
            // Cột số thứ tự & Icon dữ liệu (Render tức thì, không phụ thuộc mạng ảnh)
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
            // Cột nội dung text JSON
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
                          color: isBaseline
                              ? Colors.orange.shade50
                              : Colors.green.shade50,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          isBaseline
                              ? 'Req #$itemNum'
                              : 'Trang $pageNum/$totalPages',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: isBaseline
                                ? Colors.deepOrange.shade800
                                : Colors.green.shade800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        isBaseline
                            ? 'UI Thread | Item #$itemNum'
                            : 'Isolate nền | Item #$itemNum',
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
            // Icon trạng thái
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
