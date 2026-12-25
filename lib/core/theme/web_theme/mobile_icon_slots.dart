// Mã "Vị trí sử dụng icon" mà app mobile vẽ (web: Super admin → Thư viện icon → Vị trí sử dụng icon, lọc "Có trên mobile").
//
// Nguồn: web `packages/shared/brand-icon/src/lib/mobile-slots.ts`, bản chép ở `tool/mobile-icon-slots.json` (lấy từ web
// `packages/shared/brand-icon/mobile/mobile-icon-slots.json`). Thêm/bớt vị trí: sửa ở web, sinh lại JSON ở web, chép JSON sang
// đây rồi sửa hằng số dưới; test `test/core/theme/mobile_icon_slots_test.dart` báo khi hai bên lệch hoặc code dùng mã lạ.
//
// Mỗi vị trí vẽ bằng `BrandSlotIcon` / `BrandAssetTile`: web chưa gán icon thì giữ icon Lucide (hoặc ảnh) sẵn có, gán rồi thì
// vẽ icon web, tự cập nhật khi manifest đổi.

abstract final class MobileIconSlots {
  // ---- Chỉ có trên mobile (web: nhóm "Ứng dụng di động", nhãn Mobile) ----
  static const accountSupport = 'mobile.account.support';
  static const chatCustomers = 'mobile.chat.customers';
  static const chatInternal = 'mobile.chat.internal';
  static const chatWork = 'mobile.chat.work';
  static const connectCustomers = 'mobile.connect.customers';
  static const connectInbox = 'mobile.connect.inbox';
  /// Mã cũ của ô "Mời khách" ở màn hình chính (đã bỏ). Giữ để cấu hình icon đã lưu không lỗi, KHÔNG vẽ nữa: nút Mời khách dùng
  /// [connectActionInvite] (thống nhất web / mobile / trợ lý). Nằm trong [retired].
  static const connectInvite = 'mobile.connect.invite';
  static const connectSettings = 'mobile.connect.settings';
  static const correspondenceOverview = 'mobile.correspondence.overview';
  static const correspondenceReports = 'mobile.correspondence.reports';
  static const crmCustomers = 'mobile.crm.customers';
  static const crmOverview = 'mobile.crm.overview';
  static const crmReports = 'mobile.crm.reports';
  static const crmSettings = 'mobile.crm.settings';
  static const financeOverview = 'mobile.finance.overview';
  static const financeReports = 'mobile.finance.reports';
  static const homeAttention = 'mobile.home.attention';
  static const homeMetricApps = 'mobile.home.metric-apps';
  static const homeMetricUsers = 'mobile.home.metric-users';
  static const hrmDashboard = 'mobile.hrm.dashboard';
  static const hrmEmployees = 'mobile.hrm.employees';
  static const hrmMyLeave = 'mobile.hrm.my-leave';
  static const hrmPunch = 'mobile.hrm.punch';
  static const inventoryOverview = 'mobile.inventory.overview';
  static const inventoryReports = 'mobile.inventory.reports';
  static const mailArchive = 'mobile.mail.archive';
  static const mailDrafts = 'mobile.mail.drafts';
  static const mailFolder = 'mobile.mail.folder';
  static const mailInbox = 'mobile.mail.inbox';
  static const mailJunk = 'mobile.mail.junk';
  static const mailSent = 'mobile.mail.sent';
  static const mailTrash = 'mobile.mail.trash';
  static const mailUnified = 'mobile.mail.unified';
  static const maintenanceOverview = 'mobile.maintenance.overview';
  static const notificationIdentity = 'mobile.notification.identity';
  static const procedureOverview = 'mobile.procedure.overview';
  static const socialDirectory = 'mobile.social.directory';
  static const socialPending = 'mobile.social.pending';
  static const socialScheduled = 'mobile.social.scheduled';
  static const socialWall = 'mobile.social.wall';
  static const workspaceCustomers = 'mobile.workspace.customers';
  static const workspaceReports = 'mobile.workspace.reports';

  static const accountLanguage = 'mobile.account.language';
  static const accountPlan = 'mobile.account.plan';
  static const accountSecurityPolicy = 'mobile.account.security-policy';
  static const accountVersion = 'mobile.account.version';
  static const appUpdateInstall = 'mobile.app-update.install';
  static const appUpdateNotice = 'mobile.app-update.notice';
  static const applicationsValue = 'mobile.applications.value';
  static const calendarRefresh = 'mobile.calendar.refresh';
  /// Nút "Đồng bộ lịch điện thoại" trên thanh đầu màn Lịch biểu.
  static const calendarSync = 'mobile.calendar.sync';
  static const callAllowMedia = 'mobile.call.allow-media';
  static const callAudioBluetooth = 'mobile.call.audio-bluetooth';
  static const callAudioEarpiece = 'mobile.call.audio-earpiece';
  static const callAudioOff = 'mobile.call.audio-off';
  static const callAudioSpeaker = 'mobile.call.audio-speaker';
  static const callAudioWired = 'mobile.call.audio-wired';
  static const callHostMenu = 'mobile.call.host-menu';
  static const callPushGuide = 'mobile.call.push-guide';
  static const callPushGuideShow = 'mobile.call.push-guide-show';
  static const callPushGuideTest = 'mobile.call.push-guide-test';
  static const chatComposerCamera = 'mobile.chat.composer.camera';
  static const chatComposerContactCard = 'mobile.chat.composer.contact-card';
  static const chatComposerVoiceCancel = 'mobile.chat.composer.voice-cancel';
  static const chatContactCardCall = 'mobile.chat.contact-card.call';
  static const chatContactCardCopy = 'mobile.chat.contact-card.copy';
  static const chatContactCardPhone = 'mobile.chat.contact-card.phone';
  static const chatMessageShare = 'mobile.chat.message.share';
  static const chatShareOut = 'mobile.chat.share-out';
  static const commonCreateFab = 'mobile.common.create-fab';
  static const connectBiometric = 'mobile.connect.biometric';
  static const connectEntryHelp = 'mobile.connect.entry.help';
  static const connectEntryPasteLink = 'mobile.connect.entry.paste-link';
  static const connectPortalMore = 'mobile.connect.portal.more';
  static const connectReminderDelete = 'mobile.connect.reminder.delete';
  static const filePreviewDelete = 'mobile.file-preview.delete';
  static const filePreviewOpenExternal = 'mobile.file-preview.open-external';
  static const filePreviewPlay = 'mobile.file-preview.play';
  static const filePreviewShare = 'mobile.file-preview.share';
  static const filePreviewViewMode = 'mobile.file-preview.view-mode';
  static const homeMenu = 'mobile.home.menu';
  static const incomingShareMail = 'mobile.incoming-share.mail';
  static const incomingShareSend = 'mobile.incoming-share.send';
  static const modulePowerQuality = 'mobile.module.power-quality';
  static const modulesViewGrid = 'mobile.modules.view-grid';
  static const modulesViewList = 'mobile.modules.view-list';
  static const personalReset = 'mobile.personal.reset';
  static const tabletRefresh = 'mobile.tablet.refresh';
  static const tabletSettings = 'mobile.tablet.settings';
  static const usersOrgProfile = 'mobile.users.org-profile';
  static const usersRowMenu = 'mobile.users.row-menu';

