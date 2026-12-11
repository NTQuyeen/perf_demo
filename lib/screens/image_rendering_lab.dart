import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../models/benchmark_result.dart';
import '../models/photo.dart';
import '../services/cache_manager.dart';
import '../services/memory_monitor.dart';
import '../services/perf_monitor.dart';
import '../widgets/metrics_cards.dart';
import '../widgets/tracked_image.dart';
import 'comparison_screen.dart';

const int kTotalImages = 100; // Tập 100 ảnh chuẩn hóa cho cả Baseline và Optimized
const double kImageRowHeight = 112.0;
const double kImageSize = 96.0;

enum ImageWorkload {
  viewport('Chế độ 1: Viewport Workload (Ảnh ban đầu)'),
  fullDataset('Chế độ 2: Full Dataset Workload (Cuộn 100 ảnh)');

  final String label;
  const ImageWorkload(this.label);
}

class ImageConfig {
  final bool thumb;
  final bool limitDecode;
  final bool diskCache;
  final bool lazy;

  const ImageConfig({
    required this.thumb,
    required this.limitDecode,
    required this.diskCache,
    required this.lazy,
  });

  static const baseline = ImageConfig(
    thumb: false,
    limitDecode: false,
    diskCache: false,
    lazy: false, // Eager rendering cho baseline (Column)
  );

  static const optimized = ImageConfig(
    thumb: true,
    limitDecode: true,
    diskCache: true,
    lazy: true, // Lazy rendering (ListView.builder)
  );

  ImageConfig copyWith({
    bool? thumb,
    bool? limitDecode,
    bool? diskCache,
    bool? lazy,
  }) {
    return ImageConfig(
      thumb: thumb ?? this.thumb,
      limitDecode: limitDecode ?? this.limitDecode,
      diskCache: diskCache ?? this.diskCache,
      lazy: lazy ?? this.lazy,
    );
  }
}

class ImageRenderingLabScreen extends StatefulWidget {
  final String title;
  final ImageConfig initialConfig;

  const ImageRenderingLabScreen({
    super.key,
    required this.title,
    required this.initialConfig,
  });

  @override
  State<ImageRenderingLabScreen> createState() =>
      _ImageRenderingLabScreenState();
}

