import 'package:flutter/material.dart';

/// Widget hiển thị ảnh được tích hợp bộ theo dõi vòng đời ImageStream:
/// - Ghi nhận thời điểm yêu cầu (onRequested).
/// - Ghi nhận thời điểm giải mã xong kèm kích thước bitmap (onLoaded).
/// - Ghi nhận tiến độ tải mạng (onNetworkBytes).
/// - Ghi nhận lỗi tải ảnh (onError).
/// Không tạo side-effect trong hàm build().
class TrackedImage extends StatefulWidget {
  final ImageProvider provider;
  final double size;
  final int? estimatedNetworkBytes;

  /// Chỉ bật fallback ước lượng dung lượng mạng khi không có Disk Cache WARM hit.
  /// Nếu ảnh được đọc từ Disk Cache (`CachedNetworkImageProvider`), quá trình đọc là
  /// bất đồng bộ và không phát `onChunk` -> lưu lượng mạng thực tế là 0 bytes.
  final bool allowEstimatedFallback;
  final VoidCallback onRequested;
  final void Function(int decodedBytes) onLoaded;
  final void Function(int bytes) onNetworkBytes;
  final VoidCallback onError;

  const TrackedImage({
    super.key,
    required this.provider,
    required this.size,
    this.estimatedNetworkBytes,
    this.allowEstimatedFallback = true,
    required this.onRequested,
    required this.onLoaded,
    required this.onNetworkBytes,
    required this.onError,
  });

  @override
  State<TrackedImage> createState() => _TrackedImageState();
}

class _TrackedImageState extends State<TrackedImage> {
  ImageStream? _imageStream;
  late final ImageStreamListener _streamListener;
  bool _isReported = false;
  int _lastCumulativeBytes = 0;

  @override
  void initState() {
    super.initState();
    widget.onRequested();

    _streamListener = ImageStreamListener(
      _handleImageLoaded,
      onChunk: _handleChunk,
      onError: _handleError,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _subscribeToStream();
  }

  @override
  void didUpdateWidget(TrackedImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.provider != widget.provider) {
      _isReported = false;
      _lastCumulativeBytes = 0;
      _subscribeToStream();
    }
  }

  void _subscribeToStream() {
    final newStream = widget.provider.resolve(createLocalImageConfiguration(context));
    if (newStream.key == _imageStream?.key) return;

    _imageStream?.removeListener(_streamListener);
    _imageStream = newStream..addListener(_streamListener);
  }

  void _handleImageLoaded(ImageInfo info, bool synchronousCall) {
    if (_isReported) return;
    _isReported = true;

    // Chỉ fallback ước lượng dung lượng khi chắc chắn tải từ mạng (không phải Disk Cache hit):
    if (widget.allowEstimatedFallback &&
        !synchronousCall &&
        _lastCumulativeBytes == 0 &&
        widget.estimatedNetworkBytes != null &&
        widget.estimatedNetworkBytes! > 0) {
      widget.onNetworkBytes(widget.estimatedNetworkBytes!);
    }

    // Kích thước giải mã trong bộ nhớ đồ họa: width * height * 4 bytes (RGBA8888)
    final int decodedBytes = info.sizeBytes;
    widget.onLoaded(decodedBytes);
  }

  void _handleChunk(ImageChunkEvent event) {
    final delta = event.cumulativeBytesLoaded - _lastCumulativeBytes;
    _lastCumulativeBytes = event.cumulativeBytesLoaded;
    if (delta > 0) {
      widget.onNetworkBytes(delta);
    }
  }

  void _handleError(Object error, StackTrace? stackTrace) {
    if (_isReported) return;
    _isReported = true;
    widget.onError();
  }

  @override
  void dispose() {
    _imageStream?.removeListener(_streamListener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;

    return SizedBox(
      width: size,
      height: size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image(
          image: widget.provider,
          width: size,
          height: size,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
            if (wasSynchronouslyLoaded || frame != null) return child;
            return Container(
              color: Colors.grey.shade300,
              child: const Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            );
          },
          errorBuilder: (context, error, stackTrace) {
            return Container(
              color: Colors.red.shade100,
              child: const Icon(Icons.broken_image, color: Colors.red),
            );
          },
        ),
      ),
    );
  }
}

