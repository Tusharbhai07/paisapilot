import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../models.dart';
import '../pay.dart';

/// Payday reminders: a notification at 6 pm on each payday of every job with
/// reminders on, asking for that day's payslip. Scheduled on the device, so
/// they arrive even when the app is closed.
class Reminders {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;
  static bool _launched = false;

  /// Called when the user taps a reminder while the app is running.
  static void Function()? onOpen;

  static bool get supported => !kIsWeb && (Platform.isAndroid || Platform.isMacOS);

  static Future<void>? _init;

  /// Safe to call many times; the plugin is set up once.
  static Future<void> init() => _init ??= _setUp();

  static Future<void> _setUp() async {
    if (!supported) return;
    try {
      tzdata.initializeTimeZones();
      const darwin = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );
      Future<void> start(String androidIcon) => _plugin.initialize(
            settings: InitializationSettings(
              android: AndroidInitializationSettings(androidIcon),
              macOS: darwin,
            ),
            onDidReceiveNotificationResponse: (_) => onOpen?.call(),
          );
      try {
        // Added by tool/setup_android; the launcher icon is the fallback.
        await start('ic_stat_payslip');
      } catch (_) {
        await start('@mipmap/ic_launcher');
      }
      _ready = true;
      final launch = await _plugin.getNotificationAppLaunchDetails();
      _launched = launch?.didNotificationLaunchApp ?? false;
    } catch (_) {}
  }

  /// True once if the app was opened by tapping a reminder.
  static bool takeLaunch() {
    final v = _launched;
    _launched = false;
    return v;
  }

  /// Asks for permission to show notifications (Android 13+, macOS).
  static Future<bool> requestPermission() async {
    await init();
    if (!_ready) return false;
    try {
      if (Platform.isAndroid) {
        return await _plugin
                .resolvePlatformSpecificImplementation<
                    AndroidFlutterLocalNotificationsPlugin>()
                ?.requestNotificationsPermission() ??
            false;
      }
      if (Platform.isMacOS) {
        return await _plugin
                .resolvePlatformSpecificImplementation<
                    MacOSFlutterLocalNotificationsPlugin>()
                ?.requestPermissions(alert: true, sound: true) ??
            false;
      }
    } catch (_) {}
    return false;
  }

  /// Replaces all scheduled reminders with the paydays of the next 9 weeks.
  static Future<void> sync(List<Profile> profiles) async {
    await init();
    if (!_ready) return;
    try {
      await _plugin.cancelAll();
      final now = DateTime.now();
      final today = dateOnly(now);
      var id = 1;
      for (final p in profiles) {
        for (final e in p.employers) {
          if (!e.active || !e.remind) continue;
          for (final d in paydaysBetween(e, today, addDays(today, 63))) {
            final at = DateTime(d.year, d.month, d.day, 18);
            if (!at.isAfter(now) || id > 60) continue;
            await _plugin.zonedSchedule(
              id: id++,
              title: 'Payday: ${e.name}',
              body: 'Upload today\'s payslip so your pay, tax and super stay exact.',
              scheduledDate: tz.TZDateTime.from(at, tz.UTC),
              notificationDetails: const NotificationDetails(
                android: AndroidNotificationDetails(
                  'payday',
                  'Payday reminders',
                  channelDescription:
                      'Reminds you to upload your payslip on payday',
                ),
                macOS: DarwinNotificationDetails(),
              ),
              androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
              payload: 'pay',
            );
          }
        }
      }
    } catch (_) {}
  }
}