class _ImageRenderingLabScreenState extends State<ImageRenderingLabScreen>
    with SingleTickerProviderStateMixin {
  final ScrollController _scrollController = ScrollController();
  final FrameTimingMonitor _frameMonitor = FrameTimingMonitor();
  final Stopwatch _sessionTimer = Stopwatch();

  late TabController _tabController;
  late ImageConfig _cfg = widget.initialConfig;
  ImageWorkload _workload = ImageWorkload.viewport;

  // Danh sách ảnh tải động từ Server API (https://jsonplaceholder.typicode.com/photos)
  List<Photo> _photos = [];
  bool _isLoadingServerPhotos = true;

  final Set<int> _requestedIds = {};
  final Set<int> _loadedIds = {};
  final Set<int> _failedIds = {};
  int _networkBytes = 0;
  int _decodedBytes = 0;

  int? _firstImageTimeMs;
  int? _fullWorkloadTimeMs;

  int _runId = 0;
  int _renderKey = 0;
  bool _isRunning = false;
  bool _lastRunIsCold = true;
  String _statusMessage = 'Sẵn sàng';

  final List<ImageBenchmarkMetric> _trialResults = [];
  ImageBenchmarkMetric? _currentOrMedianResult;

  @override
  void initState() {
    super.initState();
    // 2 Tab tinh gọn: Tab 0 Thử nghiệm ảnh, Tab 1 Bóc tách kỹ thuật
    _tabController = TabController(length: 2, vsync: this);
    // Tải danh sách ảnh từ Server API thực tế
    _loadPhotosFromServer();
  }

  Future<void> _loadPhotosFromServer() async {
    setState(() => _isLoadingServerPhotos = true);
    try {
      final uri = Uri.parse(
          'https://jsonplaceholder.typicode.com/photos?_limit=$kTotalImages');
      final response = await http.get(uri);
      if (response.statusCode == 200) {
        final items = parsePhotos(response.body);
        if (mounted) {
          setState(() {
            _photos = items;
            _isLoadingServerPhotos = false;
          });
          _startSession(isCold: false, trialCount: 1);
          return;
        }
      }
    } catch (e) {
      debugPrint('Lỗi tải danh sách từ server: $e');
    }

    if (mounted) {
      setState(() {
        _photos = List.generate(
          kTotalImages,
          (i) => Photo(
            id: i + 1,
            title: 'Ảnh thí nghiệm #${i + 1}',
          ),
        );
        _isLoadingServerPhotos = false;
      });
      _startSession(isCold: false, trialCount: 1);
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _scrollController.dispose();
    _frameMonitor.stop();
    super.dispose();
  }

  bool _isAlive(int runId) => mounted && runId == _runId;

  void _applyConfig(ImageConfig newConfig) {
    if (_isRunning) return;
    setState(() => _cfg = newConfig);
    _startSession(isCold: true, trialCount: 1);
  }

  ImageProvider _buildImageProvider(Photo photo, double dpr) {
    final url = _cfg.thumb ? photo.thumbUrl : photo.fullUrl;

    ImageProvider provider = _cfg.diskCache
        ? CachedNetworkImageProvider(url)
        : NetworkImage(url);

    if (_cfg.limitDecode) {
      provider = ResizeImage(provider, width: (kImageSize * dpr).round());
    }

    return provider;
  }

  Future<void> _waitUntil(
    int runId,
    bool Function() done,
    Duration timeout,
  ) async {
    final end = DateTime.now().add(timeout);
    while (_isAlive(runId) && !done() && DateTime.now().isBefore(end)) {
      await Future.delayed(const Duration(milliseconds: 100));
    }
  }

  Future<void> _startSession({
    required bool isCold,
    required int trialCount,
  }) async {
    if (_isRunning) return;

    final runId = ++_runId;
    final isBaselineCfg =
        !_cfg.thumb && !_cfg.limitDecode && !_cfg.diskCache && !_cfg.lazy;
    final isOptimizedCfg =
        _cfg.thumb && _cfg.limitDecode && _cfg.diskCache && _cfg.lazy;
    final modeLabel =
        isBaselineCfg ? 'BASELINE' : (isOptimizedCfg ? 'OPTIMIZED' : 'CUSTOM');

    setState(() {
      _isRunning = true;
      _lastRunIsCold = isCold;
      _trialResults.clear();
      _currentOrMedianResult = null;
      _statusMessage = trialCount > 1
          ? 'Đang chạy $modeLabel: 0/$trialCount lượt...'
          : 'Đang nạp $modeLabel (${isCold ? "COLD" : "WARM"})...';
    });

    for (int t = 1; t <= trialCount; t++) {
      if (!_isAlive(runId)) break;

      if (trialCount > 1) {
        setState(() =>
            _statusMessage = 'Đang chạy $modeLabel (Lượt $t/$trialCount)...');
      }

      final metric = await _executeSingleTrial(
        runId: runId,
        isCold: isCold,
        trialIndex: t,
      );
      if (!_isAlive(runId)) break;

      if (metric != null) {
        _trialResults.add(metric);
      }

      if (t < trialCount) {
        await Future.delayed(const Duration(milliseconds: 400));
      }
    }

    if (!_isAlive(runId)) return;

    final finalResult = _trialResults.length > 1
        ? ImageBenchmarkMetric.computeMedian(_trialResults)
        : (_trialResults.isNotEmpty ? _trialResults.first : null);

    setState(() {
      _isRunning = false;
      _currentOrMedianResult = finalResult;
      _statusMessage = _trialResults.length > 1
          ? 'Đã đo xong $trialCount lượt $modeLabel (Trung vị - Median)'
          : 'Hoàn tất đo lường $modeLabel';
    });

    // Tự động lưu kết quả đo vào Repository để xem ở Bảng so sánh
    if (finalResult != null) {
      final isBaseline =
          !_cfg.thumb && !_cfg.limitDecode && !_cfg.diskCache && !_cfg.lazy;
      final isOptimized =
          _cfg.thumb && _cfg.limitDecode && _cfg.diskCache && _cfg.lazy;
      final configKey =
          isBaseline ? 'baseline' : (isOptimized ? 'optimized' : 'custom');

      BenchmarkRepository.instance.saveImageResult(
        configKey,
        _workload.name,
        finalResult,
        forceOverwrite: trialCount >= 5,
      );
    }
  }

  Future<ImageBenchmarkMetric?> _executeSingleTrial({
    required int runId,
    required bool isCold,
    required int trialIndex,
  }) async {
    if (isCold) {
      await AppCacheManager.clearCold();
    } else {
      AppCacheManager.clearWarm();
    }

    if (!_isAlive(runId)) return null;

    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0.0);
    }

    _frameMonitor.reset();
    _frameMonitor.start();

    setState(() {
      _renderKey++;
      _requestedIds.clear();
      _loadedIds.clear();
      _failedIds.clear();
      _networkBytes = 0;
      _decodedBytes = 0;
      _firstImageTimeMs = null;
      _fullWorkloadTimeMs = null;
    });

    _sessionTimer.reset();
    _sessionTimer.start();

    if (_workload == ImageWorkload.viewport) {
      await _waitForViewportLoad(runId, timeout: const Duration(seconds: 15));
    } else {
      await _executeFullDatasetScroll(runId);
    }

    if (!_isAlive(runId)) return null;

    // Dừng đồng hồ ngay khi workload hoàn tất (không cộng thêm thời gian sleep giả)
    _sessionTimer.stop();
    _fullWorkloadTimeMs = _sessionTimer.elapsedMilliseconds;

    await WidgetsBinding.instance.endOfFrame;
    if (!_isAlive(runId)) return null;
    _frameMonitor.stop();

    return ImageBenchmarkMetric(
      trialIndex: trialIndex,
      firstImageTimeMs: _firstImageTimeMs,
      fullWorkloadTimeMs: _fullWorkloadTimeMs,
      networkBytes: _networkBytes,
      decodedBytes: _decodedBytes,
      avgBuildMs: _frameMonitor.avgBuildMs,
      avgRasterMs: _frameMonitor.avgRasterMs,
      jankPercent: _frameMonitor.jankPercentage,
      worstFrameMs: _frameMonitor.worstFrameMs,
      imageCacheMb: MemoryMonitor.getImageCacheSizeMb(),
      processRssMb: MemoryMonitor.getCurrentRssMb(),
    );
  }

  Future<void> _waitForViewportLoad(
    int runId, {
    required Duration timeout,
  }) async {
    await WidgetsBinding.instance.endOfFrame;
    final viewportDim = _scrollController.hasClients
        ? _scrollController.position.viewportDimension
        : 600.0;
    final visible = (viewportDim / kImageRowHeight).ceil();
    final target = visible.clamp(3, 8);

    await _waitUntil(
      runId,
      () => (_loadedIds.length + _failedIds.length) >= target,
      timeout,
    );
  }

  Future<void> _executeFullDatasetScroll(int runId) async {
    await WidgetsBinding.instance.endOfFrame;
    if (!_isAlive(runId) || !_scrollController.hasClients) return;

    final maxScroll = _scrollController.position.maxScrollExtent;
    const scrollStep = 350.0;
    double currentOffset = 0.0;

    while (currentOffset < maxScroll) {
      if (!_isAlive(runId) || !_scrollController.hasClients) break;
      currentOffset = (currentOffset + scrollStep).clamp(0.0, maxScroll);
      await _scrollController.animateTo(
        currentOffset,
        duration: const Duration(milliseconds: 100),
        curve: Curves.linear,
      );
      await Future.delayed(const Duration(milliseconds: 25));
    }

    final targetCount = (kTotalImages * 0.85).round();
    await _waitUntil(
      runId,
      () => (_loadedIds.length + _failedIds.length) >= targetCount,
      const Duration(seconds: 15),
    );
  }

  void _onImageRequested(int id) {
    _requestedIds.add(id);
  }

  void _onImageLoaded(int id, int decodedBytes) {
    if (_loadedIds.add(id)) {
      _decodedBytes += decodedBytes;
      _firstImageTimeMs ??= _sessionTimer.elapsedMilliseconds;
      if (mounted) setState(() {});
    }
  }

  void _onNetworkBytes(int bytes) {
    _networkBytes += bytes;
  }

  void _onImageFailed(int id) {
    _failedIds.add(id);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dpr = MediaQuery.of(context).devicePixelRatio;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          // Nút mở nhanh Bảng so sánh định lượng (ComparisonScreen)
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
            icon: const Icon(Icons.refresh),
            tooltip: 'Tải lại từ đầu (COLD)',
            onPressed: _isRunning
                ? null
                : () => _startSession(isCold: true, trialCount: 1),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          tabs: [
            Tab(
              icon: const Icon(Icons.photo_library_outlined),
              text: 'Thử nghiệm Hình ảnh ($kTotalImages)',
            ),
            const Tab(
              icon: Icon(Icons.tune),
              text: 'Kỹ thuật',
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          // Workload Selector Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
            child: Column(
              children: [
                Row(
                  children: [
                    const Text(
                      'Workload: ',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SegmentedButton<ImageWorkload>(
                        segments: const [
                          ButtonSegment(
                            value: ImageWorkload.viewport,
                            label: Text('1: Viewport (Ảnh ban đầu)', style: TextStyle(fontSize: 11)),
                          ),
                          ButtonSegment(
                            value: ImageWorkload.fullDataset,
                            label: Text('2: Cuộn 100 Ảnh', style: TextStyle(fontSize: 11)),
                          ),
                        ],
                        selected: {_workload},
                        onSelectionChanged: (val) {
                          if (_isRunning) return;
                          setState(() => _workload = val.first);
                          _startSession(isCold: true, trialCount: 1);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                _buildWorkloadInsightBanner(theme),
              ],
            ),
          ),
          const Divider(height: 1),

          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                // TAB 0: DANH SÁCH ẢNH & ĐO ĐẠC TRỰC QUAN
                _KeepAliveWrapper(child: _buildGalleryTab(dpr, theme)),

                // TAB 1: BÓC TÁCH KỸ THUẬT & METRICS CHUYÊN SÂU
                _KeepAliveWrapper(child: _buildAblationTab(theme)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================================================
  // TAB 0: BỘ SƯU TẬP & ĐO ĐẠC TRỰC QUAN (LIVE GALLERY & METRICS)
  // ==========================================================================
  Widget _buildGalleryTab(double dpr, ThemeData theme) {
    final isBaseline =
        !_cfg.thumb && !_cfg.limitDecode && !_cfg.diskCache && !_cfg.lazy;
    final isOptimized =
        _cfg.thumb && _cfg.limitDecode && _cfg.diskCache && _cfg.lazy;

    final result = _currentOrMedianResult;
    final firstMs = result?.firstImageTimeMs ?? _firstImageTimeMs;
    final fullMs = result?.fullWorkloadTimeMs ?? _fullWorkloadTimeMs;
    final netBytes = result?.networkBytes ?? _networkBytes;
    final decBytes = result?.decodedBytes ?? _decodedBytes;

    return Column(
      children: [
        // 1. Controls Bar
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          color: theme.colorScheme.surface,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ChoiceChip(
                    label: const Text('BASELINE',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 11)),
                    selected: isBaseline,
                    onSelected: (_) => _applyConfig(ImageConfig.baseline),
                  ),
                  ChoiceChip(
                    label: const Text('OPTIMIZED',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 11)),
                    selected: isOptimized,
                    onSelected: (_) => _applyConfig(ImageConfig.optimized),
                  ),
                  const SizedBox(width: 4),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.ac_unit, size: 14),
                    label: const Text('COLD', style: TextStyle(fontSize: 11)),
                    style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact),
                    onPressed: _isRunning
                        ? null
                        : () => _startSession(isCold: true, trialCount: 1),
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.local_fire_department, size: 14),
                    label: const Text('WARM', style: TextStyle(fontSize: 11)),
                    style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact),
                    onPressed: _isRunning
                        ? null
                        : () => _startSession(isCold: false, trialCount: 1),
                  ),
                  FilledButton.icon(
                    icon: const Icon(Icons.repeat, size: 14),
                    label:
                        const Text('Chạy 5 Lần', style: TextStyle(fontSize: 11)),
                    style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact),
                    onPressed: _isRunning
                        ? null
                        : () => _startSession(isCold: true, trialCount: 5),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              // Trạng thái và tiến độ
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
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                        color: _isRunning
                            ? theme.colorScheme.primary
                            : Colors.green.shade800,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    'Đã tải: ${_loadedIds.length}/$kTotalImages ảnh',
                    style: TextStyle(
                        fontSize: 11,
                        color: Colors.grey.shade700,
                        fontWeight: FontWeight.bold),
                  ),
                ],
              ),
            ],
          ),
        ),

        // 2. Metrics summary banner
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          color: theme.colorScheme.primaryContainer.withValues(alpha: 0.25),
          child: Row(
            children: [
              _summaryCol('Ảnh đầu tiên',
                  firstMs != null ? '$firstMs ms' : '...'),
              _summaryCol('Hoàn tất workload',
                  fullMs != null ? '$fullMs ms' : '...'),
              _summaryCol('Mạng (Network)',
                  '${(netBytes / (1024 * 1024)).toStringAsFixed(2)} MB'),
              _summaryCol('RAM giải mã',
                  '${(decBytes / (1024 * 1024)).toStringAsFixed(2)} MB'),
            ],
          ),
        ),

        // 3. Insight banner
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          color: _cfg.thumb ? Colors.teal.shade50 : Colors.amber.shade100,
          child: Row(
            children: [
              Icon(
                _cfg.thumb ? Icons.check_circle : Icons.warning_amber_rounded,
                size: 18,
                color: _cfg.thumb
                    ? Colors.teal.shade900
                    : Colors.deepOrange.shade900,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _cfg.thumb
                      ? 'Khung: 96x96 dp | File: 300x300 px (~14KB) | RAM: ~0.28MB (Đã tối ưu)'
                      : 'Khung: 96x96 dp | File: 800x600 px (~60KB) | RAM: ~1.92MB (Lãng phí RAM/Mạng!)',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.bold,
                    color: _cfg.thumb
                        ? Colors.teal.shade900
                        : Colors.deepOrange.shade900,
                  ),
                ),
              ),
            ],
          ),
        ),

        // 4. Danh sách ảnh trực tiếp từ server
        Expanded(
          child: _isLoadingServerPhotos
              ? const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 12),
                      Text(
                        'Đang tải danh sách ảnh từ Server API...',
                        style: TextStyle(fontSize: 13, color: Colors.grey),
                      ),
                    ],
                  ),
                )
              : (_cfg.lazy
                  ? ListView.builder(
                      key: ValueKey('lazy_gallery_$_renderKey'),
                      controller: _scrollController,
                      itemCount: _photos.length,
                      itemExtent: kImageRowHeight,
                      itemBuilder: (context, index) {
                        return _buildImageTile(_photos[index], dpr);
                      },
                    )
                  : SingleChildScrollView(
                      key: ValueKey('eager_gallery_$_renderKey'),
                      controller: _scrollController,
                      child: Column(
                        children: [
                          for (final photo in _photos)
                            _buildImageTile(photo, dpr),
                        ],
                      ),
                    )),
        ),
      ],
    );
  }

  Widget _buildImageTile(Photo photo, double dpr) {
    final decodePx = (kImageSize * dpr).round();
    final memEst = _cfg.limitDecode
        ? (decodePx * decodePx * 4 / (1024 * 1024)).toStringAsFixed(2)
        : (_cfg.thumb ? '0.36' : '1.92');

    return Container(
      height: kImageRowHeight,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          TrackedImage(
            key: ValueKey('tracked_image_${photo.id}_$_renderKey'),
            provider: _buildImageProvider(photo, dpr),
            size: kImageSize,
            estimatedNetworkBytes:
                _cfg.thumb ? photo.estimatedThumbBytes : photo.estimatedFullBytes,
            allowEstimatedFallback: !(_cfg.diskCache && !_lastRunIsCold),
            onRequested: () => _onImageRequested(photo.id),
            onLoaded: (bytes) => _onImageLoaded(photo.id, bytes),
            onNetworkBytes: _onNetworkBytes,
            onError: () => _onImageFailed(photo.id),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  photo.title,
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 13),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 2,
                  children: [
                    Container(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: _cfg.thumb ? Colors.green.shade50 : Colors.red.shade50,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(
                          color: _cfg.thumb
                              ? Colors.green.shade300
                              : Colors.red.shade300,
                        ),
                      ),
                      child: Text(
                        _cfg.thumb ? '300x300 (Thumb)' : '800x600 (Gốc)',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.bold,
                          color: _cfg.thumb
                              ? Colors.green.shade900
                              : Colors.red.shade900,
                        ),
                      ),
                    ),
                    Text(
                      'RAM: ~$memEst MB',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: _cfg.thumb
                            ? Colors.green.shade800
                            : Colors.red.shade800,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  'Khung: 96x96 dp | ${_cfg.limitDecode ? "Resize ${decodePx}px" : "No resize"} | ${_cfg.diskCache ? "Cache đĩa" : "Mạng"}',
                  style: TextStyle(fontSize: 10.5, color: Colors.grey.shade800),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================================================
  // TAB 1: BÓC TÁCH KỸ THUẬT & METRICS CHUYÊN SÂU (ABLATION LAB)
  // ==========================================================================
  Widget _buildAblationTab(ThemeData theme) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildControls(theme),
          const SizedBox(height: 12),
          _buildMetricsSection(),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _buildControls(ThemeData theme) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Bật / Tắt từng kỹ thuật độc lập để đo đạc bóc tách (Ablation):',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              FilterChip(
                label: const Text('Thumbnail (300x300)'),
                selected: _cfg.thumb,
                onSelected: _isRunning
                    ? null
                    : (v) => _applyConfig(_cfg.copyWith(thumb: v)),
              ),
              FilterChip(
                label: const Text('Resize Decode (memCacheWidth)'),
                selected: _cfg.limitDecode,
                onSelected: _isRunning
                    ? null
                    : (v) => _applyConfig(_cfg.copyWith(limitDecode: v)),
              ),
              FilterChip(
                label: const Text('Disk Cache (CachedNetworkImage)'),
                selected: _cfg.diskCache,
                onSelected: _isRunning
                    ? null
                    : (v) => _applyConfig(_cfg.copyWith(diskCache: v)),
              ),
              FilterChip(
                label: const Text('Lazy Rendering (ListView.builder)'),
                selected: _cfg.lazy,
                onSelected: _isRunning
                    ? null
                    : (v) => _applyConfig(_cfg.copyWith(lazy: v)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              ActionChip(
                avatar: const Icon(Icons.restore, size: 14),
                label: const Text('Đặt lại Baseline'),
                onPressed: _isRunning
                    ? null
                    : () => _applyConfig(ImageConfig.baseline),
              ),
              ActionChip(
                avatar: const Icon(Icons.bolt, size: 14),
                label: const Text('Đặt lại Optimized'),
                onPressed: _isRunning
                    ? null
                    : () => _applyConfig(ImageConfig.optimized),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildWorkloadInsightBanner(ThemeData theme) {
    String title;
    String description;
    Color accentColor;
    IconData icon;

    switch (_workload) {
      case ImageWorkload.viewport:
        title = 'Mục tiêu Chế độ 1: Viewport Workload:';
        description =
            'Đo thời gian hiển thị các ảnh ban đầu nhìn thấy được. So sánh chi phí ban đầu giữa ảnh gốc 800x600 và Thumbnail 300x300 (cùng CDN).';
        accentColor = Colors.teal;
        icon = Icons.visibility;
        break;
      case ImageWorkload.fullDataset:
        title = 'Mục tiêu Chế độ 2: Full Dataset (Cuộn qua 100 ảnh):';
        description =
            'Tự động cuộn qua toàn bộ 100 ảnh để đo tổng dung lượng mạng, tổng RAM giải mã, và độ mượt (Jank / Worst Frame) giữa Eager Column và Lazy ListView.';
        accentColor = Colors.indigo;
        icon = Icons.swap_vert;
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: accentColor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: accentColor.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: accentColor),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: accentColor,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  description,
                  style: TextStyle(
                    fontSize: 11,
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.85),
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetricsSection() {
    final result = _currentOrMedianResult;
    final decBytes = result?.decodedBytes ?? _decodedBytes;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Đo lường độ mượt khung hình & Bộ nhớ hệ thống:',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
        ),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: FrameMetricsCard(monitor: _frameMonitor)),
            const SizedBox(width: 8),
            Expanded(
              child: MemoryMetricsCard(
                imageCacheCount: MemoryMonitor.getImageCacheCount(),
                imageCacheMb: MemoryMonitor.getImageCacheSizeMb(),
                imageCacheMaxMb: MemoryMonitor.getImageCacheMaxMb(),
                decodedBytes: decBytes,
                processRssMb: MemoryMonitor.getCurrentRssMb(),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _summaryCol(String label, String value) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 10, color: Colors.grey)),
          Text(
            value,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

/// Wrapper giữ trạng thái tab không bị unmount khi chuyển đổi giữa các tab
class _KeepAliveWrapper extends StatefulWidget {
  final Widget child;
  const _KeepAliveWrapper({required this.child});

  @override
  State<_KeepAliveWrapper> createState() => _KeepAliveWrapperState();
}

class _KeepAliveWrapperState extends State<_KeepAliveWrapper>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
