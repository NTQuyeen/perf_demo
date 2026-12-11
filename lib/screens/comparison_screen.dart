import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/benchmark_result.dart';

/// Màn hình so sánh định lượng kết quả đo giữa Baseline và Optimized theo từng kịch bản và workload riêng biệt.
class ComparisonScreen extends StatefulWidget {
  const ComparisonScreen({super.key});

  @override
  State<ComparisonScreen> createState() => _ComparisonScreenState();
}

class _ComparisonScreenState extends State<ComparisonScreen> {
  final BenchmarkRepository _repo = BenchmarkRepository.instance;

  String _selectedDataScenario = 'scenarioA';
  String _selectedImageWorkload = 'viewport';

  String _formatDiff(
    num? baseline,
    num? optimized, {
    bool lowerIsBetter = true,
  }) {
    if (baseline == null || optimized == null) return '-';
    if (baseline == 0) {
      return optimized == 0 ? '0.0%' : '-';
    }
    final diff = ((optimized - baseline) / baseline) * 100.0;
    final sign = diff > 0 ? '+' : '';
    final formatted = '$sign${diff.toStringAsFixed(1)}%';

    final isImprovement = lowerIsBetter ? diff < 0 : diff > 0;
    return '$formatted (${isImprovement ? "Tốt hơn" : "Kém hơn"})';
  }

