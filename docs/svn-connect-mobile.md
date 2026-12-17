# SVN Connect trên mobile (nhánh `feat/mobile-svn-connect`)

Một app SVN ERP duy nhất phục vụ cả NHÂN VIÊN và KHÁCH HÀNG của doanh nghiệp. Tài liệu này ghi các lựa chọn kỹ thuật và lý do, ma trận ngang bằng
chat khách so với chat nội bộ, và danh sách interface cần nối API thật. Thiết kế gốc: `NGUYEN-ANH-FUEL/svn-connect-khao-sat-de-xuat.md` (mục 5, 9, 10).

## 1. Lựa chọn kỹ thuật và lý do

| Chủ đề | Lựa chọn | Lý do |
|---|---|---|
| Bảo mật máy | Cookie phiên nhân viên chuyển từ SharedPreferences sang `flutter_secure_storage` (Keychain `first_unlock_this_device`, Keystore); bỏ lưu mật khẩu thô; `TlsPolicy` chỉ cho chứng chỉ tự ký ở dev/staging và không bao giờ cho host production; Android `allowBackup=false` | Migrate êm: `SessionVault.migrateLegacy` chạy ở `AuthProvider.init` và lười khi isolate nền đọc trượt; chỉ xoá bản cũ sau khi ghi kho an toàn thành công; không đổi cờ `is_logged_in` nên người đang đăng nhập KHÔNG bị đăng xuất. Không có logic nào dùng mật khẩu đã lưu (`silentRelogin` = refresh token) nên bỏ được hẳn |
| Phiên có loại | `SessionKind {staff, customer}`; phiên khách KHÔNG bật `AuthProvider.isLoggedIn` | 112 file ERP kiểm `isLoggedIn`: để nó `false` thì mọi cổng ERP (khởi động, push, realtime, mở màn) tự đóng, an toàn mặc định. Thêm chặn từ gốc ở `ApiClientHelper` (mọi Dio ERP bị từ chối khi là khách) và `PeopleAvatarDirectory` |
| Gốc app | `rootScreenFor(auth)` (`lib/app_root.dart`): khách -> `CustomerShell`, nhân viên -> `HomeScreen`, chưa đăng nhập -> chọn lối (khi kênh khách bật) hoặc đăng nhập nhân viên như cũ | Luồng nhân viên giữ nguyên; thêm duy nhất một liên kết "Bạn là khách hàng?" ở màn đăng nhập nhân viên |
| Cờ bản build | `CONNECT_ENABLED` (mặc định bật ở dev/staging, TẮT ở production), `CONNECT_USE_MOCK`, `CONNECT_BASE_URL` (mặc định `https://connect.svndts.com`) | Không lộ lối khách trong bản phát hành cho tới khi API thật nối xong; mock không bao giờ chạy ở production |
| Ví phiên | Khách giữ nhiều thẻ THEO DOANH NGHIỆP trong "ví" lưu secure storage; thẻ DANH TÍNH chỉ có khi khách tự xác minh số (OTP Zalo, tuỳ chọn) | Chủ dự án chốt: vào bằng link/QR không OTP, một người nhiều doanh nghiệp, chuyển qua lại không đăng nhập lại |
| Cô lập doanh nghiệp | `CustomerWorkspaceHome` dựng với `ValueKey(tenantCode)`; mọi sự kiện/dữ liệu mock gắn `tenantCode`; bản nháp chat khoá theo `connect` + mã người tham gia | Chuyển doanh nghiệp huỷ toàn bộ state của doanh nghiệp trước, không thể lẫn. Có test |
| Không email | Không đăng nhập/mời/thông báo email ở bất kỳ đâu | Chủ dự án chốt 16/12 |
| Quét QR trong app | `ConnectQrScanner` là điểm cắm; bản mặc định cho dán link/gõ mã | Thư viện nhận QR bằng camera là phụ thuộc native chưa kiểm được build trên máy thật; khách quét QR mời bằng camera điện thoại vẫn mở thẳng app qua App Links. Cần gắn bản camera (ví dụ `mobile_scanner`) sau khi thử build iOS/Android |
| QR hiển thị | `qr_flutter` (Dart thuần) | Nhẹ, không native |
| Chia sẻ | `share_plus` (đã có) | Bảng chia sẻ hệ thống: Zalo, Messenger, SMS cá nhân |
| Khung chat | `ConnectChatThreadBackend` là nguồn thứ ba của `ChatThreadBackend`; thêm điểm tiêm phụ thuộc nhỏ (`usesStaffDirectory`, `selfParticipantId`, `participantDirectory`, các cờ hỗ trợ), mặc định giữ nguyên hành vi chat nội bộ | Không viết lại `ChatThreadScreen`; test chat nội bộ cũ vẫn xanh |
| Phiên bản Flutter | Dùng Flutter 3.41.9 (`/home/tho/flutter-3.41`) | Repo + `fleather` không biên dịch được với 3.50.1 (`onFocusReceived`) |