  // ---- ERP Connect (web: nhóm "ERP Connect", dùng chung web + mobile; danh sách chung với web/trợ lý) ----
  static const connectGroupCompany = 'connect.group.company';
  static const connectInboxMine = 'connect.inbox.mine';
  static const connectInboxWaiting = 'connect.inbox.waiting';
  static const connectInboxAll = 'connect.inbox.all';
  static const connectInboxDone = 'connect.inbox.done';
  static const connectActionInvite = 'connect.action.invite';
  static const connectActionDone = 'connect.action.done';
  static const connectActionHandover = 'connect.action.handover';
  static const connectActionTransfer = 'connect.action.transfer';
  static const connectActionCreateGroup = 'connect.action.create-group';
  static const connectActionRelink = 'connect.action.relink';
  static const connectActionQrDownload = 'connect.action.qr-download';
  static const connectActionCompanyQr = 'connect.action.company-qr';
  static const connectActionCopyLink = 'connect.action.copy-link';
  static const connectProfileErp = 'connect.profile.erp';
  static const connectProfileCallHistory = 'connect.profile.call-history';
  static const connectMemberMenu = 'connect.member.menu';
  static const connectPortalTabChat = 'connect.portal.tab.chat';
  static const connectPortalTabOrders = 'connect.portal.tab.orders';
  static const connectPortalTabContacts = 'connect.portal.tab.contacts';
  static const connectPortalTabSettings = 'connect.portal.tab.settings';
  static const connectPortalSpaceWork = 'connect.portal.space.work';
  static const connectPortalSpacePersonal = 'connect.portal.space.personal';
  static const connectPortalCall = 'connect.portal.call';
  static const connectPortalVideo = 'connect.portal.video';
  static const connectPortalSettingsProfile = 'connect.portal.settings.profile';
  static const connectPortalSettingsSecurity = 'connect.portal.settings.security';
  static const connectPortalSettingsPrivacy = 'connect.portal.settings.privacy';
  static const connectPortalSettingsCalls = 'connect.portal.settings.calls';
  static const connectPortalSettingsNotify = 'connect.portal.settings.notify';
  static const connectPortalSettingsStorage = 'connect.portal.settings.storage';
  static const connectPortalSettingsLanguage = 'connect.portal.settings.language';
  static const connectPortalSettingsTerms = 'connect.portal.settings.terms';
  static const connectPortalSettingsMethods = 'connect.portal.settings.methods';
  static const connectPortalSettingsDelete = 'connect.portal.settings.delete';
  static const connectPortalSettingsClaim = 'connect.portal.settings.claim';
  static const connectPortalSettingsCompanies = 'connect.portal.settings.companies';
  static const connectModerateRemove = 'connect.moderate.remove';
  static const connectModerateLock = 'connect.moderate.lock';
  static const connectModerateUnlock = 'connect.moderate.unlock';
  static const connectAccessLog = 'connect.access-log';
  static const connectCardOrder = 'connect.card.order';
  static const connectCardContract = 'connect.card.contract';
  static const connectCardPaymentTerm = 'connect.card.payment-term';
  static const connectCardWarranty = 'connect.card.warranty';
  static const connectCardPromotion = 'connect.card.promotion';
  static const connectCardReceivable = 'connect.card.receivable';
  static const connectCardProject = 'connect.card.project';
  static const connectCardTask = 'connect.card.task';
  static const connectCardIncident = 'connect.card.incident';

  // ---- Email khôi phục + quên mật khẩu (dùng chung web / mobile / trợ lý) ----
  static const authForgotPassword = 'auth.forgot-password';
  static const profileRecoveryEmail = 'profile.recovery-email';

