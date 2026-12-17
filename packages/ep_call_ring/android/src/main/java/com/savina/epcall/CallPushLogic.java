package com.savina.epcall;

import org.json.JSONObject;

import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.HashMap;
import java.util.Iterator;
import java.util.LinkedHashMap;
import java.util.Locale;
import java.util.Map;
import java.util.TimeZone;

/**
 * Logic THUẦN (không dùng Context/Android) của cuộc gọi đến qua push FCM, xử lý hoàn toàn ở tầng native để cuộc gọi đổ chuông
 * cả khi app bị vuốt tắt khỏi đa nhiệm mà không phải chờ engine Flutter. Phản chiếu đúng {@code call_push_logic.dart}
 * ({@code CallPushIncoming}, {@code CallPushState}, {@code decideIncoming}): cùng khoá SharedPreferences, cùng JSON, cùng luật
 * chống trùng, để native và isolate Dart cùng đọc/ghi một bộ nhớ và không đổ chuông hai lần.
 */
public final class CallPushLogic {
  private CallPushLogic() {}

  public static final String TYPE_INCOMING = "call.incoming";
  public static final String TYPE_CANCELLED = "call.cancelled";

  /** Khoá trong tệp FlutterSharedPreferences (Dart: {@code SharedPrefsCallPushStore.key} + tiền tố {@code flutter.}). */
  public static final String STATE_KEY = "flutter.ep_call_push_state_v1";

  static final long DEFAULT_RING_MS = 45_000L;
  static final long MIN_RING_MS = 1_000L;
  static final long MAX_RING_MS = 90_000L;
  static final long SEEN_KEEP_MS = 15 * 60 * 1000L;
  static final long ACTIVE_STALE_MS = 6 * 60 * 60 * 1000L;

  public enum Verdict { RING, INVALID, EXPIRED, DUPLICATE, CANCELLED, BUSY }

  /** Loại gói data: {@code call.incoming}, {@code call.cancelled} hay gói khác (để Flutter xử lý như cũ). */
  public static String typeOf(Map<String, String> data) {
    if (data == null) return "";
    String type = data.get("type");
    return type == null ? "" : type.trim();
  }

  /** Cuộc gọi của nhân viên tới KHÁCH (SVN Connect): cùng khoá, thêm {@code tenantCode}, {@code businessName}. */
  public static final String TYPE_CONNECT_INCOMING = "connect.call.incoming";
  public static final String TYPE_CONNECT_CANCELLED = "connect.call.cancelled";

  static boolean isIncomingType(String type) {
    return TYPE_INCOMING.equals(type) || TYPE_CONNECT_INCOMING.equals(type);
  }

  static boolean isCancelledType(String type) {
    return TYPE_CANCELLED.equals(type) || TYPE_CONNECT_CANCELLED.equals(type);
  }

  public static boolean isCallPush(Map<String, String> data) {
    String type = typeOf(data);
    return isIncomingType(type) || isCancelledType(type);
  }

  /* ------------------------------------------------------------ gói đến */

  public static final class Incoming {
    public final String callId;
    public final String conversationId;
    public final boolean video;
    public final String fromName;
    public final String groupName;
    public final int participantCount;
    public final long ringTimeoutMs;
    public final long expiresAtMs;
    /** Cuộc gọi Connect: dòng phụ là tên doanh nghiệp (khách) hoặc "Khách hàng" (nhân viên), không có chữ "nhóm". */
    public boolean connect;
    public String businessName = "";

    Incoming(String callId, String conversationId, boolean video, String fromName, String groupName, int participantCount,
        long ringTimeoutMs, long expiresAtMs) {
      this.callId = callId;
      this.conversationId = conversationId;
      this.video = video;
      this.fromName = fromName;
      this.groupName = groupName;
      this.participantCount = participantCount;
      this.ringTimeoutMs = ringTimeoutMs;
      this.expiresAtMs = expiresAtMs;
    }

    public String callerLabel() {
      return fromName.isEmpty() ? "Có người" : fromName;
    }

    public String title() {
      return callerLabel() + " đang gọi";
    }

    public String body() {
      String kind = video ? "Cuộc gọi video đến" : "Cuộc gọi thoại đến";
      if (connect) {
        String from = businessName.isEmpty() ? groupName : businessName;
        return from.isEmpty() ? kind : kind + " · " + from;
      }
      if (!groupName.isEmpty()) return kind + " · nhóm " + groupName;
      if (participantCount > 2) return kind + " · nhóm " + participantCount + " người";
      return kind;
    }

    public boolean isExpired(long nowMs) {
      return nowMs >= expiresAtMs;
    }

    /** Thời gian chuông còn lại: nhỏ hơn trong (ringTimeoutMs, tới expiresAt, 90 giây), không âm. */
    public long ringForMs(long nowMs) {
      long left = Math.min(ringTimeoutMs, expiresAtMs - nowMs);
      if (left > MAX_RING_MS) left = MAX_RING_MS;
      return Math.max(0, left);
    }

