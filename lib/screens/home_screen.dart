import 'package:flutter/material.dart';
import '../services/cache_manager.dart';
import 'comparison_screen.dart';
import 'data_loading_lab.dart';
import 'image_rendering_lab.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  Widget _labButton(
    BuildContext context, {
    required String title,
    required String subtitle,
    required Widget targetScreen,
    bool isPrimary = false,
  }) {
    return Card(
      elevation: isPrimary ? 2 : 0,
      color: isPrimary
          ? Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.4)
          : Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: isPrimary
              ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.5)
              : Theme.of(context).dividerColor,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => targetScreen),
          );
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: isPrimary
                            ? Theme.of(context).colorScheme.primary
                            : null,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey.shade800,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.arrow_forward_ios, size: 16, color: Colors.grey),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mobile Performance Testing Lab'),
        centerTitle: false,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Banner giới thiệu
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.secondaryContainer.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Text(
              'Phòng thí nghiệm kiểm thử hiệu năng di động phục vụ đề tài: '
              '“Tối ưu hiệu năng tải và hiển thị dữ liệu trong ứng dụng di động”.\n'
              'So sánh định lượng, workload công bằng, độc lập từng kỹ thuật.',
              style: TextStyle(fontSize: 12, height: 1.4),
            ),
          ),
          const SizedBox(height: 16),

          // PHẦN 1
          Text(
            'PHẦN 1: HIỆU NĂNG TẢI DỮ LIỆU ',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: Theme.of(context).colorScheme.primary,
                ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Đo lường tập 150 items (A: First Content, B: Toàn bộ 150 items) và '
            'tập 5.000 items (C: Tải trọng nặng kiểm tra Isolate & Jank).',
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
          const SizedBox(height: 10),
          _labButton(
            context,
            title: '1A. Data Loading - Baseline (Chưa tối ưu)',
            subtitle: 'Gửi 150/5.000 requests riêng biệt cùng lúc, parse trên UI isolate, không cache',
            targetScreen: const DataLoadingLabScreen(
              title: '1A. Data Lab - Baseline',
              initialConfig: DataConfig.baseline,
            ),
          ),
          const SizedBox(height: 8),
          _labButton(
            context,
            title: '1B. Data Loading - Optimized (Đã tối ưu)',
            subtitle: 'Phân trang 20/trang (1 request ban đầu), compute() isolate, cache SharedPreferences',
            targetScreen: const DataLoadingLabScreen(
              title: '1B. Data Lab - Optimized',
              initialConfig: DataConfig.optimized,
            ),
            isPrimary: true,
          ),
          const SizedBox(height: 24),

          // PHẦN 2
          Text(
            'PHẦN 2: HIỆU NĂNG HIỂN THỊ HÌNH ẢNH (100 ẢNH)',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: Theme.of(context).colorScheme.primary,
                ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Đo lường trên cùng 100 ảnh. Workload 1: Viewport ban đầu; Workload 2: Cuộn qua 100 ảnh. '
            'Kiểm thử độc lập thumbnail, resize decode, disk cache và lazy rendering.',
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
          const SizedBox(height: 10),
          _labButton(
            context,
            title: '2A. Image Lab - Baseline (Chưa tối ưu)',
            subtitle: 'Ảnh gốc 800x600 (cùng CDN), không resize decode, không disk cache, eager render',
            targetScreen: const ImageRenderingLabScreen(
              title: '2A. Image Lab - Baseline',
              initialConfig: ImageConfig.baseline,
            ),
          ),
          const SizedBox(height: 8),
          _labButton(
            context,
            title: '2B. Image Lab - Optimized (Đã tối ưu)',
            subtitle: 'Thumbnail 300x300, ResizeImage decode, CachedNetworkImage, ListView.builder',
            targetScreen: const ImageRenderingLabScreen(
              title: '2B. Image Lab - Optimized',
              initialConfig: ImageConfig.optimized,
            ),
            isPrimary: true,
          ),
          const SizedBox(height: 24),

          // PHẦN 3
          Text(
            'PHẦN 3: SO SÁNH ĐỊNH LƯỢNG & XUẤT BÁO CÁO',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: Theme.of(context).colorScheme.primary,
                ),
          ),
          const SizedBox(height: 10),
          FilledButton.tonalIcon(
            icon: const Icon(Icons.table_chart),
            label: const Text('Bảng đối chiếu Baseline vs Optimized & Xuất CSV'),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ComparisonScreen()),
              );
            },
          ),
          const SizedBox(height: 16),

          // Action Xóa Cache
          OutlinedButton.icon(
            icon: const Icon(Icons.delete_sweep, color: Colors.deepOrange),
            label: const Text('Xóa toàn bộ Cache (Data + Disk + RAM)'),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
            onPressed: () async {
              await AppCacheManager.clearCold();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Đã xóa sạch toàn bộ cache dữ liệu và hình ảnh')),
                );
              }
            },
          ),
          const SizedBox(height: 12),
          const Text(
            'Khuyến nghị: Chạy ứng dụng ở Profile Mode (flutter run --profile) trên thiết bị thật '
            'để thu được kết quả đo Frame Timing, Jank và CPU/GPU chính xác.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, color: Colors.grey),
          ),
        ],
      ),
    );
  }
}

