import 'dart:io' show ProcessInfo;
import 'package:flutter/material.dart';

/// Service giám sát bộ nhớ: ImageCache của Flutter Engine và Process RSS của OS.
class MemoryMonitor {
  /// Lấy Process RSS hiện tại (Resident Set Size).
  /// Trả về `null` nếu nền tảng không hỗ trợ (ví dụ Web).
  static double? getCurrentRssMb() {
    try {
      final bytes = ProcessInfo.currentRss;
      return bytes / (1024 * 1024);
    } catch (_) {
      return null;
    }
  }

  /// Trả về số lượng ảnh đang lưu trong RAM cache của Flutter.
  static int getImageCacheCount() {
    return PaintingBinding.instance.imageCache.currentSize;
  }

  /// Trả về dung lượng bộ nhớ đang được Flutter ImageCache chiếm dụng (MB).
  static double getImageCacheSizeMb() {
    return PaintingBinding.instance.imageCache.currentSizeBytes / (1024 * 1024);
  }

  /// Trả về giới hạn tối đa của ImageCache (MB).
  static double getImageCacheMaxMb() {
    return PaintingBinding.instance.imageCache.maximumSizeBytes / (1024 * 1024);
  }

  /// Số lượng live images (ảnh đang được widget hiển thị trên cây widget).
  static int getLiveImageCount() {
    return PaintingBinding.instance.imageCache.liveImageCount;
  }
}

