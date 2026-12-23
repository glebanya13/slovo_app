import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../state/app_state.dart';
import 'push_service.dart';

/// Локальные напоминания утром и вечером (не путать с FCM-рассылками).
class LocalReminderService {
  LocalReminderService();

  final _plugin = FlutterLocalNotificationsPlugin();
  var _ready = false;
  void Function(String route)? onOpenRoute;

  static const _morningId = 1001;
  static const _eveningId = 1002;

  Future<void> init() async {
    if (_ready) return;
    try {
      tzdata.initializeTimeZones();
      tz.setLocalLocation(_resolveLocalLocation());
    } catch (_) {
      tz.setLocalLocation(tz.UTC);
    }

    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const ios = DarwinInitializationSettings(
      // Разрешение просим отдельно и только при включённых напоминаниях.
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    await _plugin.initialize(
      settings: const InitializationSettings(android: android, iOS: ios),
      onDidReceiveNotificationResponse: (r) {
        final route = r.payload;
        if (route != null && route.startsWith('/')) onOpenRoute?.call(route);
      },
    );
    _ready = true;
  }

  Future<void> _requestPermission() async {
    if (Platform.isAndroid) {
      await _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.requestNotificationsPermission();
    } else if (Platform.isIOS) {
      await _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >()
          ?.requestPermissions(alert: true, badge: true, sound: true);
    }
  }

  Future<void> sync(Session session) async {
    await init();
    await _plugin.cancel(id: _morningId);
    await _plugin.cancel(id: _eveningId);
    if (!session.pushEnabled) return;
    await _requestPermission();

    if (session.morningReminder) {
      await _scheduleDaily(
        id: _morningId,
        hour: session.morningHour,
        minute: session.morningMinute,
        title: session.hideNotificationBody ? 'Слово' : 'Доброе утро',
        body: session.hideNotificationBody
            ? 'У вас есть напоминание'
            : 'Начните день с молитвы и короткого чтения Писания',
        payload: '/pray/our_father',
      );
    }
    if (session.eveningReminder) {
      await _scheduleDaily(
        id: _eveningId,
        hour: session.eveningHour,
        minute: session.eveningMinute,
        title: session.hideNotificationBody ? 'Слово' : 'Вечерний покой',
        body: session.hideNotificationBody
            ? 'У вас есть напоминание'
            : 'Завершите день благодарностью и короткой молитвой',
        payload: '/reflection',
      );
    }
  }

  /// Подбирает часовой пояс по текущему смещению устройства без доп. нативных плагинов.
  static tz.Location _resolveLocalLocation() {
    final offset = DateTime.now().timeZoneOffset;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    for (final loc in tz.timeZoneDatabase.locations.values) {
      if (loc.timeZone(nowMs).offset == offset) return loc;
    }
    return tz.UTC;
  }

  Future<void> _scheduleDaily({
    required int id,
    required int hour,
    required int minute,
    required String title,
    required String body,
    required String payload,
  }) async {
    final now = tz.TZDateTime.now(tz.local);
    var when = tz.TZDateTime(
      tz.local,
      now.year,
      now.month,
      now.day,
      hour,
      minute,
    );
    if (!when.isAfter(now)) when = when.add(const Duration(days: 1));

    const android = AndroidNotificationDetails(
      'prayer_reminders',
      'Напоминания о молитве',
      channelDescription: 'Утренние и вечерние напоминания',
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
    );
    const ios = DarwinNotificationDetails();
    await _plugin.zonedSchedule(
      id: id,
      title: title,
      body: body,
      scheduledDate: when,
      notificationDetails: const NotificationDetails(
        android: android,
        iOS: ios,
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: DateTimeComponents.time,
      payload: payload,
    );
    debugPrint(
      'Reminder #$id scheduled at $hour:${minute.toString().padLeft(2, '0')}',
    );
  }

  Future<void> cancelAll() async {
    await init();
    await _plugin.cancel(id: _morningId);
    await _plugin.cancel(id: _eveningId);
  }
}

final localReminderProvider = Provider<LocalReminderService>(
  (ref) => LocalReminderService(),
);

Future<void> rescheduleReminders({
  required Session session,
  required LocalReminderService reminders,
  required PushService push,
}) async {
  if (session.pushEnabled) {
    await reminders.sync(session);
    await push.init(session: session);
  } else {
    await reminders.cancelAll();
    await push.reset();
  }
}
