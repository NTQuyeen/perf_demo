# Mobile Performance Testing Lab (`perf_demo`)

Ứng dụng Flutter phục vụ nghiên cứu và kiểm thử định lượng cho đề tài:
**"Tối ưu hiệu năng tải và hiển thị dữ liệu trong ứng dụng di động"**.

Ứng dụng cung cấp môi trường đo lường công bằng (fair workload), cho phép so sánh trực tiếp giữa cấu hình **Baseline (Chưa tối ưu)** và **Optimized (Đã tối ưu)** cho từng kỹ thuật riêng lẻ, theo dõi các chỉ số hiệu năng theo thời gian thực và xuất dữ liệu báo cáo định dạng CSV.

---

## Tính năng chính

### 1. Phần 1: Hiệu năng tải dữ liệu (Data Loading Lab)
Đo lường và so sánh trên 2 tập dữ liệu:
- **150 items**: Đo thời gian hiển thị nội dung đầu tiên (First Content) và thời gian tải toàn bộ 150 items.
- **5.000 items**: Tải trọng nặng nhằm kiểm tra ảnh hưởng của **Isolate** và hiện tượng **UI Jank** (khựng khung hình).

So sánh giữa:
- **1A. Baseline (Chưa tối ưu):** Gửi **150/5.000 HTTP requests riêng biệt** (`/photos/1` .. `/photos/N`), parse JSON trực tiếp trên UI Isolate, không sử dụng cache, render eager (`Column`).
- **1B. Optimized (Đã tối ưu):** Phân trang (20 items/trang — chỉ 1 request ban đầu), parse JSON thông minh với `compute()` Isolate cho payload lớn (`>= 50KB`), lưu cache cục bộ bất đồng bộ (không chặn UI) bằng `SharedPreferences` (TTL 2 phút), hỗ trợ bật/tắt từng kỹ thuật độc lập (Ablation) và chạy trung vị 5 lần (5-Trial Median).

### 2. Phần 2: Hiệu năng hiển thị hình ảnh (Image Rendering Lab)
Đo lường trên cùng tập **100 hình ảnh** (cùng một CDN để loại bỏ biến nhiễu máy chủ) qua 2 kịch bản (Workload 1: Viewport ban đầu; Workload 2: Cuộn qua toàn bộ 100 ảnh):
- **2A. Baseline (Chưa tối ưu):** Tải ảnh gốc kích thước lớn (`800x600`), không resize khi decode, không disk cache, eager rendering.
- **2B. Optimized (Đã tối ưu):** Sử dụng thumbnail (`300x300`), tối ưu giải mã với `ResizeImage`, disk cache với `CachedNetworkImage`, và lazy rendering bằng `ListView.builder`.

### 3. Phần 3: Đối chiếu định lượng & Xuất báo cáo
- **Bảng đối chiếu Baseline vs Optimized:** Tổng hợp kết quả benchmark giữa các lần chạy.
- **Xuất CSV:** Cho phép xuất số liệu phục vụ vẽ biểu đồ và viết báo cáo nghiên cứu.
- **Quản lý Cache:** Nút xóa sạch toàn bộ cache (Data + Disk + RAM) để đảm bảo các phép đo Cold Start công bằng.

---

## Cấu trúc thư mục

```text
lib/
├── main.dart                         # Điểm khởi chạy ứng dụng (Material 3, Light/Dark theme)
├── models/
│   ├── benchmark_result.dart         # Mô hình dữ liệu kết quả benchmark
│   ├── network_record.dart           # Ghi nhận lịch sử và thời gian HTTP request
│   └── photo.dart                    # Mô hình dữ liệu hình ảnh
├── screens/
│   ├── home_screen.dart              # Màn hình chính điều hướng các phòng thí nghiệm
│   ├── data_loading_lab.dart         # Phòng thí nghiệm tải dữ liệu (Phần 1)
│   ├── image_rendering_lab.dart      # Phòng thí nghiệm hiển thị hình ảnh (Phần 2)
│   └── comparison_screen.dart        # Bảng so sánh định lượng & xuất CSV (Phần 3)
├── services/
│   ├── cache_manager.dart            # Quản lý và xóa cache (SharedPreferences, Disk, RAM)
│   ├── memory_monitor.dart           # Theo dõi mức sử dụng bộ nhớ
│   ├── network_monitor.dart          # Ghi log và thống kê lưu lượng mạng
│   └── perf_monitor.dart             # Đo Frame Timing, FPS và Jank
└── widgets/
    ├── metrics_cards.dart            # Thẻ hiển thị các chỉ số hiệu năng
    ├── network_timeline.dart         # Biểu đồ timeline các request mạng
    └── tracked_image.dart            # Widget ảnh có theo dõi thời gian tải/decode
```

---

## Công nghệ & Thư viện sử dụng

- **Flutter & Dart** (`sdk: ^3.10.0`)
- [`http`](https://pub.dev/packages/http): Gửi yêu cầu HTTP tải dữ liệu
- [`cached_network_image`](https://pub.dev/packages/cached_network_image) & [`flutter_cache_manager`](https://pub.dev/packages/flutter_cache_manager): Quản lý cache hình ảnh trên ổ đĩa
- [`shared_preferences`](https://pub.dev/packages/shared_preferences): Lưu trữ cache dữ liệu cục bộ

---

## Hướng dẫn cài đặt & Chạy ứng dụng

### Yêu cầu môi trường
- [Flutter SDK](https://docs.flutter.dev/get-started/install) (Dart SDK `^3.10.0`)
- Thiết bị Android/iOS thật hoặc máy ảo (Emulator/Simulator)

### Các bước chạy

1. **Clone repository:**
   ```bash
   git clone https://github.com/NTQuyeen/perf_demo.git
   cd perf_demo
   ```

2. **Cài đặt dependencies:**
   ```bash
   flutter pub get
   ```

3. **Chạy ứng dụng:**
   - Chế độ phát triển (Debug Mode):
     ```bash
     flutter run
     ```
   - **Khuyến nghị khi đo hiệu năng — Chế độ Profile Mode trên thiết bị thật:**
     ```bash
     flutter run --profile
     ```
     > Chạy ở `Profile Mode` trên thiết bị thật giúp thu được số liệu **Frame Timing**, **Jank**, **RAM** và **CPU/GPU** sát thực tế nhất (Debug Mode có overhead lớn nên không phù hợp để đo benchmark).

### Chạy kiểm thử (Testing)
```bash
flutter test
```