## 2. Ma trận ngang bằng chat khách so với chat nội bộ ERP

Ký hiệu: CHẠY = chạy với mock + có test; API = giao diện/logic xong, cần backend nối (interface `ConnectChatRepository`); ẨN = ẩn có chủ đích (cô lập); CHƯA = chưa làm giao diện lượt này.

| Chức năng chat ERP | Nguồn khách | Ghi chú |
|---|---|---|
| Danh sách hội thoại, số chưa đọc | CHẠY | huy hiệu trên tab và trên từng doanh nghiệp |
| Ghim / tắt tiếng / ẩn / đánh dấu chưa đọc hội thoại | CHẠY | giữ lâu trên dòng hội thoại |
| Tìm hội thoại + tìm tin trong hội thoại | CHẠY | `searchConversations`, `searchMessages` (tái dùng sheet tìm tin) |
| Gửi/nhận tin, cuộn tải thêm, nháp | CHẠY | nháp khoá theo `connect` + mã người tham gia |
| Trả lời (reply) | CHẠY | |
| Sửa tin (cửa sổ 15 phút) / thu hồi / xoá | CHẠY | chỉ tin của mình |
| Cảm xúc (reaction) | CHẠY | |
| Ghim tin + thanh tin ghim | CHẠY | |
| Chuyển tiếp | CHẠY | chỉ sang hội thoại khách cùng doanh nghiệp (tối đa 5); ẨN đường sang chat nội bộ ERP vì cô lập |
| @nhắc tên | CHẠY | gợi ý từ thành viên hội thoại; ẨN @all và danh bạ toàn nhân viên |
| Ảnh / tệp / video đính kèm, dán ảnh, xem trước, tải về, xem ảnh trước-sau | CHẠY (mock) / API | tải lên + URL ký qua `uploadAttachment`, `attachmentUrl`; xem ảnh dùng nguồn "tin đã tải" (ẨN nguồn Ảnh/Video toàn hội thoại của ERP) |
| Nhãn dán, emoji | CHẠY | catalog là tài nguyên trong app |
| Vị trí tĩnh | CHẠY | xin quyền vị trí chỉ khi khách bấm gửi |
| Chia sẻ vị trí trực tiếp (có hạn) | CHƯA | cần API realtime riêng; hiện gửi như vị trí tĩnh |
| Đã gửi / đã nhận / đã xem | CHẠY | từ mốc đọc/nhận từng thành viên |
| Đang gõ | CHẠY | sự kiện realtime kênh khách |
| Nhắc hẹn (theo hội thoại/theo tin) | CHẠY | mốc nhanh (1 giờ, 3 giờ, ngày mai); chưa có chọn ngày giờ tuỳ ý |
| Nhóm: vai trò trưởng / phó / thành viên | CHẠY | màn thông tin nhóm; chỉ trưởng nhóm bổ nhiệm phó |
| Nhóm: đổi tên, thêm/bớt thành viên, rời nhóm, link mời nhóm (tạo/thu hồi) | CHẠY | khách chỉ thấy TÊN HIỂN THỊ; trưởng nhóm phải nhường trước khi rời |
| Nhóm: yêu cầu vào nhóm (duyệt), ảnh nhóm, ghi chú nhóm, bình chọn (poll) | CHƯA | cần API + giao diện (bảng nhóm `group_board_screens` gắn ChatService) |
| Cài đặt chat (ẩn "đã xem"), thông báo từng hội thoại | một phần | tắt tiếng từng hội thoại CHẠY; "ẩn đã xem" CHƯA |
| Thông báo trong app + kênh nhận (app / Zalo) | CHẠY | tab Thông báo; kênh Zalo cần đã xác minh số |
| Gọi thoại/video 1-1 và nhóm, chia sẻ màn hình, nhận cuộc gọi đến (push/CallKit), họp bằng link | CHƯA | `CallService` gắn socket + API ERP; cần API cấp thẻ LiveKit cho khách + tách `CallService` khỏi `AuthProvider`; nên làm ở lượt sau cùng backend |
| Danh bạ toàn bộ nhân viên, hội thoại "công ty", presence toàn tenant | ẨN | cô lập: khách không được thấy |

## 3. Interface cần nối API thật