    /** Payload JSON gắn vào thông báo, trùng {@code CallNotificationPayload.encode()} của Dart (đọc lại khi bấm). */
    public String notificationPayload() {
      try {
        JSONObject o = new JSONObject();
        o.put("type", "ep.call");
        o.put("kind", "incoming");
        o.put("callId", callId);
        if (!callerLabel().isEmpty()) o.put("caller", callerLabel());
        o.put("media", video ? "video" : "audio");
        if (expiresAtMs > 0) o.put("expiresAtMs", expiresAtMs);
        if (!conversationId.isEmpty()) o.put("conversationId", conversationId);
        return o.toString();
      } catch (Exception e) {
        return "{}";
      }
    }
  }

  /**
   * Đọc gói {@code call.incoming}. {@code null} nếu sai type, thiếu callId hoặc không xác định được hạn. Thiếu/hỏng
   * {@code expiresAt} thì dùng {@code sentAtMs} (giờ FCM gửi) + ringTimeoutMs; cả hai không có thì bỏ qua gói.
   */
  public static Incoming parseIncoming(Map<String, String> data, long sentAtMs) {
    if (!isIncomingType(typeOf(data))) return null;
    String callId = text(data, "callId");
    if (callId.isEmpty()) return null;
    long raw = longOf(data.get("ringTimeoutMs"), -1);
    long timeout = raw <= 0 ? DEFAULT_RING_MS : raw;
    timeout = Math.max(MIN_RING_MS, Math.min(MAX_RING_MS, timeout));
    long expires = parseIsoUtc(text(data, "expiresAt"));
    if (expires <= 0 && sentAtMs > 0) expires = sentAtMs + timeout;
    if (expires <= 0) return null;
    Incoming incoming = new Incoming(
        callId,
        text(data, "conversationId"),
        "video".equals(text(data, "media")),
        text(data, "fromName"),
        text(data, "groupName"),
        (int) Math.max(0, longOf(data.get("participantCount"), 0)),
        timeout,
        expires);
    incoming.connect = TYPE_CONNECT_INCOMING.equals(typeOf(data)) || "connect".equals(text(data, "kind"));
    incoming.businessName = text(data, "businessName");
    return incoming;
  }

  /** {@code callId} của gói {@code call.cancelled}; {@code null} nếu không phải gói huỷ hợp lệ. */
  public static String parseCancelCallId(Map<String, String> data) {
    if (!isCancelledType(typeOf(data))) return null;
    String id = text(data, "callId");
    return id.isEmpty() ? null : id;
  }

  private static String text(Map<String, String> data, String key) {
    String v = data.get(key);
    return v == null ? "" : v.trim();
  }

  private static long longOf(String value, long fallback) {
    if (value == null) return fallback;
    try {
      return (long) Double.parseDouble(value.trim());
    } catch (Exception e) {
      return fallback;
    }
  }

  /** Thời điểm ISO-8601 UTC ({@code 2026-12-07T10:00:00.000Z}, có hoặc không phần mili giây) → ms epoch; {@code -1} nếu hỏng. */
  public static long parseIsoUtc(String iso) {
    if (iso == null || iso.trim().isEmpty()) return -1;
    String[] patterns = {"yyyy-MM-dd'T'HH:mm:ss.SSSX", "yyyy-MM-dd'T'HH:mm:ssX", "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", "yyyy-MM-dd'T'HH:mm:ss'Z'"};
    for (String pattern : patterns) {
      try {
        SimpleDateFormat f = new SimpleDateFormat(pattern, Locale.US);
        f.setTimeZone(TimeZone.getTimeZone("UTC"));
        f.setLenient(false);
        Date d = f.parse(iso.trim());
        if (d != null) return d.getTime();
      } catch (Exception ignored) {
      }
    }
    return -1;
  }

  /* ------------------------------------------------------------ bộ nhớ chung với Dart */

  /** Trạng thái chung ({@code CallPushState} của Dart). Bất biến theo kiểu "sao chép rồi sửa" cho gọn: mọi hàm sửa trả this. */
  public static final class State {
    public final Map<String, Long> seen = new LinkedHashMap<>();
    public final Map<String, Long> cancelled = new LinkedHashMap<>();
    public final Map<String, Long> pendingDeclines = new LinkedHashMap<>();
    public String ringingId;
    public long ringingUntilMs;
    public String activeId;
    public long activeAtMs;

    public boolean isRinging(long nowMs) {
      return ringingId != null && ringingUntilMs > nowMs;
    }

    public boolean isActive(long nowMs) {
      return activeId != null && nowMs - activeAtMs < ACTIVE_STALE_MS;
    }

