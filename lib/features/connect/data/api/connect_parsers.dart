import '../../domain/connect_models.dart';
import 'connect_http.dart';

/// Phân tích JSON của backend Connect (`ConnectConversationView`, `ConnectMessageView`, `ConnectMessagePage`, `StaffConversation`...)
/// sang mô hình của app. Chịu được trường thiếu (máy chủ cũ/mới): không bao giờ ném vì thiếu trường.

ConnectRole roleOf(Object? v) => switch (v?.toString()) {
  'owner' => ConnectRole.owner,
  'deputy' => ConnectRole.deputy,
  _ => ConnectRole.member,
};

ConnectAttachment parseAttachment(Object? raw) {
  final j = asMap(raw);
  return ConnectAttachment(
    id: str(j['id']) ?? '',
    fileName: str(j['fileName']) ?? 'Tệp',
    contentType: str(j['contentType']) ?? 'application/octet-stream',
    sizeBytes: j['sizeBytes'] is num ? (j['sizeBytes'] as num).toInt() : 0,
    isImage: j['isImage'] == true,
  );
}

/// `systemEvent.type` của tin hệ thống khi trưởng nhóm giải tán nhóm (web `CONNECT_GROUP_DISSOLVED_SYSTEM_EVENT`).
const String connectGroupDissolvedSystemEvent = 'group.dissolved';

/// Nội dung tin hệ thống: máy chủ ghi sẵn câu (`<tên> đã giải tán nhóm`) vào `body`; thiếu thì dựng câu theo loại sự kiện.
String _systemBody(Map<String, dynamic> j, String? body) {
  if (body != null && body.trim().isNotEmpty) return body;
  if (j['kind'] != 'system') return body ?? '';
  final type = str(asMap(j['systemEvent'])['type']);
  if (type == connectGroupDissolvedSystemEvent) return 'Nhóm đã được giải tán';
  if (type == 'group.archived') return 'Nhóm đã được lưu trữ vì đơn hàng đã đóng';
  if (type == 'group.event') return '📅 Sự kiện mới trong nhóm';
  return body ?? '';
}

ConnectMessage parseMessage(Object? raw) {
  final j = asMap(raw);
  final reply = j['replyTo'] is Map ? asMap(j['replyTo']) : null;
  final loc = j['location'] is Map ? asMap(j['location']) : null;
  final reactions = <String, List<String>>{};
  for (final r in asList(j['reactions'])) {
    final m = asMap(r);
    final key = str(m['reaction']);
    if (key != null) reactions[key] = [for (final u in asList(m['userIds'])) u.toString()];
  }
  final created = date(j['createdAt']) ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
  return ConnectMessage(
    id: str(j['id']) ?? '',
    conversationId: str(j['conversationId']) ?? '',
    senderId: str(j['senderId']) ?? '',
    body: _systemBody(j, str(j['body'])),
    createdAt: created,
    updatedAt: date(j['updatedAt']),
    attachments: [for (final a in asList(j['attachments'])) parseAttachment(a)],
    isSystem: j['kind'] == 'system' || j['senderType'] == 'system',
    clientId: str(j['clientId']),
    replyTo: reply == null
        ? null
        : ConnectReplyRef(
            id: str(reply['id']) ?? '',
            senderId: str(reply['senderId']) ?? '',
            excerpt: str(reply['excerpt']) ?? '',
            isDeleted: reply['isDeleted'] == true,
            hasAttachments: reply['hasAttachments'] == true,
            // Trả lời đúng một ảnh (máy chủ mới); vắng ở máy chủ cũ.
            text: reply['text'] is String ? reply['text'] as String : null,
            attachment: reply['attachment'] is Map && str(asMap(reply['attachment'])['id']) != null ? parseAttachment(reply['attachment']) : null,
            attachmentIndex: reply['attachmentIndex'] is num ? (reply['attachmentIndex'] as num).toInt() : null,
            attachmentCount: reply['attachmentCount'] is num ? (reply['attachmentCount'] as num).toInt() : null,
          ),
    mentions: [for (final m in asList(j['mentions'])) m.toString()],
    reactions: reactions,
    sticker: str(j['sticker']),
    location: loc == null || loc['lat'] is! num
        ? null
        : ConnectLocation(lat: (loc['lat'] as num).toDouble(), lng: (loc['lng'] as num).toDouble(), label: str(loc['label']), accuracy: loc['accuracy'] is num ? (loc['accuracy'] as num).toDouble() : null),
    isEdited: j['isEdited'] == true,
    isDeleted: j['isDeleted'] == true,
    call: j['kind'] == 'call' && j['call'] is Map ? asMap(j['call']) : null,
    expiresAt: date(j['expiresAt']),
    autoDeleted: j['autoDeleted'] == true,
    moderated: j['moderated'] == true,
    saved: j['saved'] == true,
    senderName: str(j['senderName']),
    systemEvent: j['systemEvent'] is Map ? asMap(j['systemEvent']) : null,
    // Thẻ nghiệp vụ ERP (web `isErpCardMessage`: `kind == 'erp_card'` hoặc có `erpCard`).
    erpCard: j['erpCard'] is Map ? asMap(j['erpCard']) : null,
  );
}