Tất cả ở `lib/features/connect/domain/connect_repositories.dart`; bản mock ở `data/mock/mock_connect_backend.dart`; khung API thật (ném `ConnectApiNotReady`)
ở `data/api/api_connect_repositories.dart` dùng `ConnectApiClient` (Dio riêng, thẻ doanh nghiệp, `TlsPolicy`). Đổi mock sang thật chỉ cần `ConnectServices.useApi()`.

- `ConnectAuthRepository`: `loginOptions`, `resolveInvite`, `startWithInvite`, `unreadCounts`, `refreshSession`, `leaveWorkspace`, `requestLoginOtp`, `confirmLoginOtp`,
  `requestPhoneVerification`, `resendPhoneVerification`, `confirmPhoneVerification`, `openVerifiedWorkspace`, `getProfile`, `setNotificationChannels`,
  `startDeviceLogin`, `pollDeviceLogin`, `previewDeviceLogin`, `answerDeviceLogin`, `listDevices`, `revokeDevice`.
- `ConnectChatRepository` (dùng cho cả khách `/api/connect/v1` và nhân viên `/api/platform/v1/connect`): danh sách + thao tác hội thoại, tin nhắn (gửi, sửa, thu hồi, cảm xúc, ghim,
  chuyển tiếp, tìm), tệp, đã đọc/đang gõ/sự kiện realtime (socket loại customer, KHÔNG vào phòng tenant), nhắc hẹn, nhóm (vai trò, thành viên, link mời), thông báo.
- `ConnectInboxRepository` (nhân viên, `connect.inbox.view/manage`): `isFeatureEnabled`, danh sách/lọc, khách, phân công, trạng thái, nhãn, ghi chú nội bộ.
- `ConnectInviteRepository` (nhân viên, `connect.invite.manage`): `createInvite`, `isZaloAutoAvailable`, `sendInviteViaZalo`, `revokeInvite`, `orgInvite`.
- `ConnectPushRepository`: `registerDevice`, `unregisterDevice` (payload push phải mang `type=connect.*`, `tenantCode`, `conversationId`; nhân viên nhận `connect.inbox.*`).

Cấu hình phía server cần đặt: `https://connect.svndts.com/.well-known/assetlinks.json` (Android App Links) và `apple-app-site-association` (iOS), trỏ tới app này
(manifest đã có intent-filter `connect.svndts.com`, iOS entitlements đã có `applinks:connect.svndts.com`).

## 4. Test

`test/features/connect/*` (phiên khách, luồng vào, bố cục 320-600px kèm bàn phím, chat ngang bằng, Customer Inbox/Mời khách, link) và
`test/core/storage`, `test/core/security` (migrate secure storage, TLS).

## 5. Lượt 2: nối API thật, UI nhân viên, quét QR

Hợp đồng bám `ERP-connect/docs/svn-connect.md` mục 4 (nhánh `feat/svn-connect`, đọc ngày 16/12/2026). Mock vẫn là mặc định ở dev/test (`CONNECT_USE_MOCK`);
production luôn dùng API thật (`ConnectServices.useApi()`), và lối khách ẩn ở production cho tới khi `CONNECT_ENABLED=true`.

### 5.1. Đã nối thật (có test bằng máy chủ giả Dio, `test/features/connect/connect_api_test.dart`)
| Phần | Đường dẫn | Ghi chú |
|---|---|---|
| Cổng, lời mời | `GET portal/:mãDN?invitation=`, `POST guest/start` | header `x-connect-client: mobile`, KHÔNG Bearer/cookie; thẻ `cx1` trong thân phản hồi; ví nhiều doanh nghiệp giữ nhiều thẻ |
| Phiên | Bearer thẻ doanh nghiệp (miễn CSRF), 401 -> `POST auth/refresh` MỘT lần rồi gọi lại; refresh hỏng -> bỏ thẻ khỏi ví, không lặp | `ConnectApiClient` + `ConnectSessionAccess` (nối `AuthProvider`) |
| Đăng xuất | `POST auth/logout` mỗi thẻ + gỡ thiết bị push | |
| Xác minh số (tuỳ chọn) | `upgrade/request|verify` (khách vãng lai), `auth/otp/request|verify` (đăng nhập), `identity/tenants/:mã/token` | ẩn khi `portal.channels.zalo=false` |
| Ghép thiết bị | `pairing/start|claim` (máy mới, QR `/ghep/<mã>`), `pairing/:mã` + `approve|deny` (máy cũ) | máy mới nhận thẻ của ĐÚNG doanh nghiệp đã duyệt |
| Thiết bị | `GET sessions`, `DELETE sessions/:id`, `POST devices`, `POST devices/remove` (kind `fcm`) | |
| Chat khách | `/api/connect/v1/chat/...`: danh sách, trang tin, tìm, gửi, sửa, thu hồi, cảm xúc, ghim, chuyển tiếp, đã đọc, tuỳ chọn hội thoại (ghim/tắt tiếng/ẩn/chưa đọc), tệp (URL ký -> PUT KHÔNG kèm thẻ khách -> complete -> URL tải), rời nhóm | |
| Realtime | socket `/realtime/socket.io`, `auth.token` = thẻ doanh nghiệp, sự kiện `connect.customer.changed`, `connect.typing` (chỉ id, app gọi lại API) | `ConnectRealtime`; test phần ánh xạ tín hiệu, chưa thử socket thật |
| Nhân viên | `/api/platform/v1/connect`: `capabilities`, hộp thư (lọc, phân công, trạng thái, nhãn tên<->id, ghi chú nội bộ), `chat/...` (đi qua `ApiClientHelper` của ERP), `invitations` (cá nhân + QR chung `shared`), `customers`, `groups` | khách không thể gọi nhầm: Dio ERP bị chặn khi là khách |

