# iOSVN · PV Sổ khách 1.1

Sổ khách độc lập cho iPhone chạy iOS 16 trở lên. Mã ứng dụng là `com.iosvn.zalopv.business`. Gói phát hành chỉ chứa ứng dụng quản lý khách hàng. Dùng chung với Zalo cá nhân và OA Manager. Ứng dụng không liên kết với nhà cung cấp Zalo, không yêu cầu tài khoản Zalo và không tự đọc cuộc trò chuyện, thiết bị khác hoặc thông báo.

## Bắt đầu

1. Ký lại tệp IPA bằng chứng chỉ dùng cho iPhone của bạn và cài đặt. Giữ cùng mã ứng dụng khi nâng cấp. Xuất bản sao trước khi đổi máy, gỡ hoặc cài lại.
2. Trong Zalo hoặc OA, sao chép nội dung bạn được phép lưu. Trong **Kho tin** chọn **+**, chọn khách hoặc thêm khách mới. Chọn **Cá nhân** hoặc **Zalo OA**. Dán nội dung, nhập tệp TXT UTF-8 tối đa 1 MB hoặc chọn một ảnh. Ảnh được thu nhỏ tối đa 1600 px.
3. Chọn **Lưu**. Mỗi bản ghi thuộc hồ sơ một khách. Nếu khách thu hồi hoặc nhân viên xóa tin gốc, bản bạn đã lưu vẫn ở trên máy. Mở **•••** trên bản ghi, đánh dấu **Thu hồi** hoặc **Đã xóa** rồi dùng **Hiện lại bản đã lưu**. Đây là thao tác thủ công. Không thể lấy lại tin chưa lưu trước đó.
4. Nếu xóa bản ghi trong sổ, vào **Kho tin → Thùng rác** rồi chọn khôi phục. Kéo thanh lọc sang ngang để thấy các mục còn lại. Xóa vĩnh viễn hoặc xóa toàn bộ hồ sơ khách sẽ bỏ dữ liệu liên quan, kể cả đơn hàng của khách đó.
5. Vào **Khách hàng** để thêm nhãn, nhân viên phụ trách, ghi chú và lịch hẹn. Cho phép thông báo nếu muốn được nhắc. Trượt lịch hẹn sang trái để hoàn tất. Tên nhân viên là thông tin phân công trên máy, không phải tài khoản đăng nhập.
6. Trong hồ sơ khách, mở **Mẫu trả lời** và sao chép nội dung. Mẫu có {tên} sẽ điền tên khách. Bạn tự chọn người nhận và gửi trong Zalo. Nút mở Zalo ưu tiên Zalo PV bằng liên kết riêng, sau đó mới chuyển sang Zalo thông thường. Không chuyển thông tin khách qua liên kết này. Nếu có nhiều bản cài, hãy kiểm tra đúng tài khoản trước khi gửi.
7. Tạo đơn bằng tiền đồng. Đổi trạng thái thành **Đã thu tiền** khi thanh toán. Báo cáo chỉ cộng các đơn đã thu, theo ngày tạo. Có thể lọc tháng này hoặc tất cả và tìm theo nhân viên.

## Đăng nhập Zalo Web