/// Người trong hội thoại (`people`) + vai trò (`members`).
List<ConnectParticipant> parsePeople(Object? people, {Object? members}) {
  final roles = <String, ConnectRole>{};
  for (final m in asList(members)) {
    final mm = asMap(m);
    final id = str(mm['userId']);
    if (id != null) roles[id] = roleOf(mm['role']);
  }
  return [
    for (final p in asList(people))
      if (str(asMap(p)['id']) != null)
        ConnectParticipant(
          id: str(asMap(p)['id'])!,
          displayName: str(asMap(p)['displayName']) ?? 'Người dùng',
          isStaff: asMap(p)['type'] == 'staff',
          role: roles[str(asMap(p)['id'])!] ?? ConnectRole.member,
          online: asMap(p)['online'] == true || asMap(p)['isOnline'] == true,
        ),
  ];
}

/// Hội thoại. Chat 1-1 không có `title`: lấy tên người còn lại (khác [selfId]).
ConnectConversation parseConversation(Object? raw, {required String selfId}) {
  final j = asMap(raw);
  final people = parsePeople(j['people']);
  final kind = j['kind'] == 'group' ? ConnectConversationKind.group : ConnectConversationKind.direct;
  var title = str(j['title']);
  if (title == null) {
    final other = people.where((p) => p.id != selfId).toList();
    title = other.isEmpty ? 'Hội thoại' : other.map((p) => p.displayName).join(', ');
  }
  final lm = j['lastMessage'] is Map ? asMap(j['lastMessage']) : null;
  final lastAt = date(j['lastMessageAt']);
  final myRole = roleOf(j['myRole']);
  return ConnectConversation(
    id: str(j['id']) ?? '',
    kind: kind,
    title: title,
    participants: [
      for (final p in people) ConnectParticipant(id: p.id, displayName: p.displayName, isStaff: p.isStaff, role: p.id == selfId ? myRole : p.role, online: p.online),
    ],
    lastMessage: lm == null
        ? null
        : ConnectMessage(
            id: str(lm['id']) ?? '',
            conversationId: str(j['id']) ?? '',
            senderId: str(lm['senderId']) ?? '',
            body: lm['isDeleted'] == true ? '' : _systemBody(lm, str(lm['excerpt'])),
            createdAt: date(lm['createdAt']) ?? lastAt ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
            isDeleted: lm['isDeleted'] == true,
            // Tin hệ thống (vd. "<tên> đã giải tán nhóm"): xem trước không kèm "Bạn:" / tên người gửi.
            isSystem: lm['kind'] == 'system',
            attachments: (lm['attachmentCount'] is num && (lm['attachmentCount'] as num) > 0)
                ? [ConnectAttachment(id: '', fileName: '', contentType: lm['hasImage'] == true ? 'image/*' : 'application/octet-stream', isImage: lm['hasImage'] == true)]
                : const [],
          ),
    lastMessageAt: lastAt,
    createdAt: date(j['createdAt']),
    unreadCount: j['unreadCount'] is num ? (j['unreadCount'] as num).toInt() : 0,
    canLeave: kind == ConnectConversationKind.group,
    pinned: str(j['pinnedAt']) != null,
    pinnedAt: date(j['pinnedAt']),
    muted: j['muted'] == true,
    mutedUntil: date(j['mutedUntil']),
    markedUnread: j['markedUnread'] == true,
    myRole: myRole,
    alias: str(j['alias']),
    dissolvedAt: date(j['dissolvedAt']),
    avatarVersion: j['avatarVersion'] is num ? (j['avatarVersion'] as num).toInt() : null,
    groupSettings: ConnectGroupSettings.fromJson(j['groupSettings']),
    isMainChannel: j['isMainChannel'] == true,
  );
}

