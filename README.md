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
- **Chuột phải** (hoặc Ctrl+click): xem thống kê, đổi chế độ, chơi lỗ mới, thoát game.

### Par và thống kê

Mỗi lỗ có **par** (số gậy chuẩn), hiện lên lúc bắt đầu lỗ và trong menu. Par bằng số cú lăn full lực cần để tới lỗ cộng 1 cú cuối, cộng thêm 1 nếu có vật cản: Classic là par 2, Advanced par 3, Long trail par 3–5.

Vào lỗ xong, game báo kết quả theo par: **Eagle** (−2), **Birdie** (−1), **Par**, **Bogey** (+1), **Double bogey** (+2)…

Mỗi chế độ có thống kê riêng và được lưu lại khi thoát game: số lỗ đã chơi, trung bình gậy, tổng điểm so với par, kết quả tốt nhất và số hole in one. Muốn chơi lại từ đầu thì chọn **Xoá thống kê** trong menu.

## Chế độ chơi

Đổi chế độ trong menu chuột phải. Game nhớ chế độ đã chọn cho lần mở sau.

| Chế độ | Mô tả |
| --- | --- |
| **Classic** | Sân vừa khung menu bar, có thể vào lỗ chỉ với 1 gậy. |
| **Long trail** | Sân dài gấp 2–4 lần, cần nhiều gậy. Camera cuộn theo bóng, góc trên hiển thị `◀ 120m` để chỉ hướng và khoảng cách tới lỗ. |
| **Advanced** | Mỗi lỗ có đúng một vật cản ngẫu nhiên:<br>🪨 **Đá**: lăn chậm vào thì bóng dội ngược lại, đủ nhanh thì bóng nảy qua. Đánh bổng phải bay cao hơn đỉnh đá, nếu không sẽ đập vào đá.<br>⛰️ **Dốc**: lên dốc bị chậm lại, không đủ lực thì lăn ngược về, qua đỉnh thì xuống dốc nhanh hơn. |

![Modes](docs/modes.png)

### Đánh bổng

Ở mọi chế độ, bên phải game có một nút nhỏ để chọn kiểu đánh: **đường thẳng = lăn**, **đường cong = bổng**. Bấm nút để đổi kiểu.

Khi đánh bổng:

1. **Giữ chuột** trên sân để canh lực như bình thường.
2. Trong lúc giữ, **kéo chuột lên/xuống** để nâng hoặc hạ góc bay (15°–75°). Góc hiện cạnh thanh lực, kèm các chấm cho thấy đường bóng bay lên.
3. **Thả chuột** để đánh.

| Góc | Kết quả (lực 100%) |
| --- | --- |
| Thấp (~20°) | Bay thấp, chạm đất nảy nhẹ rồi lăn xa. Khó kiểm soát (~300pt). |
| 45° | Bay xa nhất, nảy 2 nhịp rồi lăn thêm một đoạn ngắn (~385pt). |
| Cao (~70°) | Bay cao, nảy vài nhịp rồi dừng gần chỗ rơi. Chính xác nhất (~240pt). |

Mỗi lần chạm đất, bóng mất bớt tốc độ ngang (`landingGrip`) và nảy lên thấp hơn (`landingBounce`), đến khi đủ yếu thì lăn tiếp.

So sánh: cú lăn full lực đi khoảng 240pt.

![Đánh bổng](docs/loft.png)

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

Các thông số nằm ở đầu class `GolfView` trong [`main.swift`](main.swift): `friction` (ma sát), `maxSpeed` (tốc độ tối đa), `captureSpeed` (tốc độ tối đa để bóng còn lọt lỗ), `powerCycle` (tốc độ thanh lực), `slopeGravity` (độ khó của dốc), `hopSpeed` (tốc độ cần để nảy qua đá), `landingGrip` / `landingBounce` (bóng bổng chạm đất còn lăn/nảy bao nhiêu). Sửa xong thì chạy lại `./build.sh`.
