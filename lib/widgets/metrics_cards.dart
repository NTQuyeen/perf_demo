import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../services/perf_monitor.dart';

/// Card tổng hợp thông tin Frame Timing (Jank, Build, Raster).
class FrameMetricsCard extends StatelessWidget {
  final FrameTimingMonitor monitor;

  const FrameMetricsCard({super.key, required this.monitor});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final jankPct = monitor.jankPercentage;
    final isGood = jankPct < 5.0;

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isGood ? Colors.green.withValues(alpha: 0.3) : Colors.orange.withValues(alpha: 0.5),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'FPS & Frame Timing (${monitor.refreshRateHz.round()}Hz)',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: isGood ? Colors.green.shade100 : Colors.orange.shade100,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  'Jank: ${jankPct.toStringAsFixed(1)}%',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: isGood ? Colors.green.shade800 : Colors.deepOrange.shade800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              _metricItem('Total Frames', '${monitor.totalFrames}'),
              _metricItem(
                'Jank (>${monitor.jankThresholdMs.toStringAsFixed(1)}ms)',
                '${monitor.jankyFrames}',
              ),
              _metricItem(
                'Severe (>${monitor.severeJankThresholdMs.toStringAsFixed(1)}ms)',
                '${monitor.severeJankyFrames}',
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              _metricItem('Build TB', '${monitor.avgBuildMs.toStringAsFixed(1)} ms'),
              _metricItem('Raster TB', '${monitor.avgRasterMs.toStringAsFixed(1)} ms'),
              _metricItem('Worst Frame', '${monitor.worstFrameMs.toStringAsFixed(1)} ms'),
            ],
          ),
          if (kDebugMode)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text(
                '⚠ Chạy ở DEBUG mode: Frame timing bị ảnh hưởng bởi assert/overhead. Đo chuẩn ở --profile.',
                style: TextStyle(fontSize: 10, color: Colors.deepOrange),
              ),
            ),
        ],
      ),
    );
  }

  Widget _metricItem(String label, String value) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 10, color: Colors.grey)),
          Text(value, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }
}

/// Card hiển thị các chỉ số bộ nhớ (ImageCache, Decoded bytes, RSS).
class MemoryMetricsCard extends StatelessWidget {
  final int imageCacheCount;
  final double imageCacheMb;
  final double imageCacheMaxMb;
  final int decodedBytes;
  final double? processRssMb;

  const MemoryMetricsCard({
    super.key,
    required this.imageCacheCount,
    required this.imageCacheMb,
    required this.imageCacheMaxMb,
    required this.decodedBytes,
    this.processRssMb,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final decodedMb = (decodedBytes / (1024 * 1024)).toStringAsFixed(2);
    final rssStr = processRssMb != null ? '${processRssMb!.toStringAsFixed(1)} MB' : 'N/A';

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Memory Monitoring',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
          const SizedBox(height: 6),
          Row(
            children: [
              _metricItem('Flutter ImageCache',
                  '$imageCacheCount ảnh / ${imageCacheMb.toStringAsFixed(2)} MB'),
              _metricItem('Cache Limit', '${imageCacheMaxMb.toStringAsFixed(0)} MB'),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              _metricItem('Decoded Bitmaps', '$decodedMb MB (GPU memory)'),
              _metricItem('Process RSS (OS)', rssStr),
            ],
          ),
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text(
              'Ghi chú: Decoded Bitmaps là bộ nhớ đồ họa sau giải mã, không đồng nhất với ImageCache hay Process RSS.',
              style: TextStyle(fontSize: 10, color: Colors.grey),
            ),
          ),
        ],
      ),
    );
  }

  Widget _metricItem(String label, String value) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 10, color: Colors.grey)),
          Text(value, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }
}