### 5.2. Còn mock / chưa nối (backend chưa có route, giao diện ẩn nút qua `capabilities`)
- Nhắc hẹn, nhãn dán, vị trí, quản lý nhóm từ phía khách (vai trò, thêm/bớt, link nhóm), tuỳ chọn kênh thông báo của khách (kiểu `CustomerNotifyPrefs` đã có nhưng chưa có API), bảng thông báo trong app (app dựng từ hội thoại chưa đọc), gửi Zalo mời tự động.
- Danh bạ khách phía nhân viên: backend hiện có `GET customers` và `POST groups`. CHƯA có route cho: tạo khách trước, nhắn chủ động, giao trao đổi, mời đồng nghiệp, chuyển phụ trách, đổi mức chia sẻ, nhắn riêng từ nhóm (hợp đồng đã có kiểu `CreateCustomerBody`, `ShareCustomerBody`... nhưng controller chưa commit). Mobile đã làm sẵn UI + interface `ConnectCustomerDirectoryRepository` + mock; bản thật trả `ConnectDirectoryCaps` tắt các nút này. Khi backend commit route, chỉ cần điền thân hàm trong `ApiConnectDirectoryRepository` và bật `caps`.
- Gọi thoại/video với khách (LiveKit): backend chưa làm (docs mục 9). Mobile giữ `ConnectChatCapabilities.calls=false`, không có UI.

### 5.3. UI mới (ít chạm, ít chữ)
- Nhân viên: nút "Khách hàng" (danh bạ) và "Mời khách" trên tab; danh bạ có "Nhắn tin" một chạm, "Thêm khách" (tên -> Tạo -> QR + link + Chia sẻ), chọn nhiều để tạo nhóm, "Thêm vào nhóm", "Giao trao đổi", "Chuyển phụ trách", khả năng liên lạc (Ứng dụng / Thông báo / Zalo + lần hoạt động) kèm cảnh báo "Khách có thể không thấy tin ngay" + "Gửi lại link". Chi tiết hội thoại: "Phụ trách: <tên>" + biểu tượng Riêng tư/Phòng ban/Toàn công ty (CHỈ nhân viên; test cô lập khẳng định màn khách không có), "Mời đồng nghiệp", "Nhắn riêng" từng khách trong nhóm. Nút ẩn khi thiếu quyền/khả năng.
- Mời khách: dưới QR một dòng "Khách quét bằng camera điện thoại hoặc Zalo" + link đọc được; tin chia sẻ soạn sẵn "Mời trao đổi với <Doanh nghiệp>: <link>" kèm liên kết App Store / CH Play (đọc từ `AppEnvironment.appStoreUrl|playStoreUrl`, đổi bằng `--dart-define`). Link riêng `/<mã-dn>/moi/<mã>`, chung `/<mã-dn>/chung/<mã>`, ghép `/ghep/<mã>`.
- Khách: mời bật thông báo CHỈ hỏi quyền hệ điều hành khi bấm "Bật"; quét QR bằng camera trong app (`mobile_scanner` 7.5.1, quyền camera xin đúng lúc mở màn quét, từ chối thì còn "Dán link"); màn vào ghi "Chưa có doanh nghiệp. Mở lại link mời hoặc quét lại mã QR."
- Chữ: bỏ câu giải thích dài; gợi ý đặt sau nút "?" (`ConnectHelpButton`); test i18n khẳng định không còn khoá `connect.*` thừa.