  // ---- Vị trí web có sẵn, mobile dùng lại cho cùng chức năng (web: nhãn Web + Mobile) ----
  static const brandLogo = 'brand.logo';
  static const dashboardApprovals = 'dashboard.approvals';
  static const dashboardMaintenanceIncidents = 'dashboard.maintenance-incidents';
  static const dashboardProcedureTasks = 'dashboard.procedure-tasks';
  static const headerAssistant = 'header.assistant';
  static const headerNotifications = 'header.notifications';
  static const moduleAssistant = 'module.assistant';
  static const moduleCalendar = 'module.calendar';
  static const moduleChat = 'module.chat';
  static const moduleCorrespondence = 'module.correspondence';
  static const moduleCrm = 'module.crm';
  static const moduleFinance = 'module.finance';
  static const moduleHrm = 'module.hrm';
  static const moduleInventory = 'module.inventory';
  static const moduleMail = 'module.mail';
  static const moduleMaintenance = 'module.maintenance';
  static const moduleProcedure = 'module.procedure';
  static const moduleReport = 'module.report';
  static const moduleShared = 'module.shared';
  static const moduleSocial = 'module.social';
  static const moduleWorkspace = 'module.workspace';
  static const navAccount = 'nav.account';
  static const navAppearance = 'nav.appearance';
  static const navApplications = 'nav.applications';
  static const navAuthorization = 'nav.authorization';
  static const navDashboard = 'nav.dashboard';
  static const navOrganization = 'nav.organization';
  static const navUsers = 'nav.users';
  static const notificationFinance = 'notification.finance';
  static const notificationHrm = 'notification.hrm';
  static const notificationInventory = 'notification.inventory';
  static const notificationMaintenance = 'notification.maintenance';
  static const notificationProcedure = 'notification.procedure';
  static const notificationSystem = 'notification.system';
  static const notificationSocial = 'notification.social';
  static const notificationWorkspace = 'notification.workspace';
  static const shellHome = 'shell.home';
  static const shellLogout = 'shell.logout';
  static const sidebarCorrespondenceArchive = 'sidebar.correspondence.archive';
  static const sidebarCorrespondenceIncoming = 'sidebar.correspondence.incoming';
  static const sidebarCorrespondenceMine = 'sidebar.correspondence.mine';
  static const sidebarCorrespondenceOutgoing = 'sidebar.correspondence.outgoing';
  static const sidebarCorrespondenceTracking = 'sidebar.correspondence.tracking';
  static const sidebarCrmActivities = 'sidebar.crm.activities';
  static const sidebarCrmContracts = 'sidebar.crm.contracts';
  static const sidebarCrmLeads = 'sidebar.crm.leads';
  static const sidebarCrmOpportunities = 'sidebar.crm.opportunities';
  static const sidebarCrmOrders = 'sidebar.crm.orders';
  static const sidebarCrmQuotes = 'sidebar.crm.quotes';
  static const sidebarCrmReceivables = 'sidebar.crm.receivables';
  static const sidebarCrmTasks = 'sidebar.crm.tasks';
  static const sidebarCrmWarranty = 'sidebar.crm.warranty';
  static const sidebarFinanceAccounts = 'sidebar.finance.accounts';
  static const sidebarFinancePayments = 'sidebar.finance.payments';
  static const sidebarFinanceReceipts = 'sidebar.finance.receipts';
  static const sidebarFinanceTransfers = 'sidebar.finance.transfers';
  static const sidebarHrmApprovals = 'sidebar.hrm.approvals';
  static const sidebarHrmAttendanceMonitor = 'sidebar.hrm.attendance-monitor';
  static const sidebarHrmLeave = 'sidebar.hrm.leave';
  static const sidebarHrmMyWork = 'sidebar.hrm.my-work';
  static const sidebarHrmPayroll = 'sidebar.hrm.payroll';
  static const sidebarHrmProfile = 'sidebar.hrm.profile';
  static const sidebarHrmRequests = 'sidebar.hrm.requests';
  static const sidebarHrmTimekeeping = 'sidebar.hrm.timekeeping';
  static const sidebarInventoryAssetsTree = 'sidebar.inventory.assets-tree';
  static const sidebarInventoryCustody = 'sidebar.inventory.custody';
  static const sidebarInventoryStock = 'sidebar.inventory.stock';
  static const sidebarMaintenanceHistory = 'sidebar.maintenance.history';
  static const sidebarMaintenanceMatrix = 'sidebar.maintenance.matrix';
  static const sidebarMaintenanceOccurrences = 'sidebar.maintenance.occurrences';
  static const sidebarMaintenanceSchedules = 'sidebar.maintenance.schedules';
  static const sidebarProcedureRaci = 'sidebar.procedure.raci';
  static const sidebarProcedureWorkspace = 'sidebar.procedure.workspace';
  static const sidebarSharedLibrary = 'sidebar.shared.library';
  static const sidebarSharedNas = 'sidebar.shared.nas';
  static const sidebarSocialBirthday = 'sidebar.social.birthday';
  static const sidebarSocialFeed = 'sidebar.social.feed';
  static const sidebarSocialGroups = 'sidebar.social.groups';
  static const sidebarSocialSaved = 'sidebar.social.saved';
  static const sidebarWorkspaceDocuments = 'sidebar.workspace.documents';
  static const sidebarWorkspaceMyWork = 'sidebar.workspace.my-work';
  static const sidebarWorkspaceProjects = 'sidebar.workspace.projects';
  static const sidebarWorkspaceTasks = 'sidebar.workspace.tasks';

