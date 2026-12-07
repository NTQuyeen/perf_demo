import 'dart:convert';
import 'dart:developer' as developer;

/// Model đại diện cho một bản ghi Photo từ JSONPlaceholder API.
class Photo {
  final int id;
  final String title;
  final String url;
  final String thumbnailUrl;

  const Photo({
    required this.id,
    required this.title,
    this.url = '',
    this.thumbnailUrl = '',
  });

  factory Photo.fromJson(Map<String, dynamic> json) {
    final id = json['id'] as int;
    final serverUrl = json['url'] as String? ?? '';
    final serverThumb = json['thumbnailUrl'] as String? ?? '';

    return Photo(
      id: id,
      title: json['title'] as String? ?? 'Untitled',
      url: serverUrl,
      thumbnailUrl: serverThumb,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'url': url,
        'thumbnailUrl': thumbnailUrl,
      };

  /// Ảnh ảnh chụp thực tế độ phân giải gốc từ CDN server (Baseline - chưa tối ưu).
  String get fullUrl {
    if (url.isNotEmpty &&
        !url.contains('picsum.photos') &&
        !url.contains('via.placeholder.com')) {
      return url;
    }
    // Server CDN phân phối kho ảnh chụp thực tế 800x600 theo ID:
    final photoId = ((id - 1) % 132) + 1;
    return 'https://api.slingacademy.com/public/sample-photos/$photoId.jpeg';
  }

  /// Thumbnail ảnh chụp thực tế thu nhỏ từ server (Optimized - phù hợp ô hiển thị 96dp x DPR).
  String get thumbUrl {
    if (thumbnailUrl.isNotEmpty &&
        !thumbnailUrl.contains('picsum.photos') &&
        !thumbnailUrl.contains('via.placeholder.com')) {
      return thumbnailUrl;
    }
    // Server CDN phân phối thumbnail 300x300:
    final photoId = ((id - 1) % 132) + 1;
    return 'https://images.weserv.nl/?url=api.slingacademy.com/public/sample-photos/$photoId.jpeg&w=300&h=300&fit=cover';
  }

  /// Ước tính kích thước file mạng dự phòng khi socket buffer toàn bộ dữ liệu.
  int get estimatedFullBytes => 60 * 1024; // ~60 KB cho ảnh gốc JPEG 800x600
  int get estimatedThumbBytes => 14 * 1024; // ~14 KB cho ảnh thumbnail JPEG 300x300
}

/// Top-level function để giải mã JSON trên isolate thông qua `compute()`.
List<Photo> parsePhotos(String body) {
  developer.Timeline.startSync('parsePhotos');
  final List<dynamic> jsonList = jsonDecode(body) as List<dynamic>;
  final result = jsonList
      .map((item) => Photo.fromJson(item as Map<String, dynamic>))
      .toList();
  developer.Timeline.finishSync();
  return result;
}

