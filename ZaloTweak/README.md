# Zalo PV (dylib tiêm vào IPA Zalo)

Hai tính năng, đều mặc định tắt. Mở bằng cách chạm 2 lần bằng 3 ngón ở bất kỳ đâu trong Zalo.

## Ghi âm cuộc gọi
- Lấy hai luồng âm thanh trong engine WebRTC của Zalo: micrô (`AudioUnitRender`, bus 1) và tiếng đầu bên kia (render callback của Voice-Processing I/O), qua fishhook.
- Bắt đầu khi cuộc gọi kết nối (`CXCallObserver`), dừng khi cúp máy; mỗi luồng ghi AAC rồi trộn thành một M4A.
- Phát hai tiếng bíp vào luồng gửi đi khi bắt đầu ghi để đầu bên kia biết.

## Tự trả lời khi vắng
- Bắt tin mới qua `-[InsertDataChatProcessor preInsertChatWithIncomingChatData:chatEntity:receiveMessage:]`.
- Chỉ chat 1-1, chỉ khi Zalo chạy nền, mỗi người một lần trong khoảng chờ; trả lời theo từ khoá hoặc tin vắng mặt.
- Gửi bằng đường của Zalo: `+[ChatSendHelper createTextChatEntitiesWithText:andMentionInfo:threadId:isSendToGroup:]` rồi `+sendLocalMessage:needUpload:createNewChat:`.
- Giữ Zalo chạy nền bằng âm thanh câm trộn với app khác (hao pin hơn).
- Tài khoản cá nhân tự gửi tin là trái điều khoản của Zalo; người dùng tự chịu rủi ro.

Nhật ký: `Documents/PVCallRecords/pvzalo.log` trong Zalo.

Build: `make FINALPACKAGE=1` (Theos), rồi `cyan -i Zalo.ipa -o Zalo-PV.ipa -f .theos/obj/ZaloPV.dylib -n "Zalo PV"`.
