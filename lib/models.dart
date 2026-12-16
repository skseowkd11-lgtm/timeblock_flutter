import 'package:flutter/material.dart';

class Timetable {
  Timetable({required this.id, required this.name});

  final int id;
  String name;
}

/// 과목. timetableId 가 null 이면 수강 바구니에 들어 있는 과목이에요.
class Course {
  Course({
    required this.id,
    required this.name,
    required this.professor,
    required this.day,
    required this.startMinute,
    required this.duration,
    required this.color,
    this.room = '강의실 미정',
    this.timetableId,
  });

  final String id;
  final String name;
  final String professor;
  final String room;
  final int day; // 0=월 … 6=일
  final int startMinute; // 하루 중 분 단위 (540 = 09:00)
  final int duration;
  final Color color;
  final int? timetableId;

  int get endMinute => startMinute + duration;
  String get startText => minuteText(startMinute);
  String get endText => minuteText(endMinute);

  Course copyWith({
    String? name,
    String? professor,
    String? room,
    int? day,
    int? startMinute,
    int? duration,
    Color? color,
    int? timetableId,
    bool toBasket = false,
  }) =>
      Course(
        id: id,
        name: name ?? this.name,
        professor: professor ?? this.professor,
        room: room ?? this.room,
        day: day ?? this.day,
        startMinute: startMinute ?? this.startMinute,
        duration: duration ?? this.duration,
        color: color ?? this.color,
        timetableId: toBasket ? null : (timetableId ?? this.timetableId),
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'timetable_id': timetableId,
        'name': name,
        'professor': professor,
        'room': room,
        'day': day,
        'start_minute': startMinute,
        'duration': duration,
        'color': color.value,
      };

  factory Course.fromMap(Map<String, Object?> m) => Course(
        id: m['id'] as String,
        timetableId: m['timetable_id'] as int?,
        name: m['name'] as String,
        professor: m['professor'] as String,
        room: m['room'] as String,
        day: m['day'] as int,
        startMinute: m['start_minute'] as int,
        duration: m['duration'] as int,
        color: Color(m['color'] as int),
      );
}

class CommunityPost {
  CommunityPost({
    required this.id,
    required this.title,
    required this.content,
    required this.author,
    required this.createdAt,
    required this.mine,
  });

  final int id;
  String title;
  String content;
  final String author;
  final DateTime createdAt;
  final bool mine;

  factory CommunityPost.fromMap(Map<String, Object?> m) => CommunityPost(
        id: m['id'] as int,
        title: m['title'] as String,
        content: m['content'] as String,
        author: m['author'] as String,
        createdAt: DateTime.fromMillisecondsSinceEpoch(m['created_at'] as int),
        mine: (m['mine'] as int) == 1,
      );
}

class Comment {
  Comment({
    required this.id,
    required this.postId,
    required this.content,
    required this.author,
    required this.createdAt,
    required this.mine,
  });

  final int id;
  final int postId;
  final String content;
  final String author;
  final DateTime createdAt;
  final bool mine;

  factory Comment.fromMap(Map<String, Object?> m) => Comment(
        id: m['id'] as int,
        postId: m['post_id'] as int,
        content: m['content'] as String,
        author: m['author'] as String,
        createdAt: DateTime.fromMillisecondsSinceEpoch(m['created_at'] as int),
        mine: (m['mine'] as int) == 1,
      );
}

/// 540 → "09:00"
String minuteText(int minute) =>
    '${(minute ~/ 60).toString().padLeft(2, '0')}:${(minute % 60).toString().padLeft(2, '0')}';

String timeAgo(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return '방금 전';
  if (d.inMinutes < 60) return '${d.inMinutes}분 전';
  if (d.inHours < 24) return '${d.inHours}시간 전';
  if (d.inDays < 7) return '${d.inDays}일 전';
  return '${t.month}월 ${t.day}일';
}
