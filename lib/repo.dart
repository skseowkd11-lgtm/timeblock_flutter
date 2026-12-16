import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';

import 'models.dart';

/// 앱의 모든 데이터를 메모리에 들고 있으면서 SQLite 에 저장하는 저장소예요.
/// SQLite 를 쓸 수 없는 환경(예: 데스크톱 실행)에서는 저장 없이 메모리로만 동작해요.
class Repo {
  Repo._({this.userId});

  final String? userId;
  static final Map<String, Repo> _accounts = {};

  static Repo forUser(String uid) =>
      _accounts.putIfAbsent(uid, () => Repo._(userId: uid));

  Future<void>? _opening;
  static final Repo i = Repo._();

  Database? _db;
  int _localId = 100000;

  final List<Timetable> timetables = [];
  final List<Course> courses = []; // timetableId == null → 수강 바구니
  final List<CommunityPost> posts = [];
  final List<Comment> comments = [];
  final Map<String, String> settings = {};

  bool get persistent => _db != null;
  String get anonName => '익명 ${settings['anon_id'] ?? '1'}';

  // ───────────── 초기화 ─────────────

  Future<void> open() => _opening ??= _open();

  Future<void> _open() async {
    if (timetables.isNotEmpty) return; // 이미 로드됨
    try {
      final dir = await getDatabasesPath();
      final uid = userId;
      final filename = uid == null
          ? 'timeblock.db'
          : 'timeblock_${base64Url.encode(utf8.encode(uid))}.db';
      _db = await openDatabase('$dir/$filename', version: 1, onCreate: _create);
      await _loadAll();
    } catch (_) {
      _db = null;
    }
    if (timetables.isEmpty) {
      if (userId == null) {
        await _seed();
      } else {
        await addTimetable('내 시간표');
      }
    }
    if (settings['anon_id'] == null) {
      await putSetting('anon_id', '${1 + Random().nextInt(98)}');
    }
  }

  Future<void> _create(Database db, int version) async {
    await db.execute('CREATE TABLE timetables(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL)');
    await db.execute('CREATE TABLE courses(id TEXT PRIMARY KEY, timetable_id INTEGER, name TEXT NOT NULL, '
        'professor TEXT NOT NULL, room TEXT NOT NULL, day INTEGER NOT NULL, start_minute INTEGER NOT NULL, '
        'duration INTEGER NOT NULL, color INTEGER NOT NULL)');
    await db.execute('CREATE TABLE posts(id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT NOT NULL, '
        'content TEXT NOT NULL, author TEXT NOT NULL, created_at INTEGER NOT NULL, mine INTEGER NOT NULL DEFAULT 0)');
    await db.execute('CREATE TABLE comments(id INTEGER PRIMARY KEY AUTOINCREMENT, post_id INTEGER NOT NULL, '
        'content TEXT NOT NULL, author TEXT NOT NULL, created_at INTEGER NOT NULL, mine INTEGER NOT NULL DEFAULT 0)');
    await db.execute('CREATE TABLE settings(key TEXT PRIMARY KEY, value TEXT NOT NULL)');
  }

  Future<void> _loadAll() async {
    final db = _db!;
    for (final r in await db.query('timetables', orderBy: 'id')) {
      timetables.add(Timetable(id: r['id'] as int, name: r['name'] as String));
    }
    for (final r in await db.query('courses')) {
      courses.add(Course.fromMap(r));
    }
    for (final r in await db.query('posts', orderBy: 'created_at DESC')) {
      posts.add(CommunityPost.fromMap(r));
    }
    for (final r in await db.query('comments', orderBy: 'created_at ASC')) {
      comments.add(Comment.fromMap(r));
    }
    for (final r in await db.query('settings')) {
      settings[r['key'] as String] = r['value'] as String;
    }
  }

  /// 처음 실행했을 때 보여줄 기본 데이터
  Future<void> _seed() async {
    final tt = await addTimetable('2026년 2학기');
    Future<void> c(String id, String name, String prof, String room, int day, int start, int dur, int color, {bool basket = false}) =>
        upsertCourse(Course(
          id: id,
          name: name,
          professor: prof,
          room: room,
          day: day,
          startMinute: start,
          duration: dur,
          color: Color(color),
          timetableId: basket ? null : tt.id,
        ));
    await c('web', '웹 프로그래밍', '김민수', '새롬관 301', 0, 540, 90, 0xFF857DFF);
    await c('data', '자료구조', '박지훈', '새롬관 204', 1, 630, 75, 0xFF32B493);
    await c('mobile', '모바일 프로그래밍', '이수진', '공학관 512', 2, 810, 90, 0xFFF0A052);
    await c('ux', 'UX 디자인', '최유나', '디자인관 101', 3, 630, 90, 0xFFE8739B);
    await c('db', '데이터베이스', '한지민', '공학관 305', 4, 900, 75, 0xFF5996DA);
    await c('ai', '인공지능 개론', '정하늘', '공학관 201', 0, 540, 75, 0xFF857DFF, basket: true);
    await c('film', '영화와 사회', '오세진', '인문관 105', 0, 540, 90, 0xFFE8739B, basket: true);

    await _seedPost('도서관 자리, 몇 시쯤 가면 괜찮을까요?', '이번 주부터 시험기간이라 그런지 자리가 정말 빨리 차네요. 오전 9시 이후에도 빈 자리가 있을까요?', '익명 12', 12);
    await _seedPost('수강 바구니에 넣어둔 교양 추천해요', '‘영화와 사회’ 수업 재미있었어요. 과제 부담도 크지 않고 영화 보는 시간이 있어서 좋았습니다.', '익명 7', 34);
    await _seedPost('새롬관 와이파이 오늘 괜찮나요?', '오후 수업 전에 과제 제출해야 하는데 혹시 와이파이 상태 어떤지 아시는 분 계실까요?', '익명 22', 60);
  }