### 5.4. Chưa kiểm được
Camera thật, push thật, socket thật qua nginx, OTP/Zalo thật, App Links thật, các route backend chưa commit. Build native với `mobile_scanner` chưa chạy (không build APK/IPA).

## 6. Lượt 3: nối nốt danh bạ khách (backend commit 480d99f3, 808cb0b9)

- `ApiConnectDirectoryRepository` đã nối đủ: `POST customers` (tạo khách trước, link cá nhân lấy từ `path`), `POST customers/:id/conversation` (nhắn tin / nhắn riêng),
  `POST customers/:id/link` (gửi lại link), `POST customers/:id/shares` (giao trao đổi), `POST conversations/:id/colleagues` (mời đồng nghiệp),
  `PUT customers/:id/share-level`, chuyển phụ trách = `POST customers/:id/conversation` rồi `PUT conversations/:id/assignee`, `POST/PATCH groups` (tạo nhóm, thêm vào nhóm).
- Nút trong giao diện suy từ `GET capabilities` THẬT (`refreshCaps`): tạo/gửi lại link cần `canInvite`; nhắn tin cần `canManage` hoặc `canMessageAnyCustomer`; giao/chuyển cần `canManage`; nhóm cần `canManageGroups`; tính năng tắt cho công ty hoặc chưa tải được capabilities thì khoá hết.
- Khách: `GET|PUT me/notifications` đã nối (kênh app/Zalo; Zalo chỉ bật khi đã xác minh số); `POST devices` kind `fcm` như cũ.
- Link khớp backend 4.3.4: `/<mã-dn>/moi/<mã>`, `/<mã-dn>/chung/<mã>`, `/<mã-dn>/nhom/<mã>` (mới: link vào nhóm, xử lý như lời mời qua `guest/start`), `/ghep/<mã>`. Khớp iOS `apple-app-site-association` của backend (`/*/moi/*`, `/*/chung/*`, `/*/nhom/*`, `/ghep/*`); Android dùng chung gói ứng dụng qua `assetlinks.json` của backend.
- Vẫn ẩn vì backend ghi "Làm sau" (docs/svn-connect-parity.md): nhắc hẹn, nhãn dán, vị trí, vai trò trưởng/phó và link mời nhóm từ phía khách, thông tin hội thoại (ảnh/tệp đã chia sẻ), video/ghi âm, gọi thoại/video (LiveKit), gửi Zalo mời tự động.

## 7. Lượt chốt: đồng bộ backend (82da84ca, e9662a0a, 5a14add9 và các commit chat/gọi/nhóm)

**Thông báo khách (4.3.11)**: payload FCM `type=connect.message|connect.notice`, `tenantCode`, `conversationId`, `tag`, `deepLink`; gói gỡ `type=chat.read` + `tag`.
- App nhận ở foreground (hiện thông báo cục bộ, KHÔNG hiện khi khách đang mở đúng hội thoại: `shouldSuppressChatNotice` hiểu `connect.message`), background/terminated (bấm mở qua `NotificationRouter`: chờ `AuthProvider.ready` rồi chuyển doanh nghiệp `tenantCode` và mở `conversationId`), gỡ thông báo cùng thẻ khi gói `chat.read` đến.
- Nhịp "đang xem" 15 giây (`POST chat/conversations/:id/viewing`) khi màn chat mở để máy chủ không đẩy thông báo; dừng khi đóng màn.
- Chấm chưa đọc theo doanh nghiệp (danh sách + bộ chuyển), "Ẩn nội dung tin trong thông báo" (`preview`) và kênh app/Zalo trong Tài khoản; đăng ký/làm mới/huỷ token FCM đi qua `ConnectPushRegistrar` (`POST devices` / `devices/remove`).

**Bảo mật**: link cá nhân gắn thiết bị đầu tiên (409) -> "Link đã dùng trên máy khác. Dùng QR ghép thiết bị hoặc nhờ gửi lại link"; 429 -> thông báo thân thiện; màn duyệt ghép QR hiện tên máy + địa chỉ che + thời điểm và bắt GÕ LẠI mã (không tự điền, nút Cho phép khoá tới khi khớp); Turnstile: khi máy chủ có `captchaSiteKey` app KHÔNG xin được mã (cần token trình duyệt) nên ẩn xác minh số/OTP và với lời mời hiện nút "Mở bằng trình duyệt" thay cho "Bắt đầu" (cần quyết định riêng nếu muốn miễn captcha cho `x-connect-client: mobile`).
Chưa làm ở mobile: đổi số điện thoại (cần OTP số cũ + mới) vì chưa có màn đổi số; xoá danh tính.

