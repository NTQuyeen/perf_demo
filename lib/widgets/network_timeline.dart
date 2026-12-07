import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/network_record.dart';

/// Widget hiển thị trục thời gian (Timeline) của các request mạng.
class NetworkTimelineWidget extends StatelessWidget {
  final List<NetworkRequestRecord> records;
  final int totalSessionMs;

  const NetworkTimelineWidget({
    super.key,
    required this.records,
    required this.totalSessionMs,
  });

  @override
  Widget build(BuildContext context) {
    if (records.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: Text(
          'Chưa có dữ liệu request mạng.',
          style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic),
        ),
      );
    }

    // Xác định mốc thời gian lớn nhất để chuẩn hóa chiều ngang timeline
    final maxTimeMs = math.max(
      totalSessionMs,
      records.fold<int>(
        0,
        (max, r) => math.max(max, r.relativeStartMs + r.durationMs),
      ),
    );

    final safeMax = maxTimeMs <= 0 ? 1 : maxTimeMs;

    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Network Request Timeline',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              Text(
                'Tổng: ${records.length} reqs | ${safeMax}ms span',
                style: const TextStyle(fontSize: 11, color: Colors.grey),
              ),
            ],
          ),
          const SizedBox(height: 8),
          // Time axis markers
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('0ms', style: TextStyle(fontSize: 10, color: Colors.grey)),
              Text('${(safeMax ~/ 2)}ms',
                  style: const TextStyle(fontSize: 10, color: Colors.grey)),
              Text('${safeMax}ms',
                  style: const TextStyle(fontSize: 10, color: Colors.grey)),
            ],
          ),
          const Divider(height: 8),
          // Danh sách các thanh timeline cho từng request
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 180),
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: records.length,
              itemBuilder: (context, index) {
                final r = records[index];
                final leftRatio = (r.relativeStartMs / safeMax).clamp(0.0, 0.95);
                final widthRatio =
                    (r.durationMs / safeMax).clamp(0.04, 1.0 - leftRatio);

                final isSuccess = r.statusCode >= 200 && r.statusCode < 300;
                final is304 = r.statusCode == 304;
                final barColor = is304
                    ? Colors.orange
                    : (isSuccess ? Colors.teal : Colors.red);

                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '#${r.id} ${r.endpoint} [${r.statusCode}]',
                              style: const TextStyle(
                                  fontSize: 11, fontWeight: FontWeight.w500),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Text(
                            '${r.durationMs}ms | ${(r.responseBytes / 1024).toStringAsFixed(1)}KB',
                            style: const TextStyle(
                                fontSize: 10, fontFamily: 'monospace'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final totalW = constraints.maxWidth;
                          final leftPx = totalW * leftRatio;
                          final barW = math.max(12.0, totalW * widthRatio);

                          return Container(
                            height: 12,
                            width: totalW,
                            decoration: BoxDecoration(
                              color: Colors.grey.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(2),
                            ),
                            child: Stack(
                              children: [
                                Positioned(
                                  left: leftPx,
                                  width: math.min(barW, totalW - leftPx),
                                  top: 0,
                                  bottom: 0,
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: barColor,
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                    alignment: Alignment.center,
                                    child: Text(
                                      '${r.durationMs}ms',
                                      style: const TextStyle(
                                        fontSize: 8,
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

