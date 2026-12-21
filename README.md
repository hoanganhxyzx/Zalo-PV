# iOSVN · Zalo PV

Bộ công cụ bán hàng cho Zalo trên iPhone: một dylib (`ZaloTweak/`) tiêm vào IPA Zalo gốc, thêm Sổ khách, mẫu trả lời nhanh, lịch hẹn, chống thu hồi, chặn quảng cáo, tải Story/video, xem Story ẩn danh, ghi âm cuộc gọi và tự trả lời khi vắng.

Ứng dụng riêng "PV Sổ khách" trước đây đã được gỡ khỏi kho mã; Sổ khách nay nằm ngay trong Zalo PV.

Bản quyền © 2026 iOSVN ([iosvn.com.vn](https://iosvn.com.vn)). Phát hành theo giấy phép **GNU GPL phiên bản 3** — xem mục [Giấy phép và bản quyền](#giấy-phép-và-bản-quyền).

## Tính năng

Đều bật/tắt được trong menu Zalo PV:

- **Bán hàng:** Sổ khách (tên, SĐT, nhãn, ghi chú, đơn hàng, lịch hẹn có nhắc), lưu người đang chat vào sổ, mẫu trả lời nhanh có `{tên}` chèn thẳng vào ô chat, xuất/nhập sao lưu JSON.
- **Chống thu hồi:** giữ bản sao tin nhận trong 48 giờ; khi người gửi thu hồi, nội dung gốc hiện ngay trong bong bóng chat (màu cam) và được lưu vào danh sách riêng.
- **Chặn quảng cáo:** không tải tin "Được tài trợ" ở danh sách chat, quảng cáo Nhật ký và Story quảng cáo; ẩn banner khuyến mãi, quảng cáo kênh Video.
- **Tải Story, ảnh, video:** nút ⬇︎ trên màn xem toàn màn hình; mở khoá nút Lưu có sẵn của Zalo cho Story/Nhật ký của người khác.
- **Gửi ảnh, video nguyên độ phân giải:** không để Zalo nén khi gửi.
- **Mở link bằng Safari:** link web ngoài mở thẳng bằng Safari thay vì trình duyệt trong Zalo.
- **Xem Story ẩn danh:** không gửi lượt xem.
- **Ghi âm cuộc gọi:** tự ghi khi cuộc gọi kết nối, có 2 tiếng bíp báo cho đầu bên kia; nghe, chia sẻ, vuốt để xoá nhanh.
- **Tự trả lời khi vắng:** trả lời tin 1-1 khi Zalo chạy nền, theo từ khoá hoặc tin vắng mặt, mỗi người một lần trong khoảng chờ.

**Mở menu:** nút bánh răng nhỏ ở tab Cá nhân, thẻ "Zalo PV Business" đầu màn Cài đặt, giữ lâu thanh tab, hoặc chạm 2 lần bằng 3 ngón. Trong khung chat có nút cặp hồ sơ nhỏ để gửi mẫu và lưu khách.

**Cài đặt:** ký lại `Zalo-PV.ipa` (Zalo gốc 26.12.02.1 đã giải mã + `ZaloPV.dylib`) bằng công cụ ký của bạn. Bản dùng mã gói gốc `vn.com.vng.zingalo` nên sẽ thay Zalo App Store — hãy sao lưu tin nhắn trước.

**Build dylib:** cần [Theos](https://theos.dev). Trong `ZaloTweak/` chạy `make FINALPACKAGE=1`, rồi tiêm bằng [cyan](https://github.com/asdfzxcvbn/pyzule-rw):
`cyan -i Zalo.ipa -o Zalo-PV.ipa -f .theos/obj/ZaloPV.dylib -n "Zalo PV Biz" -k icon.png -s`. Chi tiết kỹ thuật (các lớp/hàm Zalo được hook) ở `ZaloTweak/README.md`.

**Lưu ý:** kho mã không chứa IPA hay mã nguồn của Zalo. Tự trả lời, chống thu hồi và xem Story ẩn danh có thể trái điều khoản sử dụng của Zalo; người dùng tự chịu rủi ro với tài khoản của mình. Ghi âm cuộc gọi chỉ khi các bên đồng ý.

## Giấy phép và bản quyền

Bản quyền © 2026 iOSVN ([iosvn.com.vn](https://iosvn.com.vn)) — nhóm phát triển iOSVNNews.

Chương trình này là phần mềm tự do: bạn có thể phân phối lại và/hoặc sửa đổi theo các điều khoản của **Giấy phép Công cộng GNU (GNU General Public License) phiên bản 3** do Free Software Foundation công bố, hoặc (tuỳ bạn chọn) bất kỳ phiên bản nào mới hơn.

Chương trình được phân phối với hy vọng sẽ hữu ích nhưng **KHÔNG CÓ BẤT KỲ BẢO ĐẢM NÀO**, kể cả bảo đảm ngầm định về khả năng thương mại hay sự phù hợp cho một mục đích cụ thể. Xem toàn văn giấy phép (tiếng Anh, bản có giá trị pháp lý) trong tệp [`LICENSE`](LICENSE) hoặc tại <https://www.gnu.org/licenses/gpl-3.0.html>.

Tóm tắt nghĩa vụ khi dùng lại mã:

- Giữ nguyên thông báo bản quyền và giấy phép này trong mã nguồn.
- Bản phân phối (kể cả IPA/dylib đã sửa) phải kèm hoặc công khai **mã nguồn đầy đủ** theo cùng giấy phép GPLv3.
- Ghi rõ bạn đã thay đổi những gì và khi nào.

**Mã của bên thứ ba:**

- Cách chống thu hồi tham khảo hướng tiếp cận của ZaloTool (BVN); không sao chép mã.
- `ZaloCompat/` (App Group, NSUserDefaults nhóm, keychain) lấy từ zxPluginsInject (asdfzxcvbn) qua Facebook PV (GPL-3.0), iOSVN chỉnh cho Zalo.
- Đổi video TS sang MP4 dùng FFmpeg 7.1.6 (LGPL 2.1, chỉ demuxer mpegts / muxer mp4, không mạng), mã nguồn: https://github.com/FFmpeg/FFmpeg/tree/bfc1195a2bc9b3d88cd4d1fddfb23193a6ef08ee
- Chuyển hướng hàm C (`PVRebind.c`) do iOSVN tự viết, không dùng thư viện ngoài.

**Thương hiệu:** Zalo là thương hiệu của Công ty Cổ phần VNG. Dự án này độc lập, không liên kết, không được VNG tài trợ hay xác nhận.

## Thông báo và chia sẻ tệp trên bản cài lại (ZaloCompat)

Tin nhắn Zalo được mã hoá đầu cuối: phần xử lý thông báo của Zalo (NotificationServiceExtension) giải mã bằng khoá lưu trong App Group và keychain dùng chung. Bản cài lại mất các nhóm này nên thông báo bị mất, phần chia sẻ tệp vào Zalo cũng lỗi. `ZaloCompat/` (ZaloPVCompat.dylib) được gắn vào Zalo **và mọi extension**, chuyển App Group, NSUserDefaults nhóm và keychain sang nhóm mà chứng chỉ ký cấp. Cần chứng chỉ có ít nhất một App Group. Đóng gói bằng `Packaging/build-ipa.sh`.

Nguồn gốc: lớp tương thích lấy từ [zxPluginsInject](https://github.com/asdfzxcvbn/zxPluginsInject) (asdfzxcvbn) qua Facebook PV (GPL-3.0), iOSVN chỉnh cho Zalo.

## Liquid Glass

Bản đóng gói đặt `UIDesignRequiresCompatibility = false` để Zalo dùng giao diện Liquid Glass của iOS 26; nút và thông báo của Zalỏ dùng `UIGlassEffect`.

Trong Cài đặt Zalỏ → Riêng tư & giao diện → Liquid Glass có thêm hai công tắc: bong bóng tin nhắn kính và viên kính sau các nút trên thanh tiêu đề. Ý tưởng từ ZaloLiquidGlass của LSNguyen; mã trong Zalỏ được viết riêng (`PVGlass.m`).
