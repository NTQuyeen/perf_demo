import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Quản lý việc dọn dẹp và kiểm soát trạng thái cache cho các điều kiện thử nghiệm (COLD / WARM).
class AppCacheManager {
  /// Xóa cache RAM ảnh của Flutter Engine.
  static void clearMemoryImageCache() {
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  }

  /// Xóa cache ảnh lưu trên đĩa (Disk Cache của CacheManager).
  static Future<void> clearDiskImageCache() async {
    try {
      await DefaultCacheManager().emptyCache();
    } catch (e) {
      debugPrint('Lỗi khi xóa disk cache: $e');
    }
  }

  /// Xóa cache dữ liệu JSON (SharedPreferences).
  static Future<void> clearDataCache() async {
    final prefs = await SharedPreferences.getInstance();
    final keys = prefs.getKeys().where((k) => k.startsWith('cache.'));
    for (final key in keys) {
      await prefs.remove(key);
    }
  }

  /// Kịch bản COLD: Xóa sạch toàn bộ (Data cache, Disk image cache, RAM image cache).
  static Future<void> clearCold() async {
    await clearDataCache();
    await clearDiskImageCache();
    clearMemoryImageCache();
  }

  /// Kịch bản WARM: Giữ nguyên Disk cache, chỉ giải phóng RAM cache.
  static void clearWarm() {
    clearMemoryImageCache();
  }
}