  void _exportCsv(BuildContext context) {
    final csv = _repo.exportCsv();
    Clipboard.setData(ClipboardData(text: csv));

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Báo cáo Benchmark (CSV)'),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: SelectableText(
              csv,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Đóng'),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.copy, size: 16),
            label: const Text('Sao chép vào Clipboard'),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: csv));
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Đã sao chép báo cáo CSV vào Clipboard'),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bảng so sánh định lượng'),
        actions: [
          IconButton(
            icon: const Icon(Icons.download),
            tooltip: 'Xuất CSV',
            onPressed: () => _exportCsv(context),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // 1. DATA LOADING LAB COMPARISON
          _buildSectionHeader('1. Data Loading Lab'),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(
                value: 'scenarioA',
                label: Text(
                  'Kịch bản A (First Content)',
                  style: TextStyle(fontSize: 11),
                ),
              ),
              ButtonSegment(
                value: 'scenarioB',
                label: Text(
                  'Kịch bản B (150 items)',
                  style: TextStyle(fontSize: 11),
                ),
              ),
              ButtonSegment(
                value: 'scenarioC',
                label: Text(
                  'Kịch bản C (5.000 items)',
                  style: TextStyle(fontSize: 11),
                ),
              ),
            ],
            selected: {_selectedDataScenario},
            onSelectionChanged: (val) {
              setState(() => _selectedDataScenario = val.first);
            },
          ),
          const SizedBox(height: 8),
          _buildDataTable(),
          const SizedBox(height: 24),

          // 2. IMAGE RENDERING LAB COMPARISON
          _buildSectionHeader('2. Image Rendering Lab'),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(
                value: 'viewport',
                label: Text(
                  'Workload 1: Viewport',
                  style: TextStyle(fontSize: 11),
                ),
              ),
              ButtonSegment(
                value: 'fullDataset',
                label: Text(
                  'Workload 2: Cuộn 100 Ảnh',
                  style: TextStyle(fontSize: 11),
                ),
              ),
            ],
            selected: {_selectedImageWorkload},
            onSelectionChanged: (val) {
              setState(() => _selectedImageWorkload = val.first);
            },
          ),
          const SizedBox(height: 8),
          _buildImageTable(),
          const SizedBox(height: 24),

          // Export Button
          FilledButton.icon(
            icon: const Icon(Icons.file_download),
            label: const Text('Xem và Xuất Dữ liệu Báo cáo CSV'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
            ),
            onPressed: () => _exportCsv(context),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            icon: const Icon(Icons.delete_outline),
            label: const Text('Xóa toàn bộ kết quả benchmark đã lưu'),
            onPressed: () {
              setState(() {
                _repo.resetAll();
              });
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Đã reset toàn bộ kết quả benchmark'),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Text(
      title,
      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
    );
  }

  Widget _buildDataTable() {
    final base = _repo.getDataResult('baseline', _selectedDataScenario);
    final opt = _repo.getDataResult('optimized', _selectedDataScenario);

    String fmt(num? val, [String unit = '']) =>
        val != null ? '$val$unit' : 'N/A';
    String fmtKb(num? bytes) =>
        bytes != null ? '${(bytes / 1024).toStringAsFixed(1)} KB' : 'N/A';

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: Theme.of(context).dividerColor),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
            columnSpacing: 14,
            horizontalMargin: 12,
            columns: const [
              DataColumn(
                label: Text(
                  'Chỉ số',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              DataColumn(
                label: Text(
                  'Baseline',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                numeric: true,
              ),
              DataColumn(
                label: Text(
                  'Optimized',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                numeric: true,
              ),
              DataColumn(
                label: Text(
                  'Chênh lệch (Delta)',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ],
            rows: [
              DataRow(
                cells: [
                  const DataCell(Text('Số lượt đo (Trials)')),
                  DataCell(Text(base != null ? '${base.trialIndex}' : 'N/A')),
                  DataCell(Text(opt != null ? '${opt.trialIndex}' : 'N/A')),
                  DataCell(
                    Text(
                      (base != null && base.trialIndex >= 5 && opt != null && opt.trialIndex >= 5)
                          ? 'Chuẩn Median'
                          : 'Chạy 5 lần để chuẩn hóa',
                    ),
                  ),
                ],
              ),
              if (_selectedDataScenario == 'scenarioA') ...[
                DataRow(
                  cells: [
                    const DataCell(Text('First Content Time')),
                    DataCell(Text(fmt(base?.firstContentTimeMs, ' ms'))),
                    DataCell(Text(fmt(opt?.firstContentTimeMs, ' ms'))),
                    DataCell(
                      Text(
                        _formatDiff(
                          base?.firstContentTimeMs,
                          opt?.firstContentTimeMs,
                        ),
                      ),
                    ),
                  ],
                ),
                DataRow(
                  cells: [
                    const DataCell(Text('Initial Network Bytes')),
                    DataCell(Text(fmtKb(base?.initialNetworkBytes))),
                    DataCell(Text(fmtKb(opt?.initialNetworkBytes))),
                    DataCell(
                      Text(
                        _formatDiff(
                          base?.initialNetworkBytes,
                          opt?.initialNetworkBytes,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              if (_selectedDataScenario == 'scenarioB') ...[
                DataRow(
                  cells: [
                    const DataCell(Text('Full Dataset Time')),
                    DataCell(Text(fmt(base?.fullDatasetTimeMs, ' ms'))),
                    DataCell(Text(fmt(opt?.fullDatasetTimeMs, ' ms'))),
                    DataCell(
                      Text(
                        _formatDiff(
                          base?.fullDatasetTimeMs,
                          opt?.fullDatasetTimeMs,
                        ),
                      ),
                    ),
                  ],
                ),
                DataRow(
                  cells: [
                    const DataCell(Text('Total Network Bytes')),
                    DataCell(Text(fmtKb(base?.totalNetworkBytes))),
                    DataCell(Text(fmtKb(opt?.totalNetworkBytes))),
                    DataCell(
                      Text(
                        _formatDiff(
                          base?.totalNetworkBytes,
                          opt?.totalNetworkBytes,
                        ),
                      ),
                    ),
                  ],
                ),
                DataRow(
                  cells: [
                    const DataCell(Text('Request Count')),
                    DataCell(Text(fmt(base?.totalRequests))),
                    DataCell(Text(fmt(opt?.totalRequests))),
                    DataCell(
                      Text(
                        _formatDiff(
                          base?.totalRequests,
                          opt?.totalRequests,
                          lowerIsBetter: true,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              if (_selectedDataScenario == 'scenarioC') ...[
                DataRow(
                  cells: [
                    const DataCell(Text('Worst Frame (Khung chậm nhất)')),
                    DataCell(
                      Text(
                        base != null
                            ? '${base.worstFrameMs.toStringAsFixed(1)} ms'
                            : 'N/A',
                      ),
                    ),
                    DataCell(
                      Text(
                        opt != null
                            ? '${opt.worstFrameMs.toStringAsFixed(1)} ms'
                            : 'N/A',
                      ),
                    ),
                    DataCell(
                      Text(_formatDiff(base?.worstFrameMs, opt?.worstFrameMs)),
                    ),
                  ],
                ),
                DataRow(
                  cells: [
                    const DataCell(Text('Jank % (Khung hình giật)')),
                    DataCell(
                      Text(
                        base != null
                            ? '${base.jankPercent.toStringAsFixed(1)}%'
                            : 'N/A',
                      ),
                    ),
                    DataCell(
                      Text(
                        opt != null
                            ? '${opt.jankPercent.toStringAsFixed(1)}%'
                            : 'N/A',
                      ),
                    ),
                    DataCell(
                      Text(_formatDiff(base?.jankPercent, opt?.jankPercent)),
                    ),
                  ],
                ),
              ],
              DataRow(
                cells: [
                  const DataCell(Text('JSON Parse Time')),
                  DataCell(Text(fmt(base?.jsonParseTimeMs, ' ms'))),
                  DataCell(Text(fmt(opt?.jsonParseTimeMs, ' ms'))),
                  DataCell(
                    Text(
                      _formatDiff(base?.jsonParseTimeMs, opt?.jsonParseTimeMs),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
  }

  Widget _buildImageTable() {
    final base = _repo.getImageResult('baseline', _selectedImageWorkload);
    final opt = _repo.getImageResult('optimized', _selectedImageWorkload);

    String fmt(num? val, [String unit = '']) =>
        val != null ? '$val$unit' : 'N/A';
    String fmtMb(num? bytes) => bytes != null
        ? '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB'
        : 'N/A';

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: Theme.of(context).dividerColor),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
            columnSpacing: 14,
            horizontalMargin: 12,
            columns: const [
              DataColumn(
                label: Text(
                  'Chỉ số',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              DataColumn(
                label: Text(
                  'Baseline',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                numeric: true,
              ),
              DataColumn(
                label: Text(
                  'Optimized',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                numeric: true,
              ),
              DataColumn(
                label: Text(
                  'Chênh lệch (Delta)',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ],
            rows: [
              DataRow(
                cells: [
                  const DataCell(Text('Số lượt đo (Trials)')),
                  DataCell(Text(base != null ? '${base.trialIndex}' : 'N/A')),
                  DataCell(Text(opt != null ? '${opt.trialIndex}' : 'N/A')),
                  DataCell(
                    Text(
                      (base != null && base.trialIndex >= 5 && opt != null && opt.trialIndex >= 5)
                          ? 'Chuẩn Median'
                          : 'Chạy 5 lần để chuẩn hóa',
                    ),
                  ),
                ],
              ),
              DataRow(
                cells: [
                  const DataCell(Text('First Image Time')),
                  DataCell(Text(fmt(base?.firstImageTimeMs, ' ms'))),
                  DataCell(Text(fmt(opt?.firstImageTimeMs, ' ms'))),
                  DataCell(
                    Text(
                      _formatDiff(
                        base?.firstImageTimeMs,
                        opt?.firstImageTimeMs,
                      ),
                    ),
                  ),
                ],
              ),
              DataRow(
                cells: [
                  DataCell(
                    Text(
                      _selectedImageWorkload == 'viewport'
                          ? 'Viewport Load Time'
                          : 'Full Workload Time (100 ảnh)',
                    ),
                  ),
                  DataCell(Text(fmt(base?.fullWorkloadTimeMs, ' ms'))),
                  DataCell(Text(fmt(opt?.fullWorkloadTimeMs, ' ms'))),
                  DataCell(
                    Text(
                      _formatDiff(
                        base?.fullWorkloadTimeMs,
                        opt?.fullWorkloadTimeMs,
                      ),
                    ),
                  ),
                ],
              ),
              DataRow(
                cells: [
                  const DataCell(Text('Network Bytes')),
                  DataCell(Text(fmtMb(base?.networkBytes))),
                  DataCell(Text(fmtMb(opt?.networkBytes))),
                  DataCell(
                    Text(_formatDiff(base?.networkBytes, opt?.networkBytes)),
                  ),
                ],
              ),
              DataRow(
                cells: [
                  const DataCell(Text('Decoded Bitmaps')),
                  DataCell(Text(fmtMb(base?.decodedBytes))),
                  DataCell(Text(fmtMb(opt?.decodedBytes))),
                  DataCell(
                    Text(_formatDiff(base?.decodedBytes, opt?.decodedBytes)),
                  ),
                ],
              ),
              DataRow(
                cells: [
                  const DataCell(Text('Avg Build Time')),
                  DataCell(
                    Text(
                      base != null
                          ? '${base.avgBuildMs.toStringAsFixed(2)} ms'
                          : 'N/A',
                    ),
                  ),
                  DataCell(
                    Text(
                      opt != null
                          ? '${opt.avgBuildMs.toStringAsFixed(2)} ms'
                          : 'N/A',
                    ),
                  ),
                  DataCell(
                    Text(_formatDiff(base?.avgBuildMs, opt?.avgBuildMs)),
                  ),
                ],
              ),
              DataRow(
                cells: [
                  const DataCell(Text('Avg Raster Time')),
                  DataCell(
                    Text(
                      base != null
                          ? '${base.avgRasterMs.toStringAsFixed(2)} ms'
                          : 'N/A',
                    ),
                  ),
                  DataCell(
                    Text(
                      opt != null
                          ? '${opt.avgRasterMs.toStringAsFixed(2)} ms'
                          : 'N/A',
                    ),
                  ),
                  DataCell(
                    Text(_formatDiff(base?.avgRasterMs, opt?.avgRasterMs)),
                  ),
                ],
              ),
              DataRow(
                cells: [
                  const DataCell(Text('Worst Frame (DevTools)')),
                  DataCell(
                    Text(
                      base != null
                          ? '${base.worstFrameMs.toStringAsFixed(1)} ms'
                          : 'N/A',
                    ),
                  ),
                  DataCell(
                    Text(
                      opt != null
                          ? '${opt.worstFrameMs.toStringAsFixed(1)} ms'
                          : 'N/A',
                    ),
                  ),
                  DataCell(
                    Text(_formatDiff(base?.worstFrameMs, opt?.worstFrameMs)),
                  ),
                ],
              ),
              DataRow(
                cells: [
                  const DataCell(Text('Jank % (DevTools)')),
                  DataCell(
                    Text(
                      base != null
                          ? '${base.jankPercent.toStringAsFixed(1)}%'
                          : 'N/A',
                    ),
                  ),
                  DataCell(
                    Text(
                      opt != null
                          ? '${opt.jankPercent.toStringAsFixed(1)}%'
                          : 'N/A',
                    ),
                  ),
                  DataCell(
                    Text(_formatDiff(base?.jankPercent, opt?.jankPercent)),
                  ),
                ],
              ),
              DataRow(
                cells: [
                  const DataCell(Text('ImageCache Memory')),
                  DataCell(
                    Text(
                      base != null
                          ? '${base.imageCacheMb.toStringAsFixed(2)} MB'
                          : 'N/A',
                    ),
                  ),
                  DataCell(
                    Text(
                      opt != null
                          ? '${opt.imageCacheMb.toStringAsFixed(2)} MB'
                          : 'N/A',
                    ),
                  ),
                  DataCell(
                    Text(_formatDiff(base?.imageCacheMb, opt?.imageCacheMb)),
                  ),
                ],
              ),
              DataRow(
                cells: [
                  const DataCell(Text('Process RSS (OS)')),
                  DataCell(
                    Text(
                      base?.processRssMb != null
                          ? '${base!.processRssMb!.toStringAsFixed(1)} MB'
                          : 'N/A',
                    ),
                  ),
                  DataCell(
                    Text(
                      opt?.processRssMb != null
                          ? '${opt!.processRssMb!.toStringAsFixed(1)} MB'
                          : 'N/A',
                    ),
                  ),
                  DataCell(
                    Text(_formatDiff(base?.processRssMb, opt?.processRssMb)),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
  }
}