  // ---- Vị trí mới dùng chung web + mobile (đợt icon đầy đủ 24/12) ----
  // Giao diện
  static const appearanceHomeHero = 'appearance.home-hero';
  // Ứng dụng phân hệ
  static const applicationsPlanBadge = 'applications.plan-badge';
  static const applicationsRequestActivation = 'applications.request-activation';
  // Đăng nhập
  static const authFieldIdentifier = 'auth.field.identifier';
  static const authFieldPassword = 'auth.field.password';
  static const authFieldTenant = 'auth.field.tenant';
  static const authIntroCorrespondence = 'auth.intro.correspondence';
  static const authIntroFinance = 'auth.intro.finance';
  static const authIntroHrm = 'auth.intro.hrm';
  static const authIntroInventory = 'auth.intro.inventory';
  static const authIntroProject = 'auth.intro.project';
  static const authIntroReport = 'auth.intro.report';
  static const authIntroSales = 'auth.intro.sales';
  static const authIntroStrength1 = 'auth.intro.strength-1';
  static const authIntroStrength2 = 'auth.intro.strength-2';
  static const authIntroStrength3 = 'auth.intro.strength-3';
  static const authIntroWork = 'auth.intro.work';
  // Lịch
  static const calendarEventCreate = 'calendar.event.create';
  static const calendarEventDelete = 'calendar.event.delete';
  static const calendarEventEdit = 'calendar.event.edit';
  static const calendarEventLocation = 'calendar.event.location';
  static const calendarEventRecurrence = 'calendar.event.recurrence';
  static const calendarEventRoom = 'calendar.event.room';
  static const calendarEventTime = 'calendar.event.time';
  static const calendarEventType = 'calendar.event.type';
  static const calendarEventVisibility = 'calendar.event.visibility';
  static const calendarFilterPeople = 'calendar.filter.people';
  static const calendarFleetApproveSelected = 'calendar.fleet.approve-selected';
  static const calendarFleetDispatchAddPeriod = 'calendar.fleet.dispatch-add-period';
  static const calendarFleetDispatchCancel = 'calendar.fleet.dispatch-cancel';
  static const calendarFleetDispatchCreate = 'calendar.fleet.dispatch-create';
  static const calendarFleetDispatchEdit = 'calendar.fleet.dispatch-edit';
  static const calendarFleetRequestApprove = 'calendar.fleet.request-approve';
  static const calendarFleetRequestCancel = 'calendar.fleet.request-cancel';
  static const calendarFleetRequestCreate = 'calendar.fleet.request-create';
  static const calendarFleetRequestEdit = 'calendar.fleet.request-edit';
  static const calendarFleetRequestNotify = 'calendar.fleet.request-notify';
  static const calendarFleetRequestPassengers = 'calendar.fleet.request-passengers';
  static const calendarFleetRequestProjects = 'calendar.fleet.request-projects';
  static const calendarFleetRequests = 'calendar.fleet.requests';
  static const calendarFleetVehicle = 'calendar.fleet.vehicle';
  static const calendarFormDate = 'calendar.form.date';
  static const calendarFormHelp = 'calendar.form.help';
  static const calendarFormTime = 'calendar.form.time';
  static const calendarRoomBook = 'calendar.room.book';
  // Gọi / họp
  static const callControlAddPeople = 'call.control.add-people';
  static const callControlCamera = 'call.control.camera';
  static const callControlChat = 'call.control.chat';
  static const callControlEnd = 'call.control.end';
  static const callControlLayout = 'call.control.layout';
  static const callControlMic = 'call.control.mic';
  static const callControlMinimize = 'call.control.minimize';
  static const callControlPeople = 'call.control.people';
  static const callControlRaiseHand = 'call.control.raise-hand';
  static const callControlShareLink = 'call.control.share-link';
  static const callControlSpeaker = 'call.control.speaker';
  static const callControlSwitchCamera = 'call.control.switch-camera';
  static const callEndedCallBack = 'call.ended.call-back';
  static const callHistoryGroup = 'call.history.group';
  static const callHistoryIncoming = 'call.history.incoming';
  static const callHistoryMissed = 'call.history.missed';
  static const callHistoryOutgoing = 'call.history.outgoing';
  static const callHistoryVideo = 'call.history.video';
  static const callIncomingAccept = 'call.incoming.accept';
  static const callIncomingDecline = 'call.incoming.decline';
  static const callIncomingPreview = 'call.incoming.preview';
  static const callMediaVideo = 'call.media.video';
  static const callMediaVoice = 'call.media.voice';
  static const callMeetingCopyLink = 'call.meeting.copy-link';
  static const callMeetingDetails = 'call.meeting.details';
  static const callMeetingEntry = 'call.meeting.entry';
  static const callMeetingGroupPerson = 'call.meeting.group-person';
  static const callMeetingGroupPosition = 'call.meeting.group-position';
  static const callMeetingGroupUnit = 'call.meeting.group-unit';
  static const callMeetingGuestCopy = 'call.meeting.guest-copy';
  static const callMeetingGuestHelp = 'call.meeting.guest-help';
  static const callMeetingGuestInvite = 'call.meeting.guest-invite';
  static const callMeetingInvite = 'call.meeting.invite';
  static const callMeetingJoin = 'call.meeting.join';
  static const callMeetingMenu = 'call.meeting.menu';
  static const callMeetingParticipants = 'call.meeting.participants';
  static const callMeetingRemoveGroup = 'call.meeting.remove-group';
  static const callMeetingRevoke = 'call.meeting.revoke';
  static const callMeetingSchedule = 'call.meeting.schedule';
  static const callMeetingShareChat = 'call.meeting.share-chat';
  static const callMiniOngoing = 'call.mini.ongoing';
  static const callPeopleMenu = 'call.people.menu';
  static const callPeopleMicStatus = 'call.people.mic-status';
  static const callPeoplePin = 'call.people.pin';
  static const callPeopleScreenShare = 'call.people.screen-share';
  static const callPeopleSendInvite = 'call.people.send-invite';
  static const callPrejoinJoin = 'call.prejoin.join';
  static const callStartVideo = 'call.start.video';
  static const callStartVoice = 'call.start.voice';
  // Chat nội bộ
  static const chatComposerEmoji = 'chat.composer.emoji';
  static const chatComposerFile = 'chat.composer.file';
  static const chatComposerImage = 'chat.composer.image';
  static const chatComposerLocation = 'chat.composer.location';
  static const chatComposerMore = 'chat.composer.more';
  static const chatComposerSend = 'chat.composer.send';
  static const chatComposerVoice = 'chat.composer.voice';
  static const chatConversationAddToGroup = 'chat.conversation.add-to-group';
  static const chatConversationAlias = 'chat.conversation.alias';
  static const chatConversationClearHistory = 'chat.conversation.clear-history';
  static const chatConversationDelete = 'chat.conversation.delete';
  static const chatConversationHide = 'chat.conversation.hide';
  static const chatConversationMarkRead = 'chat.conversation.mark-read';
  static const chatConversationMute = 'chat.conversation.mute';
  static const chatConversationMute1h = 'chat.conversation.mute-1h';
  static const chatConversationMute4h = 'chat.conversation.mute-4h';
  static const chatConversationMuteForever = 'chat.conversation.mute-forever';
  static const chatConversationMuteUntilMorning = 'chat.conversation.mute-until-morning';
  static const chatConversationPin = 'chat.conversation.pin';
  static const chatGroupAddMember = 'chat.group.add-member';
  static const chatGroupChangeAvatar = 'chat.group.change-avatar';
  static const chatGroupCreate = 'chat.group.create';
  static const chatGroupDissolve = 'chat.group.dissolve';
  static const chatGroupInviteCopy = 'chat.group.invite-copy';
  static const chatGroupInviteLink = 'chat.group.invite-link';
  static const chatGroupInviteRenew = 'chat.group.invite-renew';
  static const chatGroupLeave = 'chat.group.leave';
  static const chatGroupManage = 'chat.group.manage';
  static const chatGroupMemberMenu = 'chat.group.member-menu';
  static const chatGroupMembers = 'chat.group.members';
  static const chatGroupNoteCreate = 'chat.group.note-create';
  static const chatGroupNoteMenu = 'chat.group.note-menu';
  static const chatGroupNotePinned = 'chat.group.note-pinned';
  static const chatGroupNotes = 'chat.group.notes';
  static const chatGroupPollAddOption = 'chat.group.poll-add-option';
  static const chatGroupPollCreate = 'chat.group.poll-create';
  static const chatGroupPollMenu = 'chat.group.poll-menu';
  static const chatGroupPolls = 'chat.group.polls';
  static const chatGroupRemoveAvatar = 'chat.group.remove-avatar';
  static const chatGroupRename = 'chat.group.rename';
  static const chatGroupTransferOwner = 'chat.group.transfer-owner';
  static const chatListMarkAllRead = 'chat.list.mark-all-read';
  static const chatListSearch = 'chat.list.search';
  static const chatListSettings = 'chat.list.settings';
  static const chatListStartDirect = 'chat.list.start-direct';
  static const chatLocationDirections = 'chat.location.directions';
  static const chatLocationMarker = 'chat.location.marker';
  static const chatLocationOpenMap = 'chat.location.open-map';
  static const chatLocationStop = 'chat.location.stop';
  static const chatLocationTrail = 'chat.location.trail';
  static const chatMediaFiles = 'chat.media.files';
  static const chatMediaLinks = 'chat.media.links';
  static const chatMediaOpenLink = 'chat.media.open-link';
  static const chatMediaPhotos = 'chat.media.photos';
  static const chatMediaSetGroupAvatar = 'chat.media.set-group-avatar';
  static const chatMessageCopy = 'chat.message.copy';
  static const chatMessageDelete = 'chat.message.delete';
  static const chatMessageDownload = 'chat.message.download';
  static const chatMessageEdit = 'chat.message.edit';
  static const chatMessageForward = 'chat.message.forward';
  static const chatMessageMore = 'chat.message.more';
  static const chatMessagePin = 'chat.message.pin';
  static const chatMessageRemind = 'chat.message.remind';
  static const chatMessageReply = 'chat.message.reply';
  static const chatMessageViewFile = 'chat.message.view-file';
  static const chatMessageVoicePlay = 'chat.message.voice-play';
  static const chatPinPinnedMessage = 'chat.pin.pinned-message';
  static const chatPinUnpin = 'chat.pin.unpin';
  static const chatReminderCreate = 'chat.reminder.create';
  static const chatReminderDelete = 'chat.reminder.delete';
  static const chatReminderEdit = 'chat.reminder.edit';
  static const chatReminderList = 'chat.reminder.list';
  static const chatReminderPickTime = 'chat.reminder.pick-time';
  static const chatThreadInfo = 'chat.thread.info';
  static const chatThreadJumpLatest = 'chat.thread.jump-latest';
  static const chatThreadMore = 'chat.thread.more';
  static const chatThreadSearch = 'chat.thread.search';
  static const chatWorkAvatar = 'chat.work.avatar';
  static const chatWorkOpenDetail = 'chat.work.open-detail';
  static const chatWorkProject = 'chat.work.project';
  static const chatWorkProjectChannel = 'chat.work.project-channel';
  static const chatWorkTaskChannel = 'chat.work.task-channel';
  // Bình luận
  static const commentAttach = 'comment.attach';
  static const commentAttachment = 'comment.attachment';
  static const commentEdit = 'comment.edit';
  static const commentSend = 'comment.send';
  static const commentThread = 'comment.thread';
  // ERP Connect
  static const connectActionCallLink = 'connect.action.call-link';
  static const connectActionCopyCode = 'connect.action.copy-code';
  static const connectActionInfo = 'connect.action.info';
  static const connectActionMenu = 'connect.action.menu';
  static const connectActionMessage = 'connect.action.message';
  static const connectActionResendInvite = 'connect.action.resend-invite';
  static const connectActionRotateQr = 'connect.action.rotate-qr';
  static const connectActionSendZalo = 'connect.action.send-zalo';
  static const connectCardOther = 'connect.card.other';
  static const connectConversationAlias = 'connect.conversation.alias';
  static const connectConversationClearHistory = 'connect.conversation.clear-history';
  static const connectConversationDelete = 'connect.conversation.delete';
  static const connectConversationFiles = 'connect.conversation.files';
  static const connectConversationHide = 'connect.conversation.hide';
  static const connectConversationLinks = 'connect.conversation.links';
  static const connectConversationMedia = 'connect.conversation.media';
  static const connectConversationMute = 'connect.conversation.mute';
  static const connectConversationPin = 'connect.conversation.pin';
  static const connectGroupAddMember = 'connect.group.add-member';
  static const connectGroupAvatarRemove = 'connect.group.avatar-remove';
  static const connectGroupCalendar = 'connect.group.calendar';
  static const connectGroupDissolve = 'connect.group.dissolve';
  static const connectGroupEventBirthday = 'connect.group.event-birthday';
  static const connectGroupEventMeetup = 'connect.group.event-meetup';
  static const connectGroupEventOther = 'connect.group.event-other';
  static const connectGroupEventParty = 'connect.group.event-party';
  static const connectGroupEventTravel = 'connect.group.event-travel';
  static const connectGroupInviteLink = 'connect.group.invite-link';
  static const connectGroupInviteQr = 'connect.group.invite-qr';
  static const connectGroupInviteRevoke = 'connect.group.invite-revoke';
  static const connectGroupJoinRequests = 'connect.group.join-requests';
  static const connectGroupLeave = 'connect.group.leave';
  static const connectGroupManage = 'connect.group.manage';
  static const connectGroupMemberTree = 'connect.group.member-tree';
  static const connectGroupMembers = 'connect.group.members';
  static const connectGroupNotes = 'connect.group.notes';
  static const connectGroupPolls = 'connect.group.polls';
  static const connectGroupRsvpMaybe = 'connect.group.rsvp-maybe';
  static const connectGroupRsvpNo = 'connect.group.rsvp-no';
  static const connectGroupRsvpYes = 'connect.group.rsvp-yes';
  static const connectGroupSpamReport = 'connect.group.spam-report';
  static const connectInboxGroupBadge = 'connect.inbox.group-badge';
  static const connectInboxTools = 'connect.inbox.tools';
  static const connectMeetingCardCancelled = 'connect.meeting.card-cancelled';
  static const connectMeetingCardInvite = 'connect.meeting.card-invite';
  static const connectMeetingCardReminder = 'connect.meeting.card-reminder';
  static const connectMeetingCardSummary = 'connect.meeting.card-summary';
  static const connectMeetingInviteColleagues = 'connect.meeting.invite-colleagues';
  static const connectMeetingNow = 'connect.meeting.now';
  static const connectMeetingOpen = 'connect.meeting.open';
  static const connectMeetingSchedule = 'connect.meeting.schedule';
  static const connectMemberDeputy = 'connect.member.deputy';
  static const connectMemberDm = 'connect.member.dm';
  static const connectMemberRemove = 'connect.member.remove';
  static const connectMemberTransferOwner = 'connect.member.transfer-owner';
  static const connectPortalEntryInviteCode = 'connect.portal.entry.invite-code';
  static const connectPortalEntryPhone = 'connect.portal.entry.phone';
  static const connectPortalNew = 'connect.portal.new';
  static const connectPortalNotifyPrompt = 'connect.portal.notify-prompt';
  static const connectPortalPersonalAcceptRequest = 'connect.portal.personal.accept-request';
  static const connectPortalPersonalAddFriend = 'connect.portal.personal.add-friend';
  static const connectPortalPersonalBefriend = 'connect.portal.personal.befriend';
  static const connectPortalPersonalBlock = 'connect.portal.personal.block';
  static const connectPortalPersonalCalendar = 'connect.portal.personal.calendar';
  static const connectPortalPersonalCommentSend = 'connect.portal.personal.comment-send';
  static const connectPortalPersonalCreate = 'connect.portal.personal.create';
  static const connectPortalPersonalCreateGroup = 'connect.portal.personal.create-group';
  static const connectPortalPersonalDeclineRequest = 'connect.portal.personal.decline-request';
  static const connectPortalPersonalDiary = 'connect.portal.personal.diary';
  static const connectPortalPersonalDiaryComment = 'connect.portal.personal.diary-comment';
  static const connectPortalPersonalDiaryCompose = 'connect.portal.personal.diary-compose';
  static const connectPortalPersonalDiaryLike = 'connect.portal.personal.diary-like';
  static const connectPortalPersonalFriendQr = 'connect.portal.personal.friend-qr';
  static const connectPortalPersonalFriends = 'connect.portal.personal.friends';
  static const connectPortalPersonalJoinGroup = 'connect.portal.personal.join-group';
  static const connectPortalPersonalShareLink = 'connect.portal.personal.share-link';
  static const connectPortalPersonalUnfriend = 'connect.portal.personal.unfriend';
  static const connectPortalPersonalVisibilityFriends = 'connect.portal.personal.visibility-friends';
  static const connectPortalPersonalVisibilityPrivate = 'connect.portal.personal.visibility-private';
  static const connectProfileBlock = 'connect.profile.block';
  static const connectProfileCrmSuggestion = 'connect.profile.crm-suggestion';
  static const connectProfileNoteAdd = 'connect.profile.note-add';
  static const connectProfileNotes = 'connect.profile.notes';
  static const connectProfilePhoneCopy = 'connect.profile.phone-copy';
  static const connectProfilePhoneShow = 'connect.profile.phone-show';
  static const connectProfileReachApp = 'connect.profile.reach-app';
  static const connectProfileReachBrowser = 'connect.profile.reach-browser';
  static const connectProfileReachPending = 'connect.profile.reach-pending';
  static const connectProfileReachZalo = 'connect.profile.reach-zalo';
  static const connectProfileShareCompany = 'connect.profile.share-company';
  static const connectProfileSharePrivate = 'connect.profile.share-private';
  static const connectProfileShareUnit = 'connect.profile.share-unit';
  static const connectToolsPromotions = 'connect.tools.promotions';
  static const connectToolsQuickReplies = 'connect.tools.quick-replies';
  static const connectToolsQuickReplyAdd = 'connect.tools.quick-reply-add';
  static const connectToolsQuickReplyDelete = 'connect.tools.quick-reply-delete';
  static const connectToolsQuickReplyEdit = 'connect.tools.quick-reply-edit';
  static const connectToolsSavedMessages = 'connect.tools.saved-messages';
  static const connectToolsWorkHub = 'connect.tools.work-hub';
  static const connectWorkOpenInErp = 'connect.work.open-in-erp';
  // Xem tệp
  static const filePreviewDownload = 'file.preview.download';
  static const filePreviewZoomIn = 'file.preview.zoom-in';
  static const filePreviewZoomOut = 'file.preview.zoom-out';
  // Điều hướng
  static const navReports = 'nav.reports';
  // Thông báo
  static const notificationApp = 'notification.app';
  static const notificationCenterAllGroups = 'notification.center.all-groups';
  static const notificationCenterGroupFilter = 'notification.center.group-filter';
  static const notificationCenterSearch = 'notification.center.search';
  static const notificationCenterSettings = 'notification.center.settings';
  static const notificationCrm = 'notification.crm';
  // Tổ chức
  static const organizationAssignmentCreate = 'organization.assignment.create';
  static const organizationAssignmentDelete = 'organization.assignment.delete';
  static const organizationAssignmentEdit = 'organization.assignment.edit';
  static const organizationTabAssignments = 'organization.tab.assignments';
  static const organizationTabTrees = 'organization.tab.trees';
  static const organizationTreeCreate = 'organization.tree.create';
  static const organizationTreeDelete = 'organization.tree.delete';
  static const organizationTreeEdit = 'organization.tree.edit';
  static const organizationTreeOpen = 'organization.tree.open';
  // Tài khoản
  static const profileAccountType = 'profile.account-type';
  static const profileAvatarRemove = 'profile.avatar-remove';
  static const profileAvatarUpload = 'profile.avatar-upload';
  static const profileChangePassword = 'profile.change-password';
  static const profileFullName = 'profile.full-name';
  static const profileLoginEmail = 'profile.login-email';
  static const profileTenant = 'profile.tenant';
  // Chia sẻ
  static const shareLink = 'share.link';
  // Người dùng
  static const usersActionAssignRole = 'users.action.assign-role';
  static const usersActionDelete = 'users.action.delete';
  static const usersActionEdit = 'users.action.edit';
  static const usersActionToggleActive = 'users.action.toggle-active';
  static const usersCreate = 'users.create';

