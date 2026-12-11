import 'package:flutter/scheduler.dart';

/// Ngưỡng đánh giá độ mượt khung hình mặc định (chuẩn 60 FPS: 16.67ms).
const double kJankThresholdMs = 16.7;
const double kSevereJankThresholdMs = 33.4;

/// Quản lý đo đạc hiệu năng rendering pipeline (Frame Timing) chuẩn xác theo cơ chế của Flutter DevTools.
/// Tự động nhận diện tần số quét (refresh rate: 60Hz / 90Hz / 120Hz) của màn hình thiết bị.
class FrameTimingMonitor {
  int totalFrames = 0;
  int jankyFrames = 0;
  int severeJankyFrames = 0;
  double worstFrameMs = 0.0;

  int _totalBuildMicroseconds = 0;
  int _totalRasterMicroseconds = 0;
  bool _isListening = false;

  /// Tần số quét hiện tại của màn hình (Hz), mặc định 60Hz nếu nền tảng không cung cấp.
  double get refreshRateHz {
    try {
      final displays = SchedulerBinding.instance.platformDispatcher.displays;
      if (displays.isNotEmpty && displays.first.refreshRate > 0) {
        return displays.first.refreshRate;
      }
    } catch (_) {}
    return 60.0;
  }

  /// Frame budget thực tế theo tần số quét (60Hz -> 16.7ms, 90Hz -> 11.1ms, 120Hz -> 8.3ms).
  double get jankThresholdMs => 1000.0 / refreshRateHz;

  /// Ngưỡng Severe Jank (vượt quá 2 lần frame budget).
  double get severeJankThresholdMs => jankThresholdMs * 2.0;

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
  /// Một khung hình bị coi là giật (Jank) khi một trong hai luồng vượt quá frame budget.
  void _onTimings(List<FrameTiming> timings) {
    final jankBudget = jankThresholdMs;
    final severeBudget = severeJankThresholdMs;

    for (final timing in timings) {
      totalFrames++;

      final uiMs = timing.buildDuration.inMicroseconds / 1000.0;
      final rasterMs = timing.rasterDuration.inMicroseconds / 1000.0;
      final worst = uiMs > rasterMs ? uiMs : rasterMs;

      if (worst > jankBudget) {
        jankyFrames++;
      }
      if (worst > severeBudget) {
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
