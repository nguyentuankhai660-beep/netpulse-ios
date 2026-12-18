# NetPulse (iOS SideStore Edition)

- **Bundle ID**: `com.sidestore.netpulse`
- **Target**: Single-target iOS 16.0+ (Zero paid entitlements, SideStore free cert compatible)
- **Built via**: GitHub Actions (`macos-latest` + `xcodegen`)

## Hướng dẫn build IPA ngay trên iPhone (Không cần PC)

1. Tạo một Repository mới trên GitHub (Public hoặc Private đều được).
2. Upload toàn bộ nội dung bên trong thư mục giải nén từ file ZIP này lên nhánh `main` (đảm bảo giữ nguyên thư mục `.github/workflows/build-ipa.yml`, `project.yml`, và `Sources/`).
3. Trên trình duyệt Safari, vào tab **Actions** của repo -> chọn **Build Unsigned IPA (NetPulse)** -> bấm **Run workflow**.
4. Chờ khoảng 2–4 phút cho tới khi dấu tích xanh hiện lên, kéo xuống phần **Artifacts** và tải về `NetPulse-unsigned-ipa.zip`.
5. Giải nén trong app **Tệp (Files)** để lấy `NetPulse-unsigned.ipa`, sau đó chia sẻ sang **SideStore** để ký và cài đặt!
