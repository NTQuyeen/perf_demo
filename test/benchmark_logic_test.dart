import 'package:flutter_test/flutter_test.dart';
import 'package:perf_demo/models/benchmark_result.dart';
import 'package:perf_demo/models/photo.dart';

void main() {
  group('BenchmarkResult median & repository logic', () {
    tearDown(() {
      BenchmarkRepository.instance.resetAll();
    });

    test('computeMedian preserves valid 0 ms values instead of turning them null', () {
      final median = DataBenchmarkMetric.computeMedian(const [
        DataBenchmarkMetric(
          trialIndex: 1,
          firstContentTimeMs: 0,
          fullDatasetTimeMs: 0,
          initialNetworkBytes: 0,
          totalNetworkBytes: 0,
          totalRequests: 0,
          jsonParseTimeMs: 0,
          cacheStatus: 'From Cache',
        ),
        DataBenchmarkMetric(
          trialIndex: 2,
          firstContentTimeMs: 0,
          fullDatasetTimeMs: 0,
          initialNetworkBytes: 0,
          totalNetworkBytes: 0,
          totalRequests: 0,
          jsonParseTimeMs: 0,
          cacheStatus: 'From Cache',
        ),
      ]);

      expect(median.firstContentTimeMs, 0);
      expect(median.fullDatasetTimeMs, 0);
      expect(median.jsonParseTimeMs, 0);
    });

    test('ImageBenchmarkMetric.computeMedian preserves valid 0 ms values', () {
      final median = ImageBenchmarkMetric.computeMedian(const [
        ImageBenchmarkMetric(
          trialIndex: 1,
          firstImageTimeMs: 0,
          fullWorkloadTimeMs: 0,
          networkBytes: 0,
          decodedBytes: 1024,
          avgBuildMs: 2.0,
          avgRasterMs: 3.0,
          jankPercent: 0.0,
          imageCacheMb: 1.5,
        ),
      ]);

      expect(median.firstImageTimeMs, 0);
      expect(median.fullWorkloadTimeMs, 0);
      expect(median.networkBytes, 0);
    });

    test('BenchmarkRepository protects 5-trial Median from casual 1-trial overwrite', () {
      const fiveTrial = DataBenchmarkMetric(
        trialIndex: 5,
        firstContentTimeMs: 120,
        initialNetworkBytes: 4000,
        totalNetworkBytes: 4000,
        totalRequests: 1,
        cacheStatus: 'Median (5 trials)',
      );
      const oneTrial = DataBenchmarkMetric(
        trialIndex: 1,
        firstContentTimeMs: 999,
        initialNetworkBytes: 4000,
        totalNetworkBytes: 4000,
        totalRequests: 1,
        cacheStatus: 'From Network',
      );

      BenchmarkRepository.instance.saveDataResult('optimized', 'scenarioA', fiveTrial);
      BenchmarkRepository.instance.saveDataResult('optimized', 'scenarioA', oneTrial);

      final saved = BenchmarkRepository.instance.getDataResult('optimized', 'scenarioA');
      expect(saved?.trialIndex, 5);
      expect(saved?.firstContentTimeMs, 120);
    });

    test('exportCsv outputs clean numeric cells without inline units', () {
      BenchmarkRepository.instance.saveImageResult(
        'baseline',
        'viewport',
        const ImageBenchmarkMetric(
          trialIndex: 5,
          firstImageTimeMs: 250,
          fullWorkloadTimeMs: 900,
          networkBytes: 500000,
          decodedBytes: 2000000,
          avgBuildMs: 4.25,
          avgRasterMs: 8.5,
          jankPercent: 12.5,
          worstFrameMs: 28.4,
          imageCacheMb: 12.34,
          processRssMb: 145.67,
        ),
      );

      final csv = BenchmarkRepository.instance.exportCsv();
      expect(csv, contains('Worst Frame,28.4,N/A,ms,'));
      expect(csv, contains('Jank Percentage,12.5,N/A,%,'));
      expect(csv, isNot(contains('28.4 ms')));
      expect(csv, isNot(contains('12.5%')));
    });

    test('Photo fullUrl and thumbUrl use the same CDN host to avoid latency bias', () {
      const photo = Photo(id: 1, title: 'Sample');
      final fullUri = Uri.parse(photo.fullUrl);
      final thumbUri = Uri.parse(photo.thumbUrl);

      expect(fullUri.host, thumbUri.host);
      expect(photo.fullUrl, contains('w=800&h=600'));
      expect(photo.thumbUrl, contains('w=300&h=300'));
    });
  });
}
