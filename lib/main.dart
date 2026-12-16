import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:home_widget/home_widget.dart';
import 'package:share_plus/share_plus.dart';

import 'auth_gate.dart';
import 'community_pages.dart';
import 'community_store.dart';
import 'firebase_options.dart';
import 'models.dart';
import 'notification_service.dart';
import 'repo.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  runApp(AuthGate(signedInAppBuilder: (uid) => TimeBlockApp(key: ValueKey(uid), userId: uid)));
}

const _dayNames = ['월요일', '화요일', '수요일', '목요일', '금요일', '토요일', '일요일'];
const _dayShort = ['월', '화', '수', '목', '금', '토', '일'];
const _gridStart = 9 * 60; // 시간표 시작 09:00
const _gridEnd = 22 * 60; // 시간표 끝 22:00
const _labelW = 38.0; // 왼쪽 시간 라벨 너비
const _basketDragW = 96.0; // 바구니에서 끌 때 따라다니는 블록 너비
const _palette = [
  Color(0xFF857DFF),
  Color(0xFF32B493),
  Color(0xFFF0A052),
  Color(0xFFE8739B),
  Color(0xFF5996DA),
  Color(0xFF8767B7),
];

/// "2일 3시간 후" / "1시간 20분 후" / "15분 후"
String _formatRemain(Duration d) {
  if (d.isNegative || d.inMinutes < 1) return '곧 시작';
  if (d.inDays >= 1) return '${d.inDays}일 ${d.inHours % 24}시간 후';
  if (d.inHours >= 1) return '${d.inHours}시간 ${d.inMinutes % 60}분 후';
  return '${d.inMinutes}분 후';
}

/// "다음 수업"과 그 수업의 실제 시작 시각
class NextClass {
  NextClass(this.course, this.start);
  final Course course;
  final DateTime start;
}

class TimeBlockApp extends StatefulWidget {
  const TimeBlockApp({super.key, this.userId});

  final String? userId;

  @override
  State<TimeBlockApp> createState() => _TimeBlockAppState();
}

class _TimeBlockAppState extends State<TimeBlockApp> with WidgetsBindingObserver {
  // MaterialApp 아래쪽 context. State 자신의 context 는 MaterialApp 보다 위에 있어서
  // showDialog / ScaffoldMessenger / Theme.of 에 쓰면 오류가 나거나 테마가 적용되지 않아요.
  late BuildContext _ctx;

  late final Repo repo =
      widget.userId == null ? Repo.i : Repo.forUser(widget.userId!);
  bool _signingOut = false;
  Future<void> _notificationWork = Future<void>.value();
  Future<void> _widgetWork = Future<void>.value();
  final CommunityStore _store = CommunityStore();
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _postsStream = _store.watchPosts();
  final NotificationService notifier = NotificationService.i;
  PageController _pager = PageController();
  final GlobalKey _captureKey = GlobalKey();
  final TextEditingController _searchCtrl = TextEditingController();
  final Map<int, Offset> _pointers = {}; // 핀치 줌용: 화면에 닿아 있는 손가락들
  double? _lastPinch;
  Timer? _ticker;

  bool _loading = true;
  int _page = 0;
  int _tableIndex = 0;
  double _hourH = 50; // 1시간 높이(px). 핀치 줌으로 변해요.
  String _query = '';
  Color _seed = const Color(0xFF635BFF);
  bool _notifyOn = true;
  int _lead = 15;
  bool _weekend = false;

  Timetable get _table => repo.timetables[_tableIndex];
  List<Course> get _courses => repo.courses.where((c) => c.timetableId == _table.id).toList();
  List<Course> get _basket => repo.courses.where((c) => c.timetableId == null).toList();
  int get _dayCount => _weekend ? 7 : 5;

  // ───────────── 생명주기 ─────────────

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
    // 1분마다 "다음 수업" 문구와 위젯 데이터를 갱신
    _ticker = Timer.periodic(const Duration(minutes: 1), (_) {
      if (!mounted || _loading) return;
      setState(() {});
      _syncWidget();
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _pager.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted && !_loading) {
      setState(() {});
      _syncWidget();
    }
  }

  Future<void> _init() async {
    await repo.open();
    await notifier.init();
    final s = repo.settings;
    _seed = Color(int.tryParse(s['seed'] ?? '') ?? 0xFF635BFF);
    _notifyOn = (s['notify'] ?? '1') == '1';
    _lead = int.tryParse(s['lead'] ?? '') ?? 15;
    _weekend = (s['weekend'] ?? '0') == '1';
    final saved = int.tryParse(s['table_id'] ?? '');
    final idx = repo.timetables.indexWhere((t) => t.id == saved);
    _tableIndex = idx >= 0 ? idx : 0;
    if (_notifyOn) await notifier.requestPermission();
    if (!mounted) return;
    _pager.dispose();
    _pager = PageController(initialPage: _tableIndex);
    setState(() => _loading = false);
    _afterChange();
  }

  // ───────────── 변경 후처리 (위젯 · 알림) ─────────────

  void _afterMutation() {
    if (mounted) setState(() {});
    _afterChange();
  }

  void _afterChange() {
    if (!mounted || _signingOut) return;
    _syncWidget();
    if (_notifyOn) {
      _notificationWork = _notificationWork.then((_) async {
        if (!mounted || _signingOut || !_notifyOn) return;
        await notifier.scheduleWeekly(_courses, _lead, changesFor: _classChanges);
      });
    } else {
      _notificationWork = _notificationWork.then((_) => notifier.cancelAll());
    }
  }

  /// 현재 시각 기준으로 가장 가까운 다음 수업 (주말이면 월요일 수업으로 넘어가요)
  NextClass? _nextClass() {
    final now = DateTime.now();
    NextClass? best;
    for (final c in _courses) {
      final diff = (c.day + 1) - now.weekday; // c.day: 0=월 … 6=일, DateTime.weekday: 1=월 … 7=일
      var start = DateTime(now.year, now.month, now.day + diff, c.startMinute ~/ 60, c.startMinute % 60);
      if (!start.isAfter(now)) start = start.add(const Duration(days: 7));
      if (best == null || start.isBefore(best.start)) best = NextClass(c, start);
    }
    return best;
  }

  Future<void> _syncWidget() {
    if (!mounted || _signingOut) return Future<void>.value();
    _widgetWork = _widgetWork.then((_) async {
      if (mounted && !_signingOut) await _writeCurrentWidget();
    });
    return _widgetWork;
  }

