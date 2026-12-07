import 'package:flutter/scheduler.dart';

/// Ngưỡng đánh giá độ mượt khung hình (chuẩn 60 FPS: 16.67ms).
const double kJankThresholdMs = 16.7;
const double kSevereJankThresholdMs = 33.4;

/// Quản lý đo đạc hiệu năng rendering pipeline (Frame Timing) chuẩn xác theo cơ chế của Flutter DevTools.
class FrameTimingMonitor {
  int totalFrames = 0;
  int jankyFrames = 0;
  int severeJankyFrames = 0;
  double worstFrameMs = 0.0;

  int _totalBuildMicroseconds = 0;
  int _totalRasterMicroseconds = 0;
  bool _isListening = false;

  void start() {
    if (_isListening) return;
    _isListening = true;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  void stop() {
    if (!_isListening) return;
    _isListening = false;
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
  }

  void reset() {
    totalFrames = 0;
    jankyFrames = 0;
    severeJankyFrames = 0;
    worstFrameMs = 0.0;
    _totalBuildMicroseconds = 0;
    _totalRasterMicroseconds = 0;
  }

  /// Xử lý FrameTiming theo chuẩn Flutter DevTools:
  /// UI Thread (build) và Raster Thread (GPU) chạy song song trên 2 luồng khác nhau.
  /// Một khung hình bị coi là giật (Jank) khi một trong hai luồng (UI hoặc Raster) vượt quá 16.7ms.
  void _onTimings(List<FrameTiming> timings) {
    for (final timing in timings) {
      totalFrames++;

      final uiMs = timing.buildDuration.inMicroseconds / 1000.0;
      final rasterMs = timing.rasterDuration.inMicroseconds / 1000.0;
      final worst = uiMs > rasterMs ? uiMs : rasterMs;

      if (worst > kJankThresholdMs) {
        jankyFrames++;
      }
      if (worst > kSevereJankThresholdMs) {
        severeJankyFrames++;
      }
      if (worst > worstFrameMs) {
        worstFrameMs = worst;
      }

      _totalBuildMicroseconds += timing.buildDuration.inMicroseconds;
      _totalRasterMicroseconds += timing.rasterDuration.inMicroseconds;
    }
  }

  double get avgBuildMs =>
      totalFrames == 0 ? 0.0 : (_totalBuildMicroseconds / totalFrames) / 1000.0;

  double get avgRasterMs =>
      totalFrames == 0 ? 0.0 : (_totalRasterMicroseconds / totalFrames) / 1000.0;

  double get jankPercentage =>
      totalFrames == 0 ? 0.0 : (jankyFrames * 100.0) / totalFrames;
}