  Future<void> _seedPost(String title, String content, String author, int minutesAgo) async {
    final at = DateTime.now().subtract(Duration(minutes: minutesAgo));
    final id = await _insert('posts', {'title': title, 'content': content, 'author': author, 'created_at': at.millisecondsSinceEpoch, 'mine': 0});
    posts.add(CommunityPost(id: id, title: title, content: content, author: author, createdAt: at, mine: false));
  }

  // ───────────── 내부 도우미 ─────────────

  Future<int> _insert(String table, Map<String, Object?> values) async {
    final db = _db;
    if (db != null) {
      try {
        return await db.insert(table, values);
      } catch (_) {}
    }
    return _localId++;
  }

  Future<void> _exec(Future<Object?> Function(Database db) job) async {
    final db = _db;
    if (db == null) return;
    try {
      await job(db);
    } catch (_) {}
  }

  // ───────────── 시간표 ─────────────

  Future<Timetable> addTimetable(String name) async {
    final id = await _insert('timetables', {'name': name});
    final t = Timetable(id: id, name: name);
    timetables.add(t);
    return t;
  }

  Future<void> renameTimetable(Timetable t, String name) async {
    t.name = name;
    await _exec((db) => db.update('timetables', {'name': name}, where: 'id = ?', whereArgs: [t.id]));
  }

  Future<void> deleteTimetable(int id) async {
    timetables.removeWhere((t) => t.id == id);
    courses.removeWhere((c) => c.timetableId == id);
    await _exec((db) => db.delete('courses', where: 'timetable_id = ?', whereArgs: [id]));
    await _exec((db) => db.delete('timetables', where: 'id = ?', whereArgs: [id]));
  }

  // ───────────── 과목 ─────────────

  Future<void> addCourseSessions(List<Course> sessions) async {
    final db = _db;
    if (db != null) {
      final batch = db.batch();
      for (final session in sessions) {
        batch.insert('courses', session.toMap());
      }
      await batch.commit(noResult: true);
    }
    courses.addAll(sessions);
  }

  Future<void> upsertCourse(Course c) async {
    final idx = courses.indexWhere((x) => x.id == c.id);
    if (idx >= 0) {
      courses[idx] = c;
    } else {
      courses.add(c);
    }
    await _exec((db) => db.insert('courses', c.toMap(), conflictAlgorithm: ConflictAlgorithm.replace));
  }

  Future<void> deleteCourse(String id) async {
    courses.removeWhere((c) => c.id == id);
    await _exec((db) => db.delete('courses', where: 'id = ?', whereArgs: [id]));
  }

  // ───────────── 커뮤니티 ─────────────

  Future<CommunityPost> addPost(String title, String content) async {
    final now = DateTime.now();
    final id = await _insert('posts', {'title': title, 'content': content, 'author': anonName, 'created_at': now.millisecondsSinceEpoch, 'mine': 1});
    final p = CommunityPost(id: id, title: title, content: content, author: anonName, createdAt: now, mine: true);
    posts.insert(0, p);
    return p;
  }

  Future<void> updatePost(CommunityPost p, String title, String content) async {
    p.title = title;
    p.content = content;
    await _exec((db) => db.update('posts', {'title': title, 'content': content}, where: 'id = ?', whereArgs: [p.id]));
  }

  Future<void> deletePost(CommunityPost p) async {
    posts.removeWhere((x) => x.id == p.id);
    comments.removeWhere((c) => c.postId == p.id);
    await _exec((db) => db.delete('comments', where: 'post_id = ?', whereArgs: [p.id]));
    await _exec((db) => db.delete('posts', where: 'id = ?', whereArgs: [p.id]));
  }

  List<Comment> commentsOf(int postId) => comments.where((c) => c.postId == postId).toList();

  Future<void> addComment(int postId, String content) async {
    final now = DateTime.now();
    final id = await _insert('comments', {'post_id': postId, 'content': content, 'author': anonName, 'created_at': now.millisecondsSinceEpoch, 'mine': 1});
    comments.add(Comment(id: id, postId: postId, content: content, author: anonName, createdAt: now, mine: true));
  }

  Future<void> deleteComment(Comment c) async {
    comments.removeWhere((x) => x.id == c.id);
    await _exec((db) => db.delete('comments', where: 'id = ?', whereArgs: [c.id]));
  }

  // ───────────── 설정 ─────────────

  Future<void> putSetting(String key, String value) async {
    settings[key] = value;
    await _exec((db) => db.insert('settings', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace));
  }
}