/// `GET chat/conversations/:id/group-info` (kênh khách): vai trò từng thành viên, thiết lập, yêu cầu chờ duyệt (chỉ trưởng/phó thấy).
({Map<String, ConnectRole> roles, ConnectGroupSettings settings, List<ConnectJoinRequest> requests, bool owner, bool admin}) parseGroupInfo(Object? raw) {
  final g = asMap(raw);
  return (
    roles: {for (final m in asList(g['members'])) str(asMap(m)['userId']) ?? '': roleOf(asMap(m)['role'])},
    settings: ConnectGroupSettings.fromJson(g['settings']),
    requests: [
      for (final r in asList(g['joinRequests']))
        if (str(asMap(r)['userId']) != null)
          ConnectJoinRequest(participantId: str(asMap(r)['userId'])!, name: str(asMap(r)['name']) ?? str(asMap(r)['displayName']) ?? 'Khách', requestedAt: date(asMap(r)['requestedAt'])),
    ],
    owner: g['isOwner'] == true,
    admin: g['canManage'] == true,
  );
}

/// Link mời nhóm còn hiệu lực của [conversationId] trong `GET invitations` (mới nhất trước); [linkOf] tra chữ link đã lưu theo mã lời mời.
ConnectGroupInvite? parseActiveGroupInvite(Object? raw, String conversationId, {String? Function(String invitationId)? linkOf, String Function(String path)? pathToLink, DateTime? now}) {
  final rows = raw is Map ? asList(raw['items'] ?? raw['invitations']) : asList(raw);
  final at = now ?? DateTime.now();
  ConnectGroupInvite? best;
  DateTime? bestAt;
  for (final r in rows) {
    final m = asMap(r);
    final id = str(m['id']);
    if (id == null || m['kind'] != 'group' || str(m['groupConversationId']) != conversationId) continue;
    final state = str(m['state']);
    final expires = date(m['expiresAt']);
    if ((state != null && state != 'active') || str(m['revokedAt']) != null || (expires != null && !expires.isAfter(at))) continue;
    final created = date(m['createdAt']);
    if (best != null && created != null && bestAt != null && !created.isAfter(bestAt)) continue;
    final path = str(m['path']);
    best = ConnectGroupInvite(id: id, link: linkOf?.call(id) ?? (path != null && pathToLink != null ? pathToLink(path) : null), hint: str(m['codeHint']), expiresAt: expires);
    bestAt = created;
  }
  return best;
}

ConnectMessagePage parsePage(Object? raw, {required String selfId}) {
  final j = asMap(raw);
  final convo = asMap(j['conversation']);
  final people = j['people'] ?? convo['people'];
  final participants = parsePeople(people, members: j['members']);
  return ConnectMessagePage(
    conversation: convo.isEmpty ? null : parseConversation({...convo, if (convo['people'] == null && people != null) 'people': people}, selfId: selfId),
    messages: [for (final m in asList(j['messages'])) parseMessage(m)],
    participants: participants,
    readMarkers: [
      for (final m in asList(j['members']))
        ConnectReadMarker(participantId: str(asMap(m)['userId']) ?? '', lastReadAt: date(asMap(m)['lastReadAt']), lastDeliveredAt: date(asMap(m)['lastDeliveredAt'])),
    ],
    pins: [for (final p in asList(j['pins'])) parsePinned(p)],
    hasMore: j['hasMore'] == true,
  );
}

ConnectPinned parsePinned(Object? raw) {
  final j = asMap(raw);
  return ConnectPinned(message: parseMessage(j['message']), pinnedBy: str(j['pinnedBy']) ?? '', pinnedAt: date(j['pinnedAt']) ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true));
}