  /// Vị trí chỉ có trên mobile.
  static const Set<String> mobileOnly = {
    accountSupport,
    chatCustomers,
    chatInternal,
    chatWork,
    connectCustomers,
    connectInbox,
    connectInvite,
    connectSettings,
    correspondenceOverview,
    correspondenceReports,
    crmCustomers,
    crmOverview,
    crmReports,
    crmSettings,
    financeOverview,
    financeReports,
    homeAttention,
    homeMetricApps,
    homeMetricUsers,
    hrmDashboard,
    hrmEmployees,
    hrmMyLeave,
    hrmPunch,
    inventoryOverview,
    inventoryReports,
    mailArchive,
    mailDrafts,
    mailFolder,
    mailInbox,
    mailJunk,
    mailSent,
    mailTrash,
    mailUnified,
    maintenanceOverview,
    notificationIdentity,
    procedureOverview,
    socialDirectory,
    socialPending,
    socialScheduled,
    socialWall,
    workspaceCustomers,
    workspaceReports,
    accountLanguage,
    accountPlan,
    accountSecurityPolicy,
    accountVersion,
    appUpdateInstall,
    appUpdateNotice,
    applicationsValue,
    calendarRefresh,
    calendarSync,
    callAllowMedia,
    callAudioBluetooth,
    callAudioEarpiece,
    callAudioOff,
    callAudioSpeaker,
    callAudioWired,
    callHostMenu,
    callPushGuide,
    callPushGuideShow,
    callPushGuideTest,
    chatComposerCamera,
    chatComposerContactCard,
    chatComposerVoiceCancel,
    chatContactCardCall,
    chatContactCardCopy,
    chatContactCardPhone,
    chatMessageShare,
    chatShareOut,
    commonCreateFab,
    connectBiometric,
    connectEntryHelp,
    connectEntryPasteLink,
    connectPortalMore,
    connectReminderDelete,
    filePreviewDelete,
    filePreviewOpenExternal,
    filePreviewPlay,
    filePreviewShare,
    filePreviewViewMode,
    homeMenu,
    incomingShareMail,
    incomingShareSend,
    modulePowerQuality,
    modulesViewGrid,
    modulesViewList,
    personalReset,
    tabletRefresh,
    tabletSettings,
    usersOrgProfile,
    usersRowMenu,
  };

