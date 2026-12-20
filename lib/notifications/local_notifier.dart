import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:img_syncer/global.dart';

/// iOS 后台同步本地通知封装。
///
/// 通过 platform channel `com.example.img_syncer/notifications` 与 native 端
/// （`ios/Runner/AppDelegate.swift` 的 `registerAppChannels`）通信：
/// - `requestAuthorization` / `checkAuthorizationStatus`：查询/申请通知权限
/// - `sendLocalNotification`：投递本地通知（`isPassive: true` 对应 iOS
///   `UNNotificationInterruptionLevel.passive`，不响铃、不亮屏）
///
/// 设计约束：
/// - `succeeded == 0` 时静默不发（避免夜间后台同步无新照片时打扰用户）
/// - 不在首启自动请求权限；调用方需显式调用 [requestNotificationPermission]
/// - `l10n` 为 `global.dart` 中的全局变量，调用前须确保已通过 [initI18n] 初始化
class LocalNotifier {
  static const _channel = MethodChannel('com.example.img_syncer/notifications');

  /// 请求通知权限。返回 granted bool。
  ///
  /// native 端对应 `requestAuthorization`，调用
  /// `UNUserNotificationCenter.requestAuthorization(options: [.alert, .sound, .badge])`。
  /// 返回 true 表示用户授权，false 表示拒绝；native 抛错时透传 [PlatformException]。
  static Future<bool> requestNotificationPermission() async {
    final result = await _channel.invokeMethod('requestAuthorization');
    return result == true;
  }

  /// 检查通知授权状态。
  ///
  /// native 端对应 `checkAuthorizationStatus`，读取
  /// `UNUserNotificationCenter.getNotificationSettings().authorizationStatus`。
  static Future<bool> checkAuthorizationStatus() async {
    final result = await _channel.invokeMethod('checkAuthorizationStatus');
    return result == true;
  }

  /// 发送同步完成通知。
  ///
  /// - [succeeded] 成功上传张数；== 0 时静默不发（避免每夜打扰）。
  /// - [failed] 失败张数；> 0 时使用带失败数的文案。
  /// - `isPassive: true` 让 iOS 标记为 passive interruption level。
  static Future<void> sendSyncCompleteNotification({
    required int succeeded,
    required int failed,
  }) async {
    if (succeeded == 0) return;
    final title = l10n.bgSyncSuccessNotificationTitle;
    final body = failed > 0
        ? l10n.bgSyncSuccessNotificationBodyWithFailures(succeeded, failed)
        : l10n.bgSyncSuccessNotificationBody(succeeded);
    await _channel.invokeMethod('sendLocalNotification', {
      'title': title,
      'body': body,
      'isPassive': true,
    });
  }
}

/// Notificaciones de progreso de sincronización (Android/iOS).
/// Solo si Ángel las activa en Ajustes (wd_notifications).
class SyncNotifier {
  static const _channel = MethodChannel('com.example.img_syncer/notifications');
  static DateTime? _lastShown;

  static Future<bool> _enabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool('wd_notifications') ?? false;
  }

  static Future<void> showProgress(int completed, int total) async {
    if (!await _enabled()) return;
    final now = DateTime.now();
    if (_lastShown != null &&
        now.difference(_lastShown!) < const Duration(milliseconds: 700) &&
        completed < total) {
      return;
    }
    _lastShown = now;
    try {
      await _channel.invokeMethod('showSyncProgress', {
        'title': 'wdFotos',
        'body': '${l10n.syncingNotification}: $completed/$total',
        'progress': completed,
        'max': total,
      });
    } catch (_) {}
  }

  static Future<void> showComplete(int completed, int failed) async {
    if (!await _enabled()) return;
    try {
      await _channel.invokeMethod('sendLocalNotification', {
        'title': 'wdFotos',
        'body':
            '${l10n.syncCompleteNotification}: $completed${failed > 0 ? ' ($failed)' : ''}',
        'isPassive': false,
      });
      await _channel.invokeMethod('cancelSyncProgress');
    } catch (_) {}
  }

  static Future<void> cancel() async {
    try {
      await _channel.invokeMethod('cancelSyncProgress');
    } catch (_) {}
  }
}