ConnectReach parseReach(Object? raw) {
  final j = asMap(raw);
  return ConnectReach(app: j['app'] == true, browser: j['browser'] == true, zalo: j['zalo'] == true, joined: j['joined'] == true, lastSeenAt: date(j['lastSeenAt']));
}

ConnectShareLevel shareLevelOf(Object? v) => switch (v?.toString()) {
  'unit' => ConnectShareLevel.unit,
  'company' => ConnectShareLevel.company,
  _ => ConnectShareLevel.private,
};

ConnectCustomerInfo parseCustomerInfo(Object? raw) {
  final j = asMap(raw);
  return ConnectCustomerInfo(
    id: str(j['id']) ?? '',
    displayName: str(j['displayName']) ?? '',
    phone: str(j['phone']),
    joinedAt: date(j['createdAt']),
    verified: j['verification'] == 'verified' || j['phoneVerified'] == true,
    pending: j['pending'] == true,
    reach: parseReach(j['reach']),
    shareLevel: shareLevelOf(j['shareLevel']),
    ownerName: str(j['ownerName']),
    canShare: j['canShare'] == true,
    blocked: j['status'] == 'blocked',
  );
}

/// Trang mục chia sẻ (cùng dạng `ChatSharedPage` của chat nội bộ).
ConnectSharedPage parseSharedPage(Object? raw) {
  final j = asMap(raw);
  return ConnectSharedPage(
    items: [
      for (final it in asList(j['items']))
        () {
          final m = asMap(it);
          return ConnectSharedItem(
            kind: switch (str(m['kind'])) {
              'media' => ConnectSharedKind.media,
              'link' => ConnectSharedKind.link,
              _ => ConnectSharedKind.file,
            },
            key: str(m['key']) ?? '',
            messageId: str(m['messageId']) ?? '',
            senderId: str(m['senderId']) ?? '',
            createdAt: date(m['createdAt']) ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
            attachment: m['attachment'] is Map ? parseAttachment(m['attachment']) : null,
            url: str(m['url']),
            isVideo: m['isVideo'] == true,
          );
        }(),
    ],
    hasMore: j['hasMore'] == true,
    nextBefore: str(j['nextBefore']),
    nextAfter: str(j['nextAfter']),
  );
}

ConnectDirectoryCustomer parseDirectoryCustomer(Object? raw) {
  final j = asMap(raw);
  return ConnectDirectoryCustomer(
    id: str(j['id']) ?? '',
    displayName: str(j['displayName']) ?? '',
    phone: str(j['phone']),
    verified: j['verification'] == 'verified' || j['phoneVerified'] == true,
    pending: j['pending'] == true,
    blocked: j['status'] == 'blocked',
    reach: parseReach(j['reach']),
    shareLevel: shareLevelOf(j['shareLevel']),
    ownerUserId: str(j['ownerUserId']),
    ownerName: str(j['ownerName']),
    canShare: j['canShare'] == true,
    conversationId: str(j['conversationId']),
  );
}

/// `GET customers/:id/access`: phụ trách, đồng nghiệp cùng xem (`colleagues`), lượt giao trao đổi (`shares`).
ConnectCustomerAccess parseCustomerAccess(Object? raw) {
  final j = asMap(raw);
  return ConnectCustomerAccess(
    shareLevel: shareLevelOf(j['shareLevel']),
    ownerUserId: str(j['ownerUserId']),
    ownerName: str(j['ownerName']),
    canShare: j['canShare'] == true,
    colleagues: [
      for (final c in asList(j['colleagues']))
        if (str(asMap(c)['userId']) != null) ConnectColleague(userId: str(asMap(c)['userId'])!, name: str(asMap(c)['name']) ?? ''),
    ],
    shares: [
      for (final s in asList(j['shares']))
        if (str(asMap(s)['id']) != null)
          ConnectCustomerShare(
            id: str(asMap(s)['id'])!,
            granteeName: str(asMap(s)['granteeName']) ?? '',
            unit: asMap(s)['granteeType'] == 'unit',
            note: str(asMap(s)['note']),
            expiresAt: date(asMap(s)['expiresAt']),
          ),
    ],
  );
}