  /// Vị trí web dùng chung với mobile.
  static const Set<String> shared = {
    authForgotPassword,
    profileRecoveryEmail,
    connectGroupCompany,
    connectActionInvite,
    connectPortalSettingsProfile,
    connectPortalSettingsSecurity,
    connectPortalSettingsPrivacy,
    connectPortalSettingsCalls,
    connectPortalSettingsNotify,
    connectPortalSettingsStorage,
    connectPortalSettingsLanguage,
    connectPortalSettingsTerms,
    connectPortalSettingsMethods,
    connectPortalSettingsDelete,
    connectPortalSettingsClaim,
    connectPortalSettingsCompanies,
    connectModerateRemove,
    connectModerateLock,
    connectModerateUnlock,
    connectAccessLog,
    connectInboxMine,
    connectInboxWaiting,
    connectInboxAll,
    connectInboxDone,
    connectActionDone,
    connectActionHandover,
    connectActionTransfer,
    connectActionCreateGroup,
    connectActionRelink,
    connectActionQrDownload,
    connectActionCompanyQr,
    connectActionCopyLink,
    connectProfileErp,
    connectProfileCallHistory,
    connectMemberMenu,
    connectPortalTabChat,
    connectPortalTabOrders,
    connectPortalTabContacts,
    connectPortalTabSettings,
    connectPortalSpaceWork,
    connectPortalSpacePersonal,
    connectPortalCall,
    connectPortalVideo,
    connectCardOrder,
    connectCardContract,
    connectCardPaymentTerm,
    connectCardWarranty,
    connectCardPromotion,
    connectCardReceivable,
    connectCardProject,
    connectCardTask,
    connectCardIncident,
    brandLogo,
    dashboardApprovals,
    dashboardMaintenanceIncidents,
    dashboardProcedureTasks,
    headerAssistant,
    headerNotifications,
    moduleAssistant,
    moduleCalendar,
    moduleChat,
    moduleCorrespondence,
    moduleCrm,
    moduleFinance,
    moduleHrm,
    moduleInventory,
    moduleMail,
    moduleMaintenance,
    moduleProcedure,
    moduleReport,
    moduleShared,
    moduleSocial,
    moduleWorkspace,
    navAccount,
    navAppearance,
    navApplications,
    navAuthorization,
    navDashboard,
    navOrganization,
    navUsers,
    notificationFinance,
    notificationHrm,
    notificationInventory,
    notificationMaintenance,
    notificationProcedure,
    notificationSystem,
    notificationSocial,
    notificationWorkspace,
    shellHome,
    shellLogout,
    sidebarCorrespondenceArchive,
    sidebarCorrespondenceIncoming,
    sidebarCorrespondenceMine,
    sidebarCorrespondenceOutgoing,
    sidebarCorrespondenceTracking,
    sidebarCrmActivities,
    sidebarCrmContracts,
    sidebarCrmLeads,
    sidebarCrmOpportunities,
    sidebarCrmOrders,
    sidebarCrmQuotes,
    sidebarCrmReceivables,
    sidebarCrmTasks,
    sidebarCrmWarranty,
    sidebarFinanceAccounts,
    sidebarFinancePayments,
    sidebarFinanceReceipts,
    sidebarFinanceTransfers,
    sidebarHrmApprovals,
    sidebarHrmAttendanceMonitor,
    sidebarHrmLeave,
    sidebarHrmMyWork,
    sidebarHrmPayroll,
    sidebarHrmProfile,
    sidebarHrmRequests,
    sidebarHrmTimekeeping,
    sidebarInventoryAssetsTree,
    sidebarInventoryCustody,
    sidebarInventoryStock,
    sidebarMaintenanceHistory,
    sidebarMaintenanceMatrix,
    sidebarMaintenanceOccurrences,
    sidebarMaintenanceSchedules,
    sidebarProcedureRaci,
    sidebarProcedureWorkspace,
    sidebarSharedLibrary,
    sidebarSharedNas,
    sidebarSocialBirthday,
    sidebarSocialFeed,
    sidebarSocialGroups,
    sidebarSocialSaved,
    sidebarWorkspaceDocuments,
    sidebarWorkspaceMyWork,
    sidebarWorkspaceProjects,
    sidebarWorkspaceTasks,
    appearanceHomeHero,
    applicationsPlanBadge,
    applicationsRequestActivation,
    authFieldIdentifier,
    authFieldPassword,
    authFieldTenant,
    authIntroCorrespondence,
    authIntroFinance,
    authIntroHrm,
    authIntroInventory,
    authIntroProject,
    authIntroReport,
    authIntroSales,
    authIntroStrength1,
    authIntroStrength2,
    authIntroStrength3,
    authIntroWork,
    calendarEventCreate,
    calendarEventDelete,
    calendarEventEdit,
    calendarEventLocation,
    calendarEventRecurrence,
    calendarEventRoom,
    calendarEventTime,
    calendarEventType,
    calendarEventVisibility,
    calendarFilterPeople,
    calendarFleetApproveSelected,
    calendarFleetDispatchAddPeriod,
    calendarFleetDispatchCancel,
    calendarFleetDispatchCreate,
    calendarFleetDispatchEdit,
    calendarFleetRequestApprove,
    calendarFleetRequestCancel,
    calendarFleetRequestCreate,
    calendarFleetRequestEdit,
    calendarFleetRequestNotify,
    calendarFleetRequestPassengers,
    calendarFleetRequestProjects,
    calendarFleetRequests,
    calendarFleetVehicle,
    calendarFormDate,
    calendarFormHelp,
    calendarFormTime,
    calendarRoomBook,
    callControlAddPeople,
    callControlCamera,
    callControlChat,
    callControlEnd,
    callControlLayout,
    callControlMic,
    callControlMinimize,
    callControlPeople,
    callControlRaiseHand,
    callControlShareLink,
    callControlSpeaker,
    callControlSwitchCamera,
    callEndedCallBack,
    callHistoryGroup,
    callHistoryIncoming,
    callHistoryMissed,
    callHistoryOutgoing,
    callHistoryVideo,
    callIncomingAccept,
    callIncomingDecline,
    callIncomingPreview,
    callMediaVideo,
    callMediaVoice,
    callMeetingCopyLink,
    callMeetingDetails,
    callMeetingEntry,
    callMeetingGroupPerson,
    callMeetingGroupPosition,
    callMeetingGroupUnit,
    callMeetingGuestCopy,
    callMeetingGuestHelp,
    callMeetingGuestInvite,
    callMeetingInvite,
    callMeetingJoin,
    callMeetingMenu,
    callMeetingParticipants,
    callMeetingRemoveGroup,
    callMeetingRevoke,
    callMeetingSchedule,
    callMeetingShareChat,
    callMiniOngoing,
    callPeopleMenu,
    callPeopleMicStatus,
    callPeoplePin,
    callPeopleScreenShare,
    callPeopleSendInvite,
    callPrejoinJoin,
    callStartVideo,
    callStartVoice,
    chatComposerEmoji,
    chatComposerFile,
    chatComposerImage,
    chatComposerLocation,
    chatComposerMore,
    chatComposerSend,
    chatComposerVoice,
    chatConversationAddToGroup,
    chatConversationAlias,
    chatConversationClearHistory,
    chatConversationDelete,
    chatConversationHide,
    chatConversationMarkRead,
    chatConversationMute,
    chatConversationMute1h,
    chatConversationMute4h,
    chatConversationMuteForever,
    chatConversationMuteUntilMorning,
    chatConversationPin,
    chatGroupAddMember,
    chatGroupChangeAvatar,
    chatGroupCreate,
    chatGroupDissolve,
    chatGroupInviteCopy,
    chatGroupInviteLink,
    chatGroupInviteRenew,
    chatGroupLeave,
    chatGroupManage,
    chatGroupMemberMenu,
    chatGroupMembers,
    chatGroupNoteCreate,
    chatGroupNoteMenu,
    chatGroupNotePinned,
    chatGroupNotes,
    chatGroupPollAddOption,
    chatGroupPollCreate,
    chatGroupPollMenu,
    chatGroupPolls,
    chatGroupRemoveAvatar,
    chatGroupRename,
    chatGroupTransferOwner,
    chatListMarkAllRead,
    chatListSearch,
    chatListSettings,
    chatListStartDirect,
    chatLocationDirections,
    chatLocationMarker,
    chatLocationOpenMap,
    chatLocationStop,
    chatLocationTrail,
    chatMediaFiles,
    chatMediaLinks,
    chatMediaOpenLink,
    chatMediaPhotos,
    chatMediaSetGroupAvatar,
    chatMessageCopy,
    chatMessageDelete,
    chatMessageDownload,
    chatMessageEdit,
    chatMessageForward,
    chatMessageMore,
    chatMessagePin,
    chatMessageRemind,
    chatMessageReply,
    chatMessageViewFile,
    chatMessageVoicePlay,
    chatPinPinnedMessage,
    chatPinUnpin,
    chatReminderCreate,
    chatReminderDelete,
    chatReminderEdit,
    chatReminderList,
    chatReminderPickTime,
    chatThreadInfo,
    chatThreadJumpLatest,
    chatThreadMore,
    chatThreadSearch,
    chatWorkAvatar,
    chatWorkOpenDetail,
    chatWorkProject,
    chatWorkProjectChannel,
    chatWorkTaskChannel,
    commentAttach,
    commentAttachment,
    commentEdit,
    commentSend,
    commentThread,
    connectActionCallLink,
    connectActionCopyCode,
    connectActionInfo,
    connectActionMenu,
    connectActionMessage,
    connectActionResendInvite,
    connectActionRotateQr,
    connectActionSendZalo,
    connectCardOther,
    connectConversationAlias,
    connectConversationClearHistory,
    connectConversationDelete,
    connectConversationFiles,
    connectConversationHide,
    connectConversationLinks,
    connectConversationMedia,
    connectConversationMute,
    connectConversationPin,
    connectGroupAddMember,
    connectGroupAvatarRemove,
    connectGroupCalendar,
    connectGroupDissolve,
    connectGroupEventBirthday,
    connectGroupEventMeetup,
    connectGroupEventOther,
    connectGroupEventParty,
    connectGroupEventTravel,
    connectGroupInviteLink,
    connectGroupInviteQr,
    connectGroupInviteRevoke,
    connectGroupJoinRequests,
    connectGroupLeave,
    connectGroupManage,
    connectGroupMemberTree,
    connectGroupMembers,
    connectGroupNotes,
    connectGroupPolls,
    connectGroupRsvpMaybe,
    connectGroupRsvpNo,
    connectGroupRsvpYes,
    connectGroupSpamReport,
    connectInboxGroupBadge,
    connectInboxTools,
    connectMeetingCardCancelled,
    connectMeetingCardInvite,
    connectMeetingCardReminder,
    connectMeetingCardSummary,
    connectMeetingInviteColleagues,
    connectMeetingNow,
    connectMeetingOpen,
    connectMeetingSchedule,
    connectMemberDeputy,
    connectMemberDm,
    connectMemberRemove,
    connectMemberTransferOwner,
    connectPortalEntryInviteCode,
    connectPortalEntryPhone,
    connectPortalNew,
    connectPortalNotifyPrompt,
    connectPortalPersonalAcceptRequest,
    connectPortalPersonalAddFriend,
    connectPortalPersonalBefriend,
    connectPortalPersonalBlock,
    connectPortalPersonalCalendar,
    connectPortalPersonalCommentSend,
    connectPortalPersonalCreate,
    connectPortalPersonalCreateGroup,
    connectPortalPersonalDeclineRequest,
    connectPortalPersonalDiary,
    connectPortalPersonalDiaryComment,
    connectPortalPersonalDiaryCompose,
    connectPortalPersonalDiaryLike,
    connectPortalPersonalFriendQr,
    connectPortalPersonalFriends,
    connectPortalPersonalJoinGroup,
    connectPortalPersonalShareLink,
    connectPortalPersonalUnfriend,
    connectPortalPersonalVisibilityFriends,
    connectPortalPersonalVisibilityPrivate,
    connectProfileBlock,
    connectProfileCrmSuggestion,
    connectProfileNoteAdd,
    connectProfileNotes,
    connectProfilePhoneCopy,
    connectProfilePhoneShow,
    connectProfileReachApp,
    connectProfileReachBrowser,
    connectProfileReachPending,
    connectProfileReachZalo,
    connectProfileShareCompany,
    connectProfileSharePrivate,
    connectProfileShareUnit,
    connectToolsPromotions,
    connectToolsQuickReplies,
    connectToolsQuickReplyAdd,
    connectToolsQuickReplyDelete,
    connectToolsQuickReplyEdit,
    connectToolsSavedMessages,
    connectToolsWorkHub,
    connectWorkOpenInErp,
    filePreviewDownload,
    filePreviewZoomIn,
    filePreviewZoomOut,
    navReports,
    notificationApp,
    notificationCenterAllGroups,
    notificationCenterGroupFilter,
    notificationCenterSearch,
    notificationCenterSettings,
    notificationCrm,
    organizationAssignmentCreate,
    organizationAssignmentDelete,
    organizationAssignmentEdit,
    organizationTabAssignments,
    organizationTabTrees,
    organizationTreeCreate,
    organizationTreeDelete,
    organizationTreeEdit,
    organizationTreeOpen,
    profileAccountType,
    profileAvatarRemove,
    profileAvatarUpload,
    profileChangePassword,
    profileFullName,
    profileLoginEmail,
    profileTenant,
    shareLink,
    usersActionAssignRole,
    usersActionDelete,
    usersActionEdit,
    usersActionToggleActive,
    usersCreate,
  };

  static const Set<String> all = {...mobileOnly, ...shared};

  /// Mã còn khai (cấu hình cũ có thể đã lưu) nhưng app không vẽ nữa.
  static const Set<String> retired = {connectInvite};

  /// Vị trí icon của phân hệ theo `moduleKey` (như web `moduleSlotId`); null nếu web không có vị trí riêng.
  static String? forModuleKey(String key) => _moduleSlots[key.toLowerCase().replaceAll('_', '-').trim()];

  static const Map<String, String> _moduleSlots = {
    'workspace': moduleWorkspace,
    'hrm': moduleHrm,
    'inventory': moduleInventory,
    'maintenance': moduleMaintenance,
    'finance': moduleFinance,
    'procedure-engine': moduleProcedure,
    'procedure': moduleProcedure,
    'crm': moduleCrm,
    'shared': moduleShared,
    'social': moduleSocial,
    'assistant': moduleAssistant,
    'chat': moduleChat,
    'calendar': moduleCalendar,
    'report': moduleReport,
    'mail': moduleMail,
    'correspondence': moduleCorrespondence,
    'power-quality': modulePowerQuality,
  };
}