**Nối thêm (route đã có)**: nhãn dán, vị trí tĩnh, đổi tên nhóm (`PATCH title`), vai trò phó nhóm (`PUT members/:id/role`), nhường quyền (`transfer-owner`), `group-info`, link nhóm do nhân viên tạo (`POST invitations kind=group`), nút Gọi cho nhân viên (họp bằng link: `POST /api/platform/v1/meetings` + gửi `guestUrl` vào hội thoại + mở phòng), Zalo gửi link mời (`POST customers/:id/zalo-invite`, theo `canSendZalo`).
**Vẫn ẩn**: nhắc hẹn (backend "Làm sau"); duyệt vào nhóm, ghi chú nhóm, bình chọn, ảnh nhóm, thông tin hội thoại (`shared`), ghi âm/quay video trong app, chặn tệp nhạy cảm (403 báo lỗi tải chung), chuông cuộc gọi đến cho khách; (mục "Khách hàng" ở màn hình chính/menu/tìm nhanh đã thêm ở mục 9.)

## 8. Google Drive cá nhân trong Tài liệu (khớp web PR #325)

Mã ở `lib/features/shared_docs/google/`, gọi `/api/shared/v1/google-drive` bằng phiên nhân viên (Dio + `ApiClientHelper`).
- **Vị trí**: biểu tượng Google Drive ngay sau nút Kho NAS ở thanh trên màn Tài liệu; chỉ hiện khi `GET /status` báo `enabled` (lỗi/404 coi như tắt). Lối tắt nằm trong danh sách thư mục Tài liệu, có biểu tượng riêng và nhãn nhỏ "Google Drive".
- **Kết nối**: `POST /connect {returnTo:'mobile'}` -> mở `authUrl` bằng trình duyệt trong app; callback máy chủ không cần cookie rồi chuyển về deep link `savinaerp://google-drive?gdrive=ok|error[&message=]` (Super admin PHẢI cấu hình giá trị này cho đường quay về mobile). `DeepLinkService` nhận link, đóng trình duyệt, mở màn Google Drive; màn cũng tự làm mới khi app quay lại (resumed). Ngắt kết nối: `DELETE /connection`.
- **Lối tắt** (mặc định, không sao chép): thêm/gỡ/làm mới; xem bằng chính token Google của người xem: `GET shortcuts/:id/access` rồi stream `.../content` qua Dio vào bộ xem sẵn có (trần 80 MB trong app, lớn hơn báo mở trên Google). Trạng thái: chưa kết nối (mời kết nối), không có quyền (nói rõ email), cần "Cho phép", tạm không dùng được.
- **Chọn tệp (chế độ A)**: Google Picker chỉ chạy ở web nên mobile KHÔNG làm lại; nút thêm/"Cho phép" mở trang web Tài liệu (`/shared#google-drive/add`) trong trình duyệt trong app kèm một câu hướng dẫn. **Duyệt (chế độ B)**: màn duyệt riêng Của tôi / Được chia sẻ / Gần đây, vào thư mục, tìm theo tên, chọn nhiều rồi thêm; thiếu quyền thì "Cấp thêm quyền" (`connect {level:'readonly'}`).
- **Tải về / Nhập bản sao / Xuất lên Drive**: tải bằng `content?mode=download[&format=office|pdf]`; Nhập bản sao chọn thư mục Tài liệu rồi `POST /imports`; "Xuất lên Drive" ở chi tiết tài liệu (cần quyền tải) `POST /exports`. Việc chạy nền: bảng tiến độ poll 3 giây (`PollingController`), lỗi có nút Thử lại.
- Không chép token Google vào máy; không có route nào nhận mã người dùng khác.

## 9. Mục "Khách hàng" của nhân viên (docs/svn-connect.md 4.3.10)

