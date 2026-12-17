package com.savina.epcall;

import android.app.ActivityManager;
import android.app.KeyguardManager;
import android.content.Context;
import android.content.SharedPreferences;
import android.util.Log;

import java.util.List;
import java.util.Map;

/**
 * Xử lý gói FCM {@code call.incoming}/{@code call.cancelled} HOÀN TOÀN Ở TẦNG NATIVE, ngay khi gói đến (kể cả khi app vừa bị vuốt
 * tắt khỏi đa nhiệm và tiến trình mới được hệ thống dựng lại): không khởi động engine Flutter, không chờ isolate Dart. Dùng chung
 * bộ nhớ chống trùng với Dart ({@link CallPushLogic#STATE_KEY} trong FlutterSharedPreferences) nên isolate nền của
 * firebase_messaging (vẫn chạy song song) sẽ thấy "đã xử lý" và không đổ chuông lần hai.
 */
public final class EpCallPushHandler {
  private static final String TAG = "EpCallPush";
  private static final String PREFS = "FlutterSharedPreferences";
  private static final Object LOCK = new Object();

  private EpCallPushHandler() {}

  /** Kết quả cho bên gọi (và log). */
  public enum Outcome { NOT_CALL_PUSH, FOREGROUND_LEFT_TO_FLUTTER, RANG, IGNORED, DISMISSED, CANCEL_RECORDED, FAILED }

  /**
   * @return {@code NOT_CALL_PUSH} nếu không phải gói cuộc gọi (để Flutter/Firebase xử lý như cũ);
   *     {@code FOREGROUND_LEFT_TO_FLUTTER} nếu app đang mở trên màn hình (màn cuộc gọi trong app lo, đã có chuông/rung của app).
   */
  public static Outcome handle(Context context, Map<String, String> data, long sentAtMs) {
    if (!CallPushLogic.isCallPush(data)) return Outcome.NOT_CALL_PUSH;
    Context app = context.getApplicationContext() != null ? context.getApplicationContext() : context;
    try {
      if (isApplicationForeground(app)) return Outcome.FOREGROUND_LEFT_TO_FLUTTER;
      long now = System.currentTimeMillis();
      if (CallPushLogic.isCancelledType(CallPushLogic.typeOf(data))) return cancel(app, data, now);
      return incoming(app, data, sentAtMs, now);
    } catch (Exception e) {
      Log.w(TAG, "native call push failed", e);
      return Outcome.FAILED;
    }
  }

  private static Outcome incoming(Context app, Map<String, String> data, long sentAtMs, long now) {
    CallPushLogic.Incoming incoming = CallPushLogic.parseIncoming(data, sentAtMs);
    CallPushLogic.Verdict[] verdict = {CallPushLogic.Verdict.INVALID};
    transact(app, state -> {
      state.prune(now);
      verdict[0] = CallPushLogic.decideIncoming(incoming, state, now);
      if (verdict[0] != CallPushLogic.Verdict.RING) return;
      // Đặt chỗ ngay trong cùng bước ghi để gói thứ hai (cùng callId, hoặc isolate Dart) thấy "trùng".
      state.markSeen(incoming.callId, now).startRinging(incoming.callId, now + incoming.ringForMs(now));
    });
    Log.i(TAG, "incoming " + (incoming == null ? "?" : incoming.callId) + " -> " + verdict[0]);
    if (verdict[0] != CallPushLogic.Verdict.RING) return Outcome.IGNORED;
    long ringFor = incoming.ringForMs(now);
    if (ringFor <= 0) return Outcome.IGNORED;
    EpCallNotifier.Args a = new EpCallNotifier.Args();
    a.payload = incoming.notificationPayload();
    a.title = incoming.title();
    a.body = incoming.body();
    a.caller = incoming.callerLabel();
    a.video = incoming.video;
    a.timeoutMs = ringFor;
    return new EpCallNotifier(app).show(a) ? Outcome.RANG : Outcome.FAILED;
  }

  private static Outcome cancel(Context app, Map<String, String> data, long now) {
    String callId = CallPushLogic.parseCancelCallId(data);
    if (callId == null) return Outcome.IGNORED;
    boolean[] dismiss = {false};
    transact(app, state -> {
      state.prune(now);
      dismiss[0] = callId.equals(state.ringingId);
      state.markCancelled(callId, now).stopRinging(callId).removePendingDecline(callId);
    });
    Log.i(TAG, "cancelled " + callId + " dismiss=" + dismiss[0]);
    if (dismiss[0]) {
      new EpCallNotifier(app).cancel();
      return Outcome.DISMISSED;
    }
    return Outcome.CANCEL_RECORDED;
  }

  private interface Change {
    void apply(CallPushLogic.State state);
  }

  private static void transact(Context app, Change change) {
    synchronized (LOCK) {
      SharedPreferences prefs = app.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
      CallPushLogic.State state = CallPushLogic.State.fromJson(prefs.getString(CallPushLogic.STATE_KEY, null));
      change.apply(state);
      prefs.edit().putString(CallPushLogic.STATE_KEY, state.toJson()).commit();
    }
  }

  /** Giống {@code FlutterFirebaseMessagingUtils.isApplicationForeground}: máy khoá thì coi như không ở trước mặt. */
  static boolean isApplicationForeground(Context context) {
    KeyguardManager keyguard = (KeyguardManager) context.getSystemService(Context.KEYGUARD_SERVICE);
    if (keyguard != null && keyguard.isKeyguardLocked()) return false;
    ActivityManager am = (ActivityManager) context.getSystemService(Context.ACTIVITY_SERVICE);
    if (am == null) return false;
    List<ActivityManager.RunningAppProcessInfo> processes = am.getRunningAppProcesses();
    if (processes == null) return false;
    String pkg = context.getPackageName();
    for (ActivityManager.RunningAppProcessInfo p : processes) {
      if (p.importance == ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND && p.processName.equals(pkg)) return true;
    }
    return false;
  }
}
