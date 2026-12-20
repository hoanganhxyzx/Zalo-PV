# PV Call Recorder (dylib cho Zalo)

Tự ghi âm cuộc gọi Zalo khi người dùng bật công tắc. Tiêm vào IPA Zalo (đã giải mã).

- Lấy hai luồng âm thanh ngay trong engine WebRTC của Zalo: micrô (AudioUnitRender, bus 1) và tiếng đầu bên kia (render callback của Voice-Processing I/O), qua fishhook.
- Bắt đầu khi cuộc gọi kết nối (CXCallObserver), dừng khi cúp máy; mỗi luồng ghi AAC rồi trộn thành một tệp M4A.
- Phát hai tiếng bíp vào luồng gửi đi khi bắt đầu ghi để đầu bên kia biết.
- Chạm 2 lần bằng 3 ngón trong Zalo để mở "Ghi âm cuộc gọi" (công tắc, danh sách, nghe, chia sẻ, xoá).
- Bản ghi và nhật ký `pvcall.log` nằm trong Documents/PVCallRecords của Zalo.

Build: `make FINALPACKAGE=1` (Theos), rồi `cyan -i Zalo.ipa -o out.ipa -f .theos/obj/PVCallRecorder.dylib`.