    /** Bỏ dấu vết cũ (quá 15 phút), chuông đã hết, cờ cuộc gọi bị bỏ quên, từ chối quá hạn. */
    public State prune(long nowMs) {
      long cutoff = nowMs - SEEN_KEEP_MS;
      dropOlder(seen, cutoff);
      dropOlder(cancelled, cutoff);
      if (!isRinging(nowMs)) {
        ringingId = null;
        ringingUntilMs = 0;
      }
      if (!isActive(nowMs)) {
        activeId = null;
        activeAtMs = 0;
      }
      Iterator<Map.Entry<String, Long>> it = pendingDeclines.entrySet().iterator();
      while (it.hasNext()) if (it.next().getValue() <= nowMs) it.remove();
      return this;
    }

    private static void dropOlder(Map<String, Long> map, long cutoff) {
      Iterator<Map.Entry<String, Long>> it = map.entrySet().iterator();
      while (it.hasNext()) if (it.next().getValue() < cutoff) it.remove();
    }

    public State markSeen(String callId, long nowMs) {
      seen.put(callId, nowMs);
      return this;
    }

    public State markCancelled(String callId, long nowMs) {
      seen.put(callId, nowMs);
      cancelled.put(callId, nowMs);
      return this;
    }

    public State startRinging(String callId, long untilMs) {
      ringingId = callId;
      ringingUntilMs = untilMs;
      return this;
    }

    public State stopRinging(String callId) {
      if (callId != null && !callId.equals(ringingId)) return this;
      ringingId = null;
      ringingUntilMs = 0;
      return this;
    }

    public State removePendingDecline(String callId) {
      pendingDeclines.remove(callId);
      return this;
    }

    public String toJson() {
      try {
        JSONObject o = new JSONObject();
        o.put("seen", new JSONObject(new HashMap<String, Long>(seen)));
        o.put("cancelled", new JSONObject(new HashMap<String, Long>(cancelled)));
        if (ringingId != null) {
          JSONObject r = new JSONObject();
          r.put("id", ringingId);
          r.put("until", ringingUntilMs);
          o.put("ringing", r);
        } else {
          o.put("ringing", JSONObject.NULL);
        }
        if (activeId != null) {
          JSONObject a = new JSONObject();
          a.put("id", activeId);
          a.put("at", activeAtMs);
          o.put("active", a);
        } else {
          o.put("active", JSONObject.NULL);
        }
        o.put("pendingDeclines", new JSONObject(new HashMap<String, Long>(pendingDeclines)));
        return o.toString();
      } catch (Exception e) {
        return "{}";
      }
    }

    /** Đọc lại; dữ liệu hỏng/lạ thì trả trạng thái trống (không bao giờ ném). */
    public static State fromJson(String raw) {
      State s = new State();
      if (raw == null || raw.isEmpty()) return s;
      try {
        JSONObject o = new JSONObject(raw);
        readLongs(o.optJSONObject("seen"), s.seen);
        readLongs(o.optJSONObject("cancelled"), s.cancelled);
        readLongs(o.optJSONObject("pendingDeclines"), s.pendingDeclines);
        JSONObject r = o.optJSONObject("ringing");
        if (r != null && !r.optString("id", "").isEmpty()) {
          s.ringingId = r.optString("id");
          s.ringingUntilMs = r.optLong("until", 0);
        }
        JSONObject a = o.optJSONObject("active");
        if (a != null && !a.optString("id", "").isEmpty()) {
          s.activeId = a.optString("id");
          s.activeAtMs = a.optLong("at", 0);
        }
      } catch (Exception e) {
        return new State();
      }
      return s;
    }

    private static void readLongs(JSONObject from, Map<String, Long> into) {
      if (from == null) return;
      Iterator<String> keys = from.keys();
      while (keys.hasNext()) {
        String k = keys.next();
        if (k.isEmpty()) continue;
        long v = from.optLong(k, Long.MIN_VALUE);
        if (v != Long.MIN_VALUE) into.put(k, v);
      }
    }
  }

  /** Xét gói {@code call.incoming} so với bộ nhớ chung (cùng thứ tự luật với {@code decideIncoming} của Dart). */
  public static Verdict decideIncoming(Incoming incoming, State state, long nowMs) {
    if (incoming == null) return Verdict.INVALID;
    if (incoming.isExpired(nowMs)) return Verdict.EXPIRED;
    if (state.cancelled.containsKey(incoming.callId)) return Verdict.CANCELLED;
    if (state.seen.containsKey(incoming.callId)) return Verdict.DUPLICATE;
    if (state.isActive(nowMs) && !incoming.callId.equals(state.activeId)) return Verdict.BUSY;
    if (state.isRinging(nowMs) && !incoming.callId.equals(state.ringingId)) return Verdict.BUSY;
    return Verdict.RING;
  }
}
