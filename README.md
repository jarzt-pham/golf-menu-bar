# ⛳ Golf Menu Bar

Mini game đánh golf 2D nằm ngay trên menu bar của macOS. Giữ chuột để canh lực, thả ra để vung gậy và đưa bóng vào lỗ.

![Preview](docs/preview.png)

Viết bằng Swift + AppKit trong một file duy nhất, không có dependency. App chạy ẩn khỏi Dock, chỉ hiện trên menu bar.

## Cách chơi

- **Giữ chuột trái** lên game: thanh lực chạy qua lại (xanh → vàng → đỏ), gậy kéo ngược ra sau.
- **Thả chuột**: gậy đánh bóng, bóng lăn chậm dần về phía lỗ.
- Bóng **lăn qua lỗ đủ chậm** thì rơi vào; lăn quá nhanh sẽ vượt qua lỗ. Khi đó gậy tự quay lại để đánh ngược về.
- Đánh ra khỏi mép: **+1 gậy**, bóng quay về vị trí cũ.
- Vào lỗ xong sẽ tự tạo lỗ mới ở vị trí ngẫu nhiên.
- **Chuột phải** (hoặc Ctrl+click): xem thống kê, chơi lỗ mới, thoát game.

## Cài đặt

Yêu cầu: macOS 12 trở lên và Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/jarzt-pham/golf-menu-bar.git
cd golf-menu-bar
./build.sh
open MenuGolf.app
```

Nếu muốn dùng lâu dài, copy vào Applications:

```bash
cp -R MenuGolf.app /Applications/
open /Applications/MenuGolf.app
```

Để game tự mở khi đăng nhập: **System Settings → General → Login Items → +** rồi chọn `MenuGolf.app`.

### Không thấy game trên menu bar?

- Nếu bạn dùng app quản lý menu bar (Ice, Bartender, Hidden Bar…), app đó có thể ẩn icon mới. Hãy kéo **MenuGolf** sang vùng hiển thị.
- Trên MacBook có notch, menu bar quá chật cũng có thể làm macOS ẩn bớt icon.

## Gỡ cài đặt

Chuột phải lên game → **Thoát**, rồi xoá `MenuGolf.app`.

## Tuỳ chỉnh độ khó

Các thông số nằm ở đầu class `GolfView` trong [`main.swift`](main.swift): `friction` (ma sát), `maxSpeed` (tốc độ tối đa), `captureSpeed` (tốc độ tối đa để bóng còn lọt lỗ), `powerCycle` (tốc độ thanh lực). Sửa xong thì chạy lại `./build.sh`.