  Future<void> _writeCurrentWidget() async {
    final next = _nextClass();
    final title = next?.course.name ?? '예정된 수업 없음';
    final time = next == null ? '' : '${_dayNames[next.start.weekday - 1]} ${next.course.startText}';
    final room = next?.course.room ?? '';
    final remain = next == null ? '' : _formatRemain(next.start.difference(DateTime.now()));
    try {
      await HomeWidget.saveWidgetData<String>('next_title', title);
      await HomeWidget.saveWidgetData<String>('next_time', time);
      await HomeWidget.saveWidgetData<String>('next_room', room);
      await HomeWidget.saveWidgetData<String>('next_remain', remain);
      await HomeWidget.updateWidget(androidName: 'TimeBlockWidgetProvider');
    } catch (_) {} // Android 가 아닌 환경에서는 조용히 넘어가요.
  }

  Future<void> _pinWidget() async {
    try {
      final supported = await HomeWidget.isRequestPinWidgetSupported() ?? false;
      if (supported) {
        await HomeWidget.requestPinWidget(androidName: 'TimeBlockWidgetProvider');
        return;
      }
    } catch (_) {}
    _showMessage('홈 화면을 길게 눌러 위젯 목록에서 TimeBlock을 추가해 주세요.');
  }

  // ───────────── 공통 UI ─────────────

  String _semesterLabel() {
    final n = DateTime.now();
    final term = (n.month >= 3 && n.month <= 8) ? 1 : 2;
    final year = n.month <= 2 ? n.year - 1 : n.year;
    return '$year년 $term학기';
  }