ConnectZaloSend zaloSendOf(Object? v) => switch (str(v)) {
  'sent' => ConnectZaloSend.sent,
  'failed' => ConnectZaloSend.failed,
  _ => ConnectZaloSend.off,
};

ConnectInboxStatus statusOf(Object? v) => switch (v?.toString()) {
  'pending' => ConnectInboxStatus.pending,
  'resolved' => ConnectInboxStatus.resolved,
  _ => ConnectInboxStatus.open,
};

/// `StaffConversation`: hội thoại + trạng thái, phân công, nhãn, khách (CHỈ nhân viên).
ConnectInboxItem parseStaffConversation(Object? raw, {required String selfId}) {
  final j = asMap(raw);
  return ConnectInboxItem(
    conversation: parseConversation(j, selfId: selfId),
    status: statusOf(j['status']),
    assigneeId: str(j['assignedUserId']),
    assigneeName: str(j['assignedName']),
    labels: [for (final l in asList(j['labels'])) str(asMap(l)['name']) ?? ''],
    customer: j['customer'] is Map ? parseCustomerInfo(j['customer']) : null,
  );
}

/// Kết quả "Mời khách nhanh" (`QuickInviteResponse`). [linkOf] ghép đường dẫn với địa chỉ cổng khách.
ConnectQuickInvite parseQuickInvite(Object? raw, {required String selfId, required String Function(String path) linkOf}) {
  final j = asMap(raw);
  final item = j['conversation'] is Map ? parseStaffConversation(j['conversation'], selfId: selfId) : null;
  final path = str(j['path']);
  return ConnectQuickInvite(
    outcome: switch (str(j['outcome'])) {
      'relinked' => ConnectQuickInviteOutcome.relinked,
      'existing' => ConnectQuickInviteOutcome.existing,
      'reentry' => ConnectQuickInviteOutcome.reentry,
      _ => ConnectQuickInviteOutcome.created,
    },
    conversationId: str(j['conversationId']) ?? item?.conversation.id ?? '',
    title: item?.conversation.title ?? '',
    item: item,
    link: path == null || path.isEmpty ? null : linkOf(path),
    zalo: zaloSendOf(j['zalo']),
    phone: item?.customer?.phone,
    expiresAt: date(j['expiresAt']),
    shortCode: (str(j['shortCode']) ?? '').isEmpty ? null : str(j['shortCode']),
  );
}

/// Phiên khách từ `CustomerSessionResponse`.
CustomerSession parseSessionResponse(Object? raw) {
  final j = asMap(raw);
  final p = asMap(j['profile']);
  return CustomerSession(
    accountId: str(p['id']) ?? '',
    displayName: str(p['displayName']) ?? '',
    tenantCode: (str(p['tenantCode']) ?? '').toLowerCase(),
    tenantName: str(p['tenantName']) ?? '',
    accessToken: str(j['accessToken']) ?? '',
    refreshToken: str(j['refreshToken']),
    expiresAt: date(j['accessExpiresAt']),
    verified: p['verification'] == 'verified',
    logoUrl: str(p['logoUrl']),
    joinedConversationId: str(j['joinedConversationId']),
  );
}

/// Thẻ danh tính từ `IdentitySessionResponse`.
CustomerIdentity parseIdentityResponse(Object? raw) {
  final j = asMap(raw);
  final id = asMap(j['identity']);
  return CustomerIdentity(
    identityId: str(id['id']) ?? '',
    displayName: str(id['displayName']) ?? '',
    accessToken: str(j['accessToken']) ?? '',
    refreshToken: str(j['refreshToken']),
    expiresAt: date(j['accessExpiresAt']),
    workspaces: [
      for (final t in asList(j['tenants']))
        ConnectWorkspace(
          tenantCode: (str(asMap(t)['tenantCode']) ?? '').toLowerCase(),
          tenantName: str(asMap(t)['tenantName']) ?? '',
          logoUrl: str(asMap(t)['logoUrl']),
          unreadCount: asMap(t)['unread'] is num ? (asMap(t)['unread'] as num).toInt() : 0,
        ),
    ],
  );
}