- **Màn hình chính / menu**: nhóm "Khách hàng" trong Ứng dụng/Danh sách (`home_mobile_modules_view.dart`, trước nhóm Tiện ích) gồm **Khách hàng** (hộp thư, có chấm đỏ khi còn hội thoại khách chưa đọc), **Danh bạ khách**, **Mời khách** (cần `connect.invite.manage`), **Cài đặt Khách hàng** (chỉ quản trị: `capabilities.canConfigure`). Tìm nhanh của màn này là ô tìm theo tên mục nên các mục trên chính là mục tìm nhanh. Cả nhóm ẨN khi thiếu `connect.inbox.view`, build tắt kênh khách, công ty chưa bật, hoặc lỗi mạng (không gọi máy chủ khi thiếu quyền). Mọi mục mở tab Khách hàng của Tin nhắn (`openConnectStaffArea`, điểm vào `?view=` = `ConnectStaffView.inbox|customers|invite|settings`); không đổi luồng nhân viên cũ.
- **Chấm chưa đọc**: `GET unread` (trả `{unread}`) qua `ConnectInboxAccess.refreshUnread`; hiện ở mục màn hình chính và huy hiệu số trên tab Khách hàng của Tin nhắn; làm mới khi mở màn và mỗi lần hộp thư tải xong.
- **Cài đặt** (route mới nối `GET|PUT settings`): mức chia sẻ mặc định của khách mới + 4 công tắc (người phụ trách tự đổi mức chia sẻ, nhắn riêng từ nhóm chung, báo người phụ trách khi có nhắn riêng, xem trước nội dung trong thông báo khách); lưu ngay từng thay đổi, lỗi thì báo và giữ giá trị cũ. Hạn mức Zalo chỉ đọc (chỉnh ở web/Super admin).
- **Liên kết web** `/customers?conversation=<id>` mở đúng hội thoại, `/customers?view=customers|invite|settings` mở đúng màn (thông báo chuông/Trợ lý); thiếu quyền thì ở lại hộp thư.
- Không làm: biểu tượng riêng `module.connect` từ Thư viện icon (mobile dùng biểu tượng hệ thống), mục trong màn Desktop dashboard và trong "Ứng dụng phân hệ".

## 10. Làm lại theo thiết kế chốt 18/12 (`ERP-local/svn-connect-thiet-ke-lai.html`)

**Khách**
- Màn đầu (`LoginChoiceScreen`): hai thẻ lớn Nhân viên / Khách hàng, mỗi thẻ một dòng mô tả.
- Khách hàng (`CustomerEntryScreen`): ô camera quét QR NGAY trên màn (`ConnectCameraView`, `mobile_scanner`; quyền camera hệ điều hành hỏi lúc màn này mở; từ chối thì còn dán link), ô "Hoặc dán link mời" + "Tiếp tục". Có chữ trong bộ nhớ tạm thì chỉ HỎI "Dùng link đã sao chép?" (`Clipboard.hasStrings`, không đọc nội dung, không bật thông báo dán của iOS); đọc khi khách bấm. Cùng màn dùng để thêm doanh nghiệp (`scanConnectInvite`).
- Mở link mời (`InviteStartScreen`): logo doanh nghiệp, "Trò chuyện với <DN>", "<nhân viên mời> · <đơn vị>" (đọc `invitation.inviterName|inviter.name`, `inviterTitle|inviter.title` nếu máy chủ trả), tên khách điền sẵn, một nút "Bắt đầu" -> vào thẳng chat (`joinedConversationId`). Doanh nghiệp đã có trong ví -> mở thẳng chat, không hỏi tên.
- App Links / Universal Links: manifest (`connect.svndts.com`, autoVerify) và entitlements (`applinks:connect.svndts.com`) đã có. Mở NGUỘI Flutter chỉ giao đường dẫn: `ConnectLink.tryParsePath` nhận đúng `/<mã-dn>/moi|chung|nhom/<mã>` và `/ghep/<mã>` (web ERP không có đường dẫn trùng); `main.dart` có `onGenerateInitialRoutes` để chỉ dựng MỘT màn gốc (trước đây Navigator xếp chồng màn gốc theo từng đoạn đường dẫn).
- Vỏ khách (`CustomerShell`): Tin nhắn / Cuộc gọi / Tôi (máy tính bảng >= 720px: thanh bên). Tin nhắn GỘP mọi doanh nghiệp + nhóm (`CustomerInboxController`, mỗi doanh nghiệp một repository/thẻ/socket qua `ConnectServices.customerChatFor`), sắp ghim rồi giờ, chưa đọc, xem trước "Tên: ..."/"Bạn: ...", tìm, nút quét QR thêm doanh nghiệp. Mở chat: đầu khung là tên nhân viên + "<DN> · đang hoạt động" (cờ `online` của người tham gia nếu máy chủ gửi) + nút gọi thoại/video. Tôi: doanh nghiệp đã kết nối (rời doanh nghiệp), cài đặt thông báo áp cho MỌI doanh nghiệp, thiết bị, ngôn ngữ, đăng xuất. Bỏ bộ chuyển doanh nghiệp và tab Thông báo.
- Push đăng ký với MỌI doanh nghiệp trong ví (`ApiConnectPushRepository(wallet:)`), kèm `voipToken`/`apnsSandbox` trên iPhone.

