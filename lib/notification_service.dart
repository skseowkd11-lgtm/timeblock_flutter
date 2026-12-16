import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'models.dart';

/// 수업 시작 N분 전에 매주 반복되는 로컬 알림을 예약해요.
/// 한국 대학 시간표 앱이라 시간대는 Asia/Seoul 로 고정했어요.
class NotificationService {
  NotificationService._();
  static final NotificationService i = NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  Future<void> init() async {
    try {
      tzdata.initializeTimeZones();
      tz.setLocalLocation(tz.getLocation('Asia/Seoul'));
      await _plugin.initialize(const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ));
      _ready = true;
    } catch (_) {
      _ready = false; // Android 가 아닌 환경 등
    }
  }

  /// Android 13+ 알림 권한 요청. 권한이 있으면 true.
  Future<bool> requestPermission() async {
    if (!_ready) return false;
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      return await android?.requestNotificationsPermission() ?? true;
    } catch (_) {
      return false;
    }
  }

  Future<void> cancelAll() async {
    if (!_ready) return;
    try {
      await _plugin.cancelAll();
    } catch (_) {}
  }

  /// 주어진 과목들의 알림을 모두 다시 예약해요.
  Future<void> scheduleWeekly(
    List<Course> courses,
    int leadMinutes, {
    required List<Map<String, dynamic>> Function(Course) changesFor,
  }) async {
    if (!_ready) return;

    final now = tz.TZDateTime.now(tz.local);
    final lead = Duration(minutes: leadMinutes);
    var id = 1;

    tz.TZDateTime startOf(DateTime date, int minute) => tz.TZDateTime(
          tz.local, date.year, date.month, date.day, minute ~/ 60, minute % 60,
        );
    DateTime nextWeek(DateTime date) =>
        DateTime(date.year, date.month, date.day + 7);

    Future<void> schedule(
      Course course,
      tz.TZDateTime start, {
      bool weekly = false,
      bool makeup = false,
    }) async {
      final at = start.subtract(lead);
      if (!at.isAfter(now)) return;
      final hour = start.hour.toString().padLeft(2, '0');
      final minute = start.minute.toString().padLeft(2, '0');
      await _plugin.zonedSchedule(
        id++,
        '${makeup ? '보강' : '수업'} 시작 $leadMinutes분 전',
        '${course.name} · ${course.room} ($hour:$minute)',
        at,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'class_alarm',
            '수업 알림',
            channelDescription: '수업 시작 전에 알려줘요',
            importance: Importance.high,
            priority: Priority.high,
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        matchDateTimeComponents: weekly ? DateTimeComponents.dayOfWeekAndTime : null,
      );
    }

    try {
      await _plugin.cancelAll();
      for (final course in courses) {
        final changes = changesFor(course);
        final cancelled = {
          for (final entry in changes)
            if (entry['type'] == '휴강') DateTime.parse(entry['date'] as String),
        };
        var date = DateTime(
          now.year, now.month, now.day - now.weekday + 1 + course.day,
        );
        while (!startOf(date, course.startMinute).subtract(lead).isAfter(now)) {
          date = nextWeek(date);
        }

        final upcoming = cancelled
            .where((day) => day.weekday == course.day + 1 && !day.isBefore(date))
            .toList()
          ..sort();

        if (upcoming.isNotEmpty) {
          while (!date.isAfter(upcoming.last)) {
            if (!cancelled.contains(date)) {
              await schedule(course, startOf(date, course.startMinute));
            }
            date = nextWeek(date);
          }
        }
        await schedule(course, startOf(date, course.startMinute), weekly: true);

        for (final entry in changes.where((entry) => entry['type'] == '보강')) {
          final date = DateTime.parse(entry['date'] as String);
          await schedule(course, startOf(date, entry['start'] as int), makeup: true);
        }
      }
    } catch (error) {
      print('수업 알림 예약 실패: $error');
    }
  }
}