  void _showMessage(String message) {
    final m = ScaffoldMessenger.of(_ctx);
    m.hideCurrentSnackBar();
    m.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<String?> _askText(String title, String label, String initial) => showDialog<String>(
        context: _ctx,
        builder: (dctx) {
          final ctrl = TextEditingController(text: initial);
          return AlertDialog(
            title: Text(title),
            content: TextField(controller: ctrl, autofocus: true, decoration: InputDecoration(labelText: label)),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dctx), child: const Text('취소')),
              FilledButton(onPressed: () => Navigator.pop(dctx, ctrl.text.trim()), child: const Text('확인')),
            ],
          );
        },
      );

  Future<bool> _confirm(String title, String body, String okLabel) async {
    final ok = await showDialog<bool>(
      context: _ctx,
      builder: (dctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dctx, false), child: const Text('취소')),
          FilledButton(onPressed: () => Navigator.pop(dctx, true), child: Text(okLabel)),
        ],
      ),
    );
    return ok == true;
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'TimeBlock',
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: _seed), useMaterial3: true, fontFamily: 'sans'),
      home: Builder(builder: (ctx) {
        _ctx = ctx;
        return Scaffold(
          body: SafeArea(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : IndexedStack(index: _page, children: [_timetable(), _community(), _settings()]),
          ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: _page,
            onDestinationSelected: (value) => setState(() => _page = value),
            destinations: const [
              NavigationDestination(icon: Icon(Icons.calendar_view_week_outlined), selectedIcon: Icon(Icons.calendar_view_week), label: '시간표'),
              NavigationDestination(icon: Icon(Icons.forum_outlined), selectedIcon: Icon(Icons.forum), label: '커뮤니티'),
              NavigationDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings), label: '설정'),
            ],
          ),
        );
      }),
    );
  }

  Widget _appBar(String title, {List<Widget> actions = const []}) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        child: Row(children: [
          Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: _seed, borderRadius: BorderRadius.circular(11)),
            child: const Text('T', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 19)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_semesterLabel(), style: Theme.of(_ctx).textTheme.labelMedium),
              Text(title, style: Theme.of(_ctx).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
            ]),
          ),
          ...actions,
        ]),
      );

  // ───────────── 시간표 탭 ─────────────

  Widget _timetable() => LayoutBuilder(builder: (context, constraints) {
        final compact = constraints.maxWidth < 700;
        return Column(children: [
          _appBar('이번 주 시간표', actions: [
            IconButton(tooltip: '축소', onPressed: () => _zoom(0.85), icon: const Icon(Icons.zoom_out)),
            IconButton(tooltip: '확대', onPressed: () => _zoom(1.18), icon: const Icon(Icons.zoom_in)),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: '시간표 스타일',
              onPressed: _showTableStyle,
              icon: const Icon(Icons.palette_outlined),
            ),
            IconButton(tooltip: '이미지로 공유', onPressed: _shareTable, icon: const Icon(Icons.ios_share)),
          ]),
          _academicScheduleCard(),
          Expanded(
            child: SingleChildScrollView(
              // 두 손가락으로 핀치 줌 할 때는 세로 스크롤을 잠가요.
              physics: _pointers.length >= 2 ? const NeverScrollableScrollPhysics() : null,
              padding: const EdgeInsets.all(16),
              child: compact
                  ? Column(children: [_scheduleCard(), const SizedBox(height: 16), _basketCard()])
                  : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(child: _scheduleCard()),
                      const SizedBox(width: 16),
                      SizedBox(width: 280, child: _basketCard()),
                    ]),
            ),
          ),
        ]);
      });

  void _zoom(double factor) => setState(() => _hourH = (_hourH * factor).clamp(32.0, 120.0).toDouble());

  // 핀치 줌: Listener 는 제스처 경쟁에 끼지 않아서 스크롤/드래그와 충돌하지 않아요.
  double _pinchDistance() {
    final p = _pointers.values.toList();
    return (p[0] - p[1]).distance;
  }

  void _onPointerDown(PointerDownEvent e) {
    _pointers[e.pointer] = e.position;
    if (_pointers.length == 2) setState(() => _lastPinch = _pinchDistance());
  }

  void _onPointerMove(PointerMoveEvent e) {
    if (!_pointers.containsKey(e.pointer)) return;
    _pointers[e.pointer] = e.position;
    if (_pointers.length != 2) return;
    final d = _pinchDistance();
    final last = _lastPinch;
    if (last != null && last > 0) {
      setState(() => _hourH = (_hourH * d / last).clamp(32.0, 120.0).toDouble());
    }
    _lastPinch = d;
  }

  void _onPointerEnd(PointerEvent e) {
    final had = _pointers.length;
    _pointers.remove(e.pointer);
    _lastPinch = null;
    if (had >= 2) setState(() {});
  }

  static const _tableBackgrounds = <String, Color?>{
    '기본': null,
    '라벤더': Color(0xFFF0ECFF),
    '민트': Color(0xFFE5F6EF),
    '살구': Color(0xFFFFEFE2),
    '하늘': Color(0xFFE6F2FF),
  };

  Color? get _tableBackground =>
      _tableBackgrounds[repo.settings['timetable_background_${_table.id}']];

  Future<void> _showTableStyle() async {
    final backgroundKey = 'timetable_background_${_table.id}';
    final gridKey = 'timetable_grid_${_table.id}';
    final selected = await showDialog<String>(
      context: _ctx,
      builder: (context) => SimpleDialog(
        title: const Text('시간표 스타일'),
        children: [
          StatefulBuilder(
            builder: (context, refresh) => SwitchListTile(
              title: const Text('격자선 표시'),
              value: repo.settings[gridKey] != '0',
              onChanged: (visible) async {
                await repo.putSetting(gridKey, visible ? '1' : '0');
                if (context.mounted) refresh(() {});
                if (mounted) setState(() {});
              },
            ),
          ),
          const Divider(),
          for (final option in _tableBackgrounds.entries)
            ListTile(
              leading: CircleAvatar(
                radius: 12,
                backgroundColor:
                    option.value ?? Theme.of(context).colorScheme.surface,
              ),
              title: Text(option.key),
              onTap: () => Navigator.pop(context, option.key),
            ),
        ],
      ),
    );
    if (!mounted || selected == null) return;
    await repo.putSetting(backgroundKey, selected);
    if (mounted) setState(() {});
  }

  Widget _scheduleCard() {
    final now = DateTime.now();
    final monday = DateTime(now.year, now.month, now.day - (now.weekday - 1));
    final gridH = (_gridEnd - _gridStart) / 60 * _hourH;
    return RepaintBoundary(
      key: _captureKey,
      child: Card(
        color: _tableBackground,
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(children: [
            _tableBar(),
            const SizedBox(height: 8),
            Row(children: [
              const SizedBox(width: _labelW),
              ...List.generate(_dayCount, (i) {
                final date = monday.add(Duration(days: i));
                final today = i == now.weekday - 1;
                return Expanded(
                  child: Text('${_dayShort[i]}\n${date.day}',
                      textAlign: TextAlign.center, style: TextStyle(color: today ? _seed : null, fontWeight: FontWeight.w600)),
                );
              }),
            ]),
            const Divider(),
            Listener(
              onPointerDown: _onPointerDown,
              onPointerMove: _onPointerMove,
              onPointerUp: _onPointerEnd,
              onPointerCancel: _onPointerEnd,
              child: SizedBox(
                height: gridH,
                child: PageView.builder(
                  controller: _pager,
                  physics: _pointers.length >= 2 ? const NeverScrollableScrollPhysics() : const PageScrollPhysics(),
                  itemCount: repo.timetables.length,
                  onPageChanged: _onPageChanged,
                  itemBuilder: (_, i) => _grid(repo.timetables[i]),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  void _onPageChanged(int i) {
    if (i < 0 || i >= repo.timetables.length) return;
    setState(() => _tableIndex = i);
    repo.putSetting('table_id', '${repo.timetables[i].id}');
    _afterChange();
  }

  Widget _tableBar() => Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_table.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            Text('총 ${_totalCredits}학점', style: Theme.of(_ctx).textTheme.labelMedium),
            const SizedBox(height: 4),
            Row(children: [
              ...List.generate(
                repo.timetables.length,
                (i) => Container(
                  width: 6,
                  height: 6,
                  margin: const EdgeInsets.only(right: 4),
                  decoration: BoxDecoration(shape: BoxShape.circle, color: i == _tableIndex ? _seed : Colors.black26),
                ),
              ),
              const SizedBox(width: 6),
              Text('좌우로 밀어 시간표 전환', style: Theme.of(_ctx).textTheme.labelSmall),
            ]),
          ]),
        ),
        IconButton(visualDensity: VisualDensity.compact, tooltip: '이름 변경', onPressed: _renameTable, icon: const Icon(Icons.drive_file_rename_outline)),
        IconButton(visualDensity: VisualDensity.compact, tooltip: '시간표 추가', onPressed: _addTable, icon: const Icon(Icons.add_circle_outline)),
        IconButton(visualDensity: VisualDensity.compact, tooltip: '시간표 삭제', onPressed: _deleteTable, icon: const Icon(Icons.delete_outline)),
      ]);

  Future<void> _addTable() async {
    final name = await _askText('새 시간표', '시간표 이름', '시간표 ${repo.timetables.length + 1}');
    if (name == null || name.isEmpty) return;
    final t = await repo.addTimetable(name);
    await repo.putSetting('table_id', '${t.id}');
    if (!mounted) return;
    setState(() => _tableIndex = repo.timetables.length - 1);
    _afterChange();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_pager.hasClients) {
        _pager.animateToPage(_tableIndex, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
      }
    });
  }

  Future<void> _renameTable() async {
    final name = await _askText('시간표 이름 변경', '시간표 이름', _table.name);
    if (name == null || name.isEmpty) return;
    await repo.renameTimetable(_table, name);
    _afterMutation();
  }

  Future<void> _deleteTable() async {
    if (repo.timetables.length <= 1) {
      _showMessage('시간표는 최소 1개가 필요해요.');
      return;
    }
    final t = _table;
    if (!await _confirm('시간표 삭제', '‘${t.name}’ 시간표와 그 안의 과목을 모두 삭제할까요?', '삭제')) return;
    await repo.deleteTimetable(t.id);
    if (!mounted) return;
    setState(() => _tableIndex = math.min(_tableIndex, repo.timetables.length - 1));
    await repo.putSetting('table_id', '${_table.id}');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_pager.hasClients) _pager.jumpToPage(_tableIndex);
    });
    _afterChange();
    _showMessage('시간표를 삭제했어요.');
  }

  // ───────────── 시간표 그리드 (드래그 앤 드롭) ─────────────

  Widget _grid(Timetable t) {
    final courses = repo.courses.where((c) => c.timetableId == t.id && c.day < _dayCount).toList();
    final now = DateTime.now();
    final nowMin = now.hour * 60 + now.minute;
    return LayoutBuilder(builder: (context, size) {
      final colW = (size.maxWidth - _labelW) / _dayCount;
      return Builder(
        builder: (gridCtx) => DragTarget<Course>(
          onAcceptWithDetails: (d) => _dropCourse(gridCtx, d, t, colW),
          builder: (context, candidate, rejected) => Stack(fit: StackFit.expand, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(
                width: _labelW,
                child: Column(
                  children: List.generate(
                    (_gridEnd - _gridStart) ~/ 60,
                    (i) => SizedBox(
                      height: _hourH,
                      child: Text('${(i + 9).toString().padLeft(2, '0')}:00', style: Theme.of(context).textTheme.labelSmall),
                    ),
                  ),
                ),
              ),
              // 격자: 1시간 높이의 행을 쌓고, 각 행을 요일 칸으로 나눠요.
              if (repo.settings['timetable_grid_${t.id}'] != '0')
                Expanded(
                child: Column(
                  children: List.generate(
                    (_gridEnd - _gridStart) ~/ 60,
                    (_) => SizedBox(
                      height: _hourH,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: List.generate(
                          _dayCount,
                          (_) => Expanded(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                border: Border(
                                  left: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
                                  top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ]),
            ..._weeklyClassBlocks(t, colW),
            if (nowMin >= _gridStart && nowMin <= _gridEnd) _nowLine((nowMin - _gridStart) / 60 * _hourH),
          ]),
        ),
      );
    });
  }

  Widget _nowLine(double y) => Positioned(
        left: _labelW,
        right: 0,
        top: y - 4,
        child: IgnorePointer(
          child: Row(children: [
            Container(width: 8, height: 8, decoration: const BoxDecoration(color: Color(0xFFFF6375), shape: BoxShape.circle)),
            const Expanded(child: Divider(height: 8, color: Color(0xFFFF6375), thickness: 1.5)),
          ]),
        ),
      );

  Widget _courseBlock(Course c, double colW) {
    final h = c.duration / 60 * _hourH - 4;
    return Positioned(
      left: _labelW + c.day * colW,
      top: (c.startMinute - _gridStart) / 60 * _hourH,
      width: colW,
      height: h,
      child: Draggable<Course>(
        data: c,
        feedback: Material(
          color: Colors.transparent,
          child: SizedBox(width: colW, height: h, child: Opacity(opacity: .85, child: _blockBody(c))),
        ),
        childWhenDragging: Opacity(opacity: .25, child: _blockBody(c)),
        // 탭 또는 길게 누르면 상세 정보(수정/삭제), 끌면 이동
        child: GestureDetector(onTap: () => _showDetail(c), onLongPress: () => _showDetail(c), child: _blockBody(c)),
      ),
    );
  }

  Widget _blockBody(Course c) => Padding(
        padding: EdgeInsets.zero,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Container(
            // 반투명 색을 카드 배경색 위에 미리 섞어서 불투명하게 만들어요. (격자선이 비치지 않아요)
            color: Color.alphaBlend(
              c.color.withOpacity(.20),
              _tableBackground ?? Theme.of(_ctx).colorScheme.surfaceContainerLow,
            ),
            child: Row(children: [
              Container(width: 4, color: c.color),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(5),
                  child: ClipRect(
                    child: OverflowBox(
                      alignment: Alignment.topLeft,
                      minHeight: 0,
                      maxHeight: 400,
                      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(c.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: c.color.withOpacity(.95))),
                        Text(c.startText, style: const TextStyle(fontSize: 10)),
                        Text(c.room, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10)),
                      ]),
                    ),
                  ),
                ),
              ),
            ]),
          ),
        ),
      );

  /// 드롭된 위치(요일, 시각)를 계산해서 배치해요. 시각은 15분 단위로 맞춰요.
  void _dropCourse(BuildContext gridCtx, DragTargetDetails<Course> d, Timetable t, double colW) {
    final box = gridCtx.findRenderObject();
    if (box is! RenderBox) return;
    final c = d.data;
    final fromBasket = c.timetableId == null;
    final feedbackW = fromBasket ? _basketDragW : colW;
    final local = box.globalToLocal(d.offset);
    final day = ((local.dx + feedbackW / 2 - _labelW) / colW).floor().clamp(0, _dayCount - 1).toInt();
    final raw = _gridStart + (local.dy / _hourH * 60 / 15).round() * 15;
    final start = raw.clamp(_gridStart, _gridEnd - c.duration).toInt();
    _place(t, c, day, start);
  }

  String _courseClashMessage(Course candidate, Course clash) {
    final start = math.max(candidate.startMinute, clash.startMinute);
    final end = math.min(candidate.endMinute, clash.endMinute);
    final day = _dayNames[candidate.day];

    return '${clash.name} 수업과 $day '
        '${minuteText(start)}~${minuteText(end)}에 겹쳐요.';
  }

  Course? _findClash(Timetable t, Course moved) {
    for (final x in repo.courses) {
      if (x.timetableId == t.id && x.id != moved.id && x.day == moved.day && x.startMinute < moved.endMinute && moved.startMinute < x.endMinute) {
        return x;
      }
    }
    return null;
  }

  Future<void> _place(Timetable t, Course c, int day, int start) async {
    final moved = c.copyWith(day: day, startMinute: start, timetableId: t.id);
    if (moved.startMinute < _gridStart || moved.endMinute > _gridEnd) {
      _showMessage('09:00 ~ 22:00 사이로 배치해 주세요.');
      return;
    }
    final clash = _findClash(t, moved);
    if (clash != null) {
      _showMessage(_courseClashMessage(moved, clash));
      return;
    }
    await repo.upsertCourse(moved);
    _afterMutation();
    _showMessage('${c.name}: ${_dayNames[day]} ${moved.startText}에 배치했어요.');
  }

  // ───────────── 과목 상세 · 수정 · 삭제 ─────────────

  Widget _infoRow(IconData icon, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [Icon(icon, size: 18), const SizedBox(width: 10), Expanded(child: Text(text))]),
      );

  List<({Course course, String title, String type, DateTime date})>
      _upcomingAcademicEntries({Course? course}) {
    final entries = <({Course course, String title, String type, DateTime date})>[];
    final today = DateUtils.dateOnly(DateTime.now());

    final counted = <String>{};
    for (final item in course == null ? _courses : [course]) {
      if (!counted.add(_courseGroupId(item))) continue;
      final stored = jsonDecode(
        repo.settings['academic_schedule_${_courseGroupId(item)}'] ?? '[]',
      ) as List<dynamic>;

      for (final entry in stored) {
        final date = DateTime.parse(entry['date'] as String);
        if (date.isBefore(today)) continue;
        entries.add((
          course: item,
          title: entry['title'] as String,
          type: entry['type'] as String,
          date: date,
        ));
      }
    }

    entries.sort((a, b) => a.date.compareTo(b.date));
    return entries;
  }

  Widget _academicScheduleCard() {
    final entries = _upcomingAcademicEntries().take(2).toList();
    final now = DateTime.now();
    final today = DateTime.utc(now.year, now.month, now.day);

    return Card(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      child: Column(
        children: [
          ListTile(
            title: const Text('다가오는 과제·시험'),
            trailing: TextButton(
              onPressed: () => _showAcademicSchedule(),
              child: const Text('전체 보기'),
            ),
          ),
          if (entries.isEmpty)
            const ListTile(dense: true, title: Text('다가오는 일정이 없어요.')),
          for (final entry in entries)
            ListTile(
              dense: true,
              leading: Icon(entry.type == '시험'
                  ? Icons.quiz_outlined
                  : Icons.assignment_outlined),
              title: Text(entry.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(
                '${entry.type} · ${entry.course.name}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: Builder(builder: (context) {
                final date = entry.date;
                final days = DateTime.utc(date.year, date.month, date.day)
                    .difference(today).inDays;
                final deadline = days == 0
                    ? (entry.type == '시험' ? '오늘 시험' : '오늘 마감')
                    : 'D-$days · ${date.month}/${date.day}';
                return Text(
                  deadline,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                );
              }),
            ),
        ],
      ),
    );
  }

  Future<void> _showAcademicSchedule({Course? course}) async {
    final now = DateUtils.dateOnly(DateTime.now());
    final entries = _upcomingAcademicEntries(course: course);

    final type = await showDialog<String>(
      context: _ctx,
      builder: (context) => SimpleDialog(
        title: Text(course == null ? '다가오는 과제·시험' : '${course.name} 과제·시험'),
        children: [
          if (course != null)
            for (final option in ['과제', '시험'])
              ListTile(
                leading: const Icon(Icons.add),
                title: Text('$option 등록'),
                onTap: () => Navigator.pop(context, option),
              ),
          if (entries.isEmpty)
            const ListTile(title: Text('다가오는 일정이 없어요.')),
          for (final entry in entries)
            ListTile(
              title: Text('${entry.type} · ${entry.title}'),
              subtitle: Text(
                '${entry.course.name} · ${entry.date.year}.${entry.date.month}.${entry.date.day}',
              ),
            ),
        ],
      ),
    );
    if (!mounted || type == null || course == null) return;

    final title = (await _askText('$type 등록', '제목', ''))?.trim();
    if (!mounted || title == null || title.isEmpty) return;

    final date = await showDatePicker(
      context: _ctx,
      initialDate: now,
      firstDate: now,
      lastDate: DateTime(now.year + 5, 12, 31),
      helpText: type == '과제' ? '마감일 선택' : '시험 날짜 선택',
    );
    if (!mounted || date == null) return;

    final key = 'academic_schedule_${_courseGroupId(course)}';
    final stored = jsonDecode(repo.settings[key] ?? '[]') as List<dynamic>;
    stored.add({'title': title, 'type': type, 'date': date.toIso8601String()});
    await repo.putSetting(key, jsonEncode(stored));

    if (mounted) {
      setState(() {});
      _showMessage('$type 일정을 등록했어요.');
    }
  }

  List<Map<String, dynamic>> _classChanges(Course course) =>
      (jsonDecode(repo.settings['class_changes_${course.id}'] ?? '[]') as List)
          .cast<Map<String, dynamic>>();

  Future<void> _registerClassChange(Course course) async {
    final type = await showDialog<String>(
      context: _ctx,
      builder: (context) => SimpleDialog(
        title: const Text('휴강·보강 관리'),
        children: [
          for (final option in ['휴강', '보강'])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, option),
              child: Text('$option 등록'),
            ),
        ],
      ),
    );
    if (!mounted || type == null) return;

    final today = DateUtils.dateOnly(DateTime.now());
    final offset =
        type == '휴강' ? (course.day + 1 - today.weekday + 7) % 7 : 0;
    final first = DateTime(today.year, today.month, today.day + offset);
    final date = await showDatePicker(
      context: _ctx,
      initialDate: first,
      firstDate: first,
      lastDate: DateTime(today.year + 2, 12, 31),
      helpText: '$type 날짜 선택',
      selectableDayPredicate: type == '휴강'
          ? (day) => day.weekday == course.day + 1
          : null,
    );
    if (!mounted || date == null) return;

    var start = course.startMinute;
    var duration = course.duration;
    if (type == '보강') {
      final from = await showTimePicker(
        context: _ctx,
        initialTime: TimeOfDay(hour: start ~/ 60, minute: start % 60),
        helpText: '보강 시작 시간',
      );
      if (!mounted || from == null) return;
      final to = await showTimePicker(
        context: _ctx,
        initialTime: from,
        helpText: '보강 종료 시간',
      );
      if (!mounted || to == null) return;
      start = from.hour * 60 + from.minute;
      final end = to.hour * 60 + to.minute;
      if (start < _gridStart || end > _gridEnd || end <= start) {
        _showMessage('09:00~22:00 사이에서 종료 시간을 시작보다 늦게 골라 주세요.');
        return;
      }
      duration = end - start;
    }

    final dateKey = DateUtils.dateOnly(date).toIso8601String();
    final changes = _classChanges(course);
    if (changes.any((entry) =>
        entry['type'] == type &&
        entry['date'] == dateKey &&
        (type == '휴강' || entry['start'] == start))) {
      _showMessage('이미 등록된 일정이에요.');
      return;
    }
    changes.add({
      'type': type,
      'date': dateKey,
      'start': start,
      'duration': duration,
    });
    await repo.putSetting('class_changes_${course.id}', jsonEncode(changes));
    if (!mounted) return;
    setState(() {});
    _afterChange();
    _showMessage('$type 일정을 등록했어요.');
  }

  Iterable<Widget> _weeklyClassBlocks(Timetable table, double colW) sync* {
    final now = DateTime.now();
    final monday = DateTime(now.year, now.month, now.day - now.weekday + 1);
    final nextMonday = DateTime(monday.year, monday.month, monday.day + 7);

    for (final course in repo.courses.where((c) => c.timetableId == table.id)) {
      final changes = _classChanges(course);
      final regular = DateTime(monday.year, monday.month, monday.day + course.day);
      final cancelled = changes.any((entry) =>
          entry['type'] == '휴강' && entry['date'] == regular.toIso8601String());

      if (course.day < _dayCount) {
        yield cancelled
            ? _classChangeBlock(
                course, colW, course.day, course.startMinute, course.duration, '휴강',
              )
            : _courseBlock(course, colW);
      }

      for (final entry in changes.where((entry) => entry['type'] == '보강')) {
        final date = DateTime.parse(entry['date'] as String);
        final day = date.weekday - 1;
        if (date.isBefore(monday) || !date.isBefore(nextMonday) || day >= _dayCount) {
          continue;
        }
        yield _classChangeBlock(
          course, colW, day, entry['start'] as int, entry['duration'] as int, '보강',
        );
      }
    }
  }

  Widget _classChangeBlock(
    Course course, double colW, int day, int start, int duration, String type,
  ) =>
      Positioned(
        left: _labelW + day * colW + 2,
        top: (start - _gridStart) / 60 * _hourH,
        width: math.max(0.0, colW - 4),
        height: math.max(1.0, duration / 60 * _hourH - 4),
        child: GestureDetector(
          onTap: () => _showDetail(course),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: type == '휴강'
                  ? const Color(0xFFE8E8ED)
                  : const Color(0xFFD9F1E7),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Center(
              child: Text(
                '$type\n${course.name}',
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ),
      );

  static final _splitCourseId = RegExp(r'^(\d+)_split_([12])$');

  String _courseGroupId(Course course) =>
      _splitCourseId.firstMatch(course.id)?.group(1) ?? course.id;

  String _sessionLabel(Course course) {
    final session = _splitCourseId.firstMatch(course.id)?.group(2);
    return session == null ? course.name : '${course.name} · ${session}회차';
  }

  int _courseCredits(Course course) =>
      int.tryParse(repo.settings['course_credits_${_courseGroupId(course)}'] ?? '') ?? 0;

  int get _totalCredits {
    final counted = <String>{};
    return _courses.fold<int>(0, (sum, course) {
      if (!counted.add(_courseGroupId(course))) return sum;
      return sum + _courseCredits(course);
    });
  }

  Future<void> _editCourseCredits(Course course) async {
    final selected = await showDialog<int>(
      context: _ctx,
      builder: (context) => SimpleDialog(
        title: Text('${course.name} 학점 선택'),
        children: [
          for (final credits in [1, 2, 3])
            ListTile(
              title: Text('${credits}학점'),
              trailing: _courseCredits(course) == credits
                  ? const Icon(Icons.check)
                  : null,
              onTap: () => Navigator.pop(context, credits),
            ),
        ],
      ),
    );

    if (!mounted || selected == null) return;
    await repo.putSetting('course_credits_${_courseGroupId(course)}', '$selected');
    if (mounted) setState(() {});
  }

  void _showDetail(Course c) {
    showModalBottomSheet<void>(
      context: _ctx,
      showDragHandle: true,
      builder: (sctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(width: 6, height: 36, decoration: BoxDecoration(color: c.color, borderRadius: BorderRadius.circular(3))),
              const SizedBox(width: 10),
              Expanded(child: Text(c.name, style: Theme.of(sctx).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold))),
            ]),
            const SizedBox(height: 12),
            TextButton.icon(
              onPressed: () {
                Navigator.pop(sctx);
                _showAcademicSchedule(course: c);
              },
              icon: const Icon(Icons.event_note_outlined),
              label: const Text('과제·시험 관리'),
            ),
            TextButton.icon(
              onPressed: () {
                Navigator.pop(sctx);
                _registerClassChange(c);
              },
              icon: const Icon(Icons.event_busy_outlined),
              label: const Text('휴강·보강 관리'),
            ),
            TextButton.icon(
              onPressed: () {
                Navigator.pop(sctx);
                _editCourseCredits(c);
              },
              icon: const Icon(Icons.school_outlined),
              label: Text(
                _courseCredits(c) == 0
                    ? '학점 설정'
                    : '학점 설정 · ${_courseCredits(c)}학점',
              ),
            ),
            _infoRow(Icons.person_outline, c.professor),
            _infoRow(Icons.place_outlined, c.room),
            _infoRow(Icons.schedule, '${_dayNames[c.day]} ${c.startText} ~ ${c.endText} (${c.duration}분)'),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(sctx);
                    _showCourseDialog(existing: c);
                  },
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('수정'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () async {
                    Navigator.pop(sctx);
                    await repo.upsertCourse(c.copyWith(toBasket: true));
                    _afterMutation();
                    _showMessage('${c.name} 과목을 수강 바구니로 되돌렸어요.');
                  },
                  icon: const Icon(Icons.shopping_basket_outlined, size: 18),
                  label: const Text('바구니로'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () {
                    Navigator.pop(sctx);
                    _deleteCourse(c);
                  },
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: const Text('삭제'),
                ),
              ),
            ]),
          ]),
        ),
      ),
    );
  }

  Future<void> _deleteCourse(Course c) async {
    if (!await _confirm('과목 삭제', '${c.name} 과목을 삭제할까요?', '삭제')) return;
    await repo.deleteCourse(c.id);
    _afterMutation();
    _showMessage('삭제했어요.');
  }

  /// existing == null → 수강 바구니에 새 과목 추가
  /// existing 이 시간표에 배치된 과목 → 요일/시작 시간까지 수정
  /// existing 이 바구니 과목 → 이름/교수/강의실/길이/색상 수정
  Future<void> _showCourseDialog({Course? existing}) async {
    var split = false;
    var savingSplit = false;
    final name = TextEditingController(text: existing?.name ?? '');
    final prof = TextEditingController(text: existing == null || existing.professor == '교수 미정' ? '' : existing.professor);
    final room = TextEditingController(text: existing == null || existing.room == '강의실 미정' ? '' : existing.room);
    var duration = existing?.duration ?? 75;
    var day = existing?.day ?? 0;
    var start = existing?.startMinute ?? _gridStart;
    var color = existing?.color ?? _seed;
    final placed = existing != null && existing.timetableId != null;
    final durations = ({50, 60, 75, 90, 120, 150, 180, duration}.toList()..sort());

    await showDialog<void>(
      context: _ctx,
      builder: (dctx) => StatefulBuilder(
        builder: (dctx, setD) => AlertDialog(
          title: Text(existing == null ? '과목 추가하기' : '과목 수정'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: name, decoration: const InputDecoration(labelText: '과목명')),
              TextField(controller: prof, decoration: const InputDecoration(labelText: '교수명')),
              TextField(controller: room, decoration: const InputDecoration(labelText: '강의실')),
              const SizedBox(height: 8),
              DropdownButtonFormField<int>(
                value: duration,
                decoration: const InputDecoration(labelText: '수업 길이'),
                items: durations.map((m) => DropdownMenuItem(value: m, child: Text('$m분'))).toList(),
                onChanged: (v) => setD(() => duration = v ?? duration),
              ),
              if (existing == null)
                TextButton.icon(
                  onPressed: savingSplit ? null : () => setD(() => split = !split),
                  icon: Icon(split ? Icons.remove_circle_outline : Icons.add_circle_outline),
                  label: Text(split ? '분반 취소' : '분반 추가'),
                ),
              if (split)
                Text('1회차 ${duration ~/ 2}분 · 2회차 ${duration - duration ~/ 2}분'),
              if (placed) ...[
                DropdownButtonFormField<int>(
                  value: day,
                  decoration: const InputDecoration(labelText: '요일'),
                  items: List.generate(7, (i) => DropdownMenuItem(value: i, child: Text(_dayNames[i]))),
                  onChanged: (v) => setD(() => day = v ?? day),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('시작 시간'),
                  trailing: TextButton(
                    onPressed: () async {
                      final p = await showTimePicker(context: dctx, initialTime: TimeOfDay(hour: start ~/ 60, minute: start % 60));
                      if (p != null) setD(() => start = p.hour * 60 + p.minute);
                    },
                    child: Text(minuteText(start)),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Wrap(
                spacing: 10,
                children: _palette
                    .map((col) => GestureDetector(
                          onTap: () => setD(() => color = col),
                          child: Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(color: col, shape: BoxShape.circle, border: color == col ? Border.all(color: Colors.black, width: 3) : null),
                          ),
                        ))
                    .toList(),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dctx), child: const Text('취소')),
            FilledButton(
              onPressed: () async {
                final n = name.text.trim();
                if (n.isEmpty) return;
                if (split) {
                  if (savingSplit) return;
                  setD(() => savingSplit = true);

                  final groupId = DateTime.now().microsecondsSinceEpoch;
                  final professor = prof.text.trim();
                  final classroom = room.text.trim();
                  final firstDuration = duration ~/ 2;
                  final sessions = [
                    for (final number in [1, 2])
                      Course(
                        id: '${groupId}_split_$number',
                        name: n,
                        professor: professor.isEmpty ? '교수 미정' : professor,
                        room: classroom.isEmpty ? '강의실 미정' : classroom,
                        day: 0,
                        startMinute: _gridStart,
                        duration: number == 1 ? firstDuration : duration - firstDuration,
                        color: color,
                      ),
                  ];

                  try {
                    await repo.addCourseSessions(sessions);
                  } catch (error) {
                    debugPrint('분반 저장 실패: $error');
                    if (dctx.mounted) setD(() => savingSplit = false);
                    if (mounted) _showMessage('분반을 저장하지 못했어요.');
                    return;
                  }

                  if (!mounted) return;
                  if (dctx.mounted) Navigator.pop(dctx);
                  _afterMutation();
                  _showMessage('수강 바구니에 1회차와 2회차를 담았어요.');
                  return;
                }
                final base = existing ??
                    Course(
                      id: DateTime.now().microsecondsSinceEpoch.toString(),
                      name: n,
                      professor: '교수 미정',
                      day: 0,
                      startMinute: _gridStart,
                      duration: duration,
                      color: color,
                    );
                final updated = base.copyWith(
                  name: n,
                  professor: prof.text.trim().isEmpty ? '교수 미정' : prof.text.trim(),
                  room: room.text.trim().isEmpty ? '강의실 미정' : room.text.trim(),
                  duration: duration,
                  color: color,
                  day: placed ? day : null,
                  startMinute: placed ? start : null,
                );
                if (placed) {
                  if (updated.startMinute < _gridStart || updated.endMinute > _gridEnd) {
                    _showMessage('09:00 ~ 22:00 사이로 설정해 주세요.');
                    return;
                  }
                  final clash = _findClash(_table, updated);
                  if (clash != null) {
                    _showMessage(_courseClashMessage(updated, clash));
                    return;
                  }
                }
                await repo.upsertCourse(updated);
                if (dctx.mounted) Navigator.pop(dctx);
                _afterMutation();
                _showMessage(existing == null ? '수강 바구니에 담았어요.' : '수정했어요.');
              },
              child: const Text('저장'),
            ),
          ],
        ),
      ),
    );
  }

  // ───────────── 수강 바구니 ─────────────

  Widget _basketTile(Course course) => ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: course.color.withOpacity(.45))),
        leading: CircleAvatar(backgroundColor: course.color.withOpacity(.20), child: Icon(Icons.add, color: course.color)),
        title: Text(_sessionLabel(course), style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text('${course.professor} · ${course.room} · ${course.duration}분'),
        trailing: PopupMenuButton<String>(
          onSelected: (v) => v == 'edit' ? _showCourseDialog(existing: course) : _deleteCourse(course),
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'edit', child: Text('수정')),
            PopupMenuItem(value: 'delete', child: Text('삭제')),
          ],
        ),
        onTap: () => _pickTime(course),
      );

  Widget _basketCard() {
    final basket = _basket;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('COURSE BASKET', style: Theme.of(_ctx).textTheme.labelSmall),
                Text('수강 바구니', style: Theme.of(_ctx).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
              ]),
            ),
            IconButton.filled(onPressed: () => _showCourseDialog(), icon: const Icon(Icons.add)),
          ]),
          const SizedBox(height: 8),
          Text('과목을 탭하면 요일·시간을 고르고, 꾹 눌러 시간표로 끌어다 놓을 수도 있어요.', style: Theme.of(_ctx).textTheme.bodySmall),
          const SizedBox(height: 12),
          if (basket.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Text('바구니가 비어 있어요.')),
          ...basket.map(
            (course) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: LongPressDraggable<Course>(
                data: course,
                // 손가락 위치가 블록의 윗부분 가운데에 오도록
                dragAnchorStrategy: (draggable, context, position) => const Offset(_basketDragW / 2, 14),
                feedback: Material(
                  color: Colors.transparent,
                  child: SizedBox(
                    width: _basketDragW,
                    height: math.max(40.0, course.duration / 60 * _hourH - 4),
                    child: Opacity(opacity: .9, child: _blockBody(course)),
                  ),
                ),
                childWhenDragging: Opacity(opacity: .3, child: _basketTile(course)),
                child: _basketTile(course),
              ),
            ),
          ),
          const Divider(height: 28),
          _nextClassTile(),
        ]),
      ),
    );
  }

  /// 탭으로 배치: 요일 선택 → 시작 시간 선택
  Future<void> _pickTime(Course course) async {
    final day = await showModalBottomSheet<int>(
      context: _ctx,
      builder: (sctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const ListTile(title: Text('배치할 요일을 선택하세요')),
          ...List.generate(_dayCount, (i) => ListTile(title: Text(_dayNames[i]), onTap: () => Navigator.pop(sctx, i))),
        ]),
      ),
    );
    if (day == null) return;
    final picked = await showTimePicker(
      context: _ctx,
      initialTime: const TimeOfDay(hour: 9, minute: 0),
      helpText: '시작 시간을 선택하세요',
    );
    if (picked == null) return;
    await _place(_table, course, day, picked.hour * 60 + picked.minute);
  }

  Widget _nextClassTile() {
    final next = _nextClass();
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.schedule),
      title: const Text('다음 수업', style: TextStyle(fontSize: 12)),
      isThreeLine: next != null,
      subtitle: Text(next == null
          ? '예정된 수업이 없어요'
          : '${_dayNames[next.start.weekday - 1]} ${next.course.startText} · ${next.course.name}\n${next.course.room} · ${_formatRemain(next.start.difference(DateTime.now()))}'),
    );
  }

  // ───────────── 이미지 캡처 · 공유 ─────────────

  Future<void> _shareTable() async {
    try {
      final boundary = _captureKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) {
        _showMessage('시간표를 이미지로 만들 수 없어요.');
        return;
      }
      final image = await boundary.toImage(pixelRatio: 3);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) return;
      final file = File('${Directory.systemTemp.path}/timeblock_timetable.png');
      await file.writeAsBytes(data.buffer.asUint8List());
      await Share.shareXFiles([XFile(file.path, mimeType: 'image/png')], text: '${_table.name} - TimeBlock');
    } catch (_) {
      _showMessage('공유할 수 없어요. Android 기기에서 다시 시도해 주세요.');
    }
  }

  // ───────────── 커뮤니티 탭 ─────────────

  Widget _community() {
    final q = _query.trim().toLowerCase();
    return Column(children: [
      _appBar('캠퍼스 커뮤니티', actions: [IconButton.filled(onPressed: _writePost, icon: const Icon(Icons.edit))]),
      Expanded(
        child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _postsStream,
          builder: (context, snapshot) {
            final docs = (snapshot.data?.docs ?? []).where((d) {
              final f = d.data();
              final t = (f['title'] ?? '').toString().toLowerCase();
              final c = (f['content'] ?? '').toString().toLowerCase();
              return q.isEmpty || t.contains(q) || c.contains(q);
            }).toList();
            return ListView(padding: const EdgeInsets.all(16), children: [
              Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [_seed.withOpacity(.18), _seed.withOpacity(.05)]),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('CAMPUS COMMUNITY'),
                  SizedBox(height: 8),
                  Text('우리 학교 이야기', style: TextStyle(fontSize: 25, fontWeight: FontWeight.bold)),
                  SizedBox(height: 5),
                  Text('같은 캠퍼스 학생들과 익명으로 정보를 나눠보세요.'),
                ]),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _searchCtrl,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: '게시글 검색',
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() => _query = '');
                          },
                        ),
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
              const SizedBox(height: 12),
              if (snapshot.hasError)
                const Padding(padding: EdgeInsets.all(32), child: Center(child: Text('게시글을 불러오지 못했어요.')))
              else if (!snapshot.hasData)
                const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
              else if (docs.isEmpty)
                Padding(padding: const EdgeInsets.all(32), child: Center(child: Text(q.isEmpty ? '아직 게시글이 없어요.' : '검색 결과가 없어요.'))),
              ...docs.map((d) {
                final f = d.data();
                final mine = f['authorId'] == FirebaseAuth.instance.currentUser?.uid;
                final at = (f['createdAt'] as Timestamp?)?.toDate();
                return Card(
                  child: ListTile(
                    contentPadding: const EdgeInsets.all(18),
                    title: Text((f['title'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text((f['content'] ?? '').toString(), maxLines: 3, overflow: TextOverflow.ellipsis),
                        const SizedBox(height: 10),
                        Text('${f['authorName'] ?? '익명'}${mine ? ' (나)' : ''}${at == null ? '' : ' · ${timeAgo(at)}'}',
                            style: Theme.of(_ctx).textTheme.bodySmall),
                      ]),
                    ),
                    isThreeLine: true,
                    onTap: () => _openPost(d.reference),
                  ),
                );
              }),
            ]);
          },
        ),
      ),
    ]);
  }

  Future<void> _writePost() async {
    final saved = await showPostEditor(_ctx, authorName: repo.anonName);
    if (saved && mounted) _showMessage('익명으로 게시했어요.');
  }

  Future<void> _openPost(DocumentReference<Map<String, dynamic>> ref) async {
    await Navigator.of(_ctx).push(MaterialPageRoute<void>(
      builder: (_) => PostDetailPage(post: ref, authorName: repo.anonName),
    ));
  }

  // ───────────── 설정 탭 ─────────────

  Future<void> _setNotify(bool on) async {
    if (on) {
      final ok = await notifier.requestPermission();
      if (!ok) {
        _showMessage('알림 권한을 허용해야 수업 알림을 받을 수 있어요. (Android 기기에서 지원돼요)');
        return;
      }
    }
    setState(() => _notifyOn = on);
    await repo.putSetting('notify', on ? '1' : '0');
    _afterChange();
  }

  Future<void> _setLead(int minutes) async {
    setState(() => _lead = minutes);
    await repo.putSetting('lead', '$minutes');
    _afterChange();
  }

  Future<void> _setWeekend(bool on) async {
    setState(() => _weekend = on);
    await repo.putSetting('weekend', on ? '1' : '0');
  }

  Future<void> _setSeed(Color color) async {
    setState(() => _seed = color);
    await repo.putSetting('seed', '${color.value}');
  }

  Future<void> _signOut() async {
    if (_signingOut) return;
    setState(() => _signingOut = true);

    try {
      await _notificationWork;
      await notifier.cancelAll();
      await _widgetWork;

      try {
        await HomeWidget.saveWidgetData<String>(
          'next_title',
          'TimeBlock에 로그인해 주세요',
        );
        for (final key in ['next_time', 'next_room', 'next_remain']) {
          await HomeWidget.saveWidgetData<String>(key, '');
        }
        await HomeWidget.updateWidget(androidName: 'TimeBlockWidgetProvider');
      } catch (error) {
        debugPrint('홈 위젯 초기화 실패: $error');
      }

      await FirebaseAuth.instance.signOut();
    } catch (error) {
      debugPrint('로그아웃 실패: $error');
      if (!mounted) return;
      setState(() => _signingOut = false);
      _afterChange();
      _showMessage('로그아웃하지 못했어요. 다시 시도해 주세요.');
    }
  }

  Widget _settings() => ListView(padding: const EdgeInsets.all(16), children: [
        _appBar('내 시간표 설정'),
        const SizedBox(height: 10),
        Card(
          child: ListTile(
            leading: const Icon(Icons.account_circle_outlined),
            title: Text(FirebaseAuth.instance.currentUser?.email ?? '로그인됨'),
            trailing: TextButton(onPressed: _signingOut ? null : _signOut, child: const Text('로그아웃')),
          ),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('테마 색상', style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 14),
              Wrap(
                spacing: 13,
                children: [const Color(0xFF635BFF), const Color(0xFF4C9B8E), const Color(0xFFE86F69), const Color(0xFFE79D43), const Color(0xFF3972C8), const Color(0xFF8767B7)]
                    .map((color) => GestureDetector(
                          onTap: () => _setSeed(color),
                          child: Container(
                            width: 31,
                            height: 31,
                            decoration: BoxDecoration(color: color, shape: BoxShape.circle, border: _seed == color ? Border.all(color: Colors.black, width: 3) : null),
                          ),
                        ))
                    .toList(),
              ),
              const Divider(height: 40),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('수업 알림'),
                subtitle: const Text('수업 시작 전에 알려드릴게요'),
                value: _notifyOn,
                onChanged: _setNotify,
              ),
              const Divider(),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('알림 시점'),
                subtitle: const Text('수업 시작 전'),
                trailing: DropdownButton<int>(
                  value: _lead,
                  items: const [5, 10, 15, 30].map((m) => DropdownMenuItem(value: m, child: Text('$m분 전'))).toList(),
                  onChanged: _notifyOn ? (v) => _setLead(v ?? _lead) : null,
                ),
              ),
              const Divider(),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('주말 표시'),
                subtitle: const Text('시간표에 토요일과 일요일을 표시합니다'),
                value: _weekend,
                onChanged: _setWeekend,
              ),
              const Divider(),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.widgets_outlined),
                title: const Text('홈 화면 위젯'),
                subtitle: const Text('다음 강의 시간과 강의실을 홈 화면에서 확인'),
                trailing: FilledButton.tonal(onPressed: _pinWidget, child: const Text('추가')),
              ),
              const Divider(),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(repo.persistent ? Icons.storage : Icons.warning_amber_rounded),
                title: const Text('데이터 저장'),
                subtitle: Text(repo.persistent ? 'SQLite에 자동으로 저장돼요' : '이 환경에서는 저장되지 않아요. Android 기기에서 실행하면 저장돼요.'),
              ),
            ]),
          ),
        ),
      ]);
}