**Nhân viên** (tab Khách hàng trong Tin nhắn)
- Chip Của tôi (`assignee=me`) / Chờ nhận + số (`assignee=unassigned`, chưa xong) / Tất cả; tìm; menu ⋮ (Danh bạ khách, Cài đặt cho quản trị); nút nổi "Mời khách".
- Mời khách: ngăn trượt Tên + Số điện thoại (không bắt buộc) -> "Tạo lời mời" -> màn QR lớn "Mời <tên> · Dùng 1 lần · N giờ", "Gửi qua Zalo" (bảng chia sẻ, câu mời soạn sẵn kèm link cửa hàng), "Sao chép link"; "QR chung của công ty" mở từ ngăn trượt.
- Trong chat: dải trạng thái dưới thanh tiêu đề (`ConnectCaseBanner`, chỗ cắm `ChatThreadScreen.topBanner`): Chờ nhận -> "Nhận" (`PUT conversations/:id/assignee {userId: mình}` + `PUT status open`) -> Đang xử lý -> "Xong" (`status resolved`) -> Đã xong -> "Mở lại". Dùng route có sẵn (docs/svn-connect.md 4.3); máy chủ trả 404 thì ẩn nút (vẫn hiện trạng thái), 403 báo "không có quyền". Khi web chốt route "claim" riêng chỉ cần đổi `_take`.

**Sáng/tối, cỡ chữ**: màn Connect đọc màu từ `ConnectPalette.of(context)` (theo `Theme.brightness`). App hiện chỉ có theme sáng (khung chat dùng chung còn màu cứng) nên trên máy vẫn sáng; ảnh chụp tối ở test. Test bố cục 320-768px, bàn phím, chữ 1.3x/1.6x.

## 11. Gọi thoại/video khách <-> nhân viên (hợp đồng `ERP-local/connect-goi-hop-dong.md` v1)

Tái dùng NGUYÊN lớp cuộc gọi nội bộ (CallController, LiveKit, chuông, CallKit/PushKit, thông báo toàn màn hình, foreground service, màn cuộc gọi). `CallService` nay gắn vào một `CallBinding`:
- `StaffCallBinding`: y như trước (socket realtime + REST `/api/realtime/v1/calls`).
- `ConnectCallBinding` (khách, doanh nghiệp đang mở): `ConnectCustomerCallApi` (`/api/connect/v1/calls`, Bearer thẻ doanh nghiệp; lỗi nghiệp vụ HTTP 200 `ok:false`), socket `/realtime/socket.io` của MỌI doanh nghiệp trong ví nghe `call.incoming`/`call.state`. Chuông của doanh nghiệp khác -> chuyển doanh nghiệp đang mở, phiên mới tự nhặt chuông (`calls/ringing`). Bấm Nghe trên CallKit (không có mã doanh nghiệp) -> thử doanh nghiệp đang mở rồi các doanh nghiệp khác, nhớ `callId -> doanh nghiệp`.
- Khách gọi: nút ở đầu chat 1-1 -> `POST calls` -> vào LiveKit ngay bằng thẻ trả kèm. Nhân viên gọi khách: nút ở đầu chat khách 1-1 -> REST `POST /api/realtime/v1/calls/connect` (mã hội thoại `connect:<id>` trong `CallService`); nhận cuộc khách gọi tới đi đường cuộc gọi nội bộ, tên lấy từ khối `connect`.
- Push: `connect.call.incoming|cancelled` được coi là gói cuộc gọi (Dart + native Android `CallPushLogic.java`), dòng phụ là tên doanh nghiệp; iOS VoIP native đọc cùng khoá. Không còn bị định tuyến như thông báo tin.
- Thẻ cuộc gọi (`kind: call`) trong hội thoại Connect hiện như chat nội bộ, có "Gọi lại". Nhóm khách: không gọi thật (hợp đồng), giữ nút họp bằng link cho nhân viên.
- Tab Cuộc gọi của khách: nhật ký lưu trên máy (`ConnectCallLog`, ghi khi `call.state` kết thúc), bấm mở lại hội thoại. Máy chủ chưa có API lịch sử cuộc gọi cho khách.
- Chưa kiểm trên máy thật (không build). Ghi âm tin nhắn thoại trong chat: chưa có (chat nội bộ cũng chưa có bộ ghi; cần thêm plugin native).
- Đầu khung chat Connect (khách và nhân viên, 1-1): luôn có Gọi thoại + Gọi video khi máy chủ bật gọi (`calls/config.enabled`); Tìm tin và Nhắc hẹn gom vào menu "⋯" (`ChatThreadScreen.toolsInMenu`, chat nội bộ không đổi). Nhóm khách: không gọi thật, nhân viên có nút họp bằng link ở cùng chỗ.