Trong **Tiện ích → Mở Zalo Web**, hoặc menu ở góc phải màn hình **Sổ khách**, mở [chat.zalo.me](https://chat.zalo.me/). Nếu trang hiển thị mã QR trên thiết bị thứ hai, dùng điện thoại chính quét và xác nhận theo [hướng dẫn của Zalo](https://help.zalo.me/huong-dan/chuyen-muc/ban-be-va-danh-ba/su-dung-ma-qr-tren-zalo/). Tính năng tùy thuộc Zalo hỗ trợ trình duyệt và thiết bị. Sổ khách không tự tạo phiên đăng nhập thứ hai, không nhận thông tin xác thực và không đọc dữ liệu trang web.

## Gửi ảnh, video giữ nguyên tệp

Vào **Tổng quan → Gửi ảnh và video gốc**. Chọn từ Tệp để có đúng tệp nguồn, hoặc chọn một ảnh hay video bằng bộ chọn của iOS. Ứng dụng dùng phiên bản hiện tại mà iOS cung cấp. Với Story, hãy lưu nội dung được phép tải từ Zalo trước. Chọn **Gửi ZIP giữ nguyên tệp** rồi chọn Zalo. Nếu Zalo không có trong danh sách chia sẻ, lưu ZIP vào Tệp và gửi dạng tài liệu. Người nhận giải nén và đối chiếu SHA-256 của tệp bên trong. Ảnh có thể chứa thông tin vị trí. Giới hạn dưới 2 GB mỗi tệp và cần đủ dung lượng cho bản tạm và ZIP. Bản tạm được dọn khi ứng dụng khởi động lại hoặc bấm Xóa bản tạm.

## Ghi âm có thông báo

Vào **Khách hàng → hồ sơ khách → Ghi âm và nhập bản ghi**. Chỉ ghi khi các bên đồng ý. Để tiếng thông báo phát ra loa iPhone, ngắt tai nghe và đặt âm lượng phù hợp. Ứng dụng phát thông báo tại máy rồi đếm ngược 3 giây. Khi dừng, bản ghi được lưu vào hồ sơ khách. Ghi tối đa 30 phút, tự dừng nếu chuyển sang nền hoặc bị ngắt. Khi dừng thủ công, ứng dụng đọc thông báo kết thúc nếu có thể.

Đây là ghi âm micrô trong phòng hoặc cuộc gọi phát loa ngoài trên thiết bị khác. Không tự ghi hoặc thu âm hai chiều từ cuộc gọi đang chạy trên cùng iPhone. Ứng dụng không thể đảm bảo người ở đầu bên kia nghe thấy thông báo. Để lưu bản ghi có sẵn, chọn tệp M4A, MP3 hoặc WAV tối đa 15 MB. Bản ghi nằm trong sổ và đi kèm tệp bàn giao.

## Bảo vệ và bàn giao

- Trong **Tiện ích**, bật **Khóa khi rời ứng dụng** để yêu cầu Face ID, Touch ID hoặc mật mã thiết bị khi quay lại.
- Sổ lưu trong vùng dữ liệu của ứng dụng trên iPhone, giới hạn 64 MB tính cả ảnh đã mã hóa dạng văn bản. Không sao lưu tự động lên máy chủ. Chỉ lưu dữ liệu có quyền sử dụng. Xóa các bản ghi khi không cần nữa.
- Chọn **Tiện ích → Sao lưu và bàn giao**, nhập hai lần mật khẩu từ 10 ký tự và xuất tệp .zpv vào Tệp. Gửi tệp và mật khẩu qua hai kênh riêng. Tệp chứa cả ảnh và thùng rác. Không thể khôi phục mật khẩu đã mất.
- Máy nhận nhập mật khẩu ô đầu tiên, chọn **Nhập bản sao từ Tệp**, mở tệp bàn giao và kiểm tra số bản ghi. Nhập sẽ thay toàn bộ sổ hiện tại sau khi xác nhận. Hãy xuất sổ cũ trước khi nhập.
- Bản sao dùng AES-GCM và khóa 256 bit dẫn xuất qua PBKDF2-HMAC-SHA256 với 600.000 vòng và salt ngẫu nhiên. Không gửi mật khẩu lên GitHub.

## Phát triển

Trên macOS có Xcode, chạy `bash Scripts/build.sh` để kiểm tra mô hình dữ liệu, mã hóa và tạo IPA ký ad hoc. Chạy `bash Scripts/sim.sh` để kiểm tra mở màn hình tổng quan và kho tin trên trình mô phỏng. Mẫu thử chỉ được biên dịch cho trình mô phỏng.
