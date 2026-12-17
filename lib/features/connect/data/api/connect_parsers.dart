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
    body: str(j['body']) ?? '',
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
            body: lm['isDeleted'] == true ? '' : (str(lm['excerpt']) ?? ''),
            createdAt: date(lm['createdAt']) ?? lastAt ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
            isDeleted: lm['isDeleted'] == true,
            attachments: (lm['attachmentCount'] is num && (lm['attachmentCount'] as num) > 0)
                ? [ConnectAttachment(id: '', fileName: '', contentType: lm['hasImage'] == true ? 'image/*' : 'application/octet-stream', isImage: lm['hasImage'] == true)]
                : const [],
          ),
    lastMessageAt: lastAt,
    unreadCount: j['unreadCount'] is num ? (j['unreadCount'] as num).toInt() : 0,
    canLeave: kind == ConnectConversationKind.group,
    pinned: str(j['pinnedAt']) != null,
    muted: j['muted'] == true,
    markedUnread: j['markedUnread'] == true,
    myRole: myRole,
  );
}

ConnectMessagePage parsePage(Object? raw, {required String selfId}) {
  final j = asMap(raw);
  final convo = asMap(j['conversation']);
  final people = j['people'] ?? convo['people'];
  final participants = parsePeople(people, members: j['members']);
  return ConnectMessagePage(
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
