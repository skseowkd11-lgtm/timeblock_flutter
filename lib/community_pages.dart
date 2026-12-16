import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'community_store.dart';
import 'models.dart' show timeAgo;

typedef PostSnap = DocumentSnapshot<Map<String, dynamic>>;

/// 글 작성/수정 화면을 열어요. 저장되면 true.
Future<bool> showPostEditor(BuildContext context, {required String authorName, PostSnap? edit}) async {
  final saved = await Navigator.of(context).push<bool>(
    MaterialPageRoute<bool>(builder: (_) => PostEditorPage(authorName: authorName, edit: edit)),
  );
  return saved == true;
}

/// 글 작성/수정 전체 화면 (시간표 앱과 같은 분위기: 로고 헤더, 그라데이션 카드, 둥근 입력창)
class PostEditorPage extends StatefulWidget {
  const PostEditorPage({super.key, required this.authorName, this.edit});

  final String authorName;
  final PostSnap? edit; // null 이면 새 글

  @override
  State<PostEditorPage> createState() => _PostEditorPageState();
}

class _PostEditorPageState extends State<PostEditorPage> {
  final CommunityStore _store = CommunityStore();
  late final Map<String, dynamic>? _old = widget.edit?.data();
  late final String _oldTitle = (_old?['title'] ?? '').toString();
  late final String _oldContent = (_old?['content'] ?? '').toString();
  late final TextEditingController _title = TextEditingController(text: _oldTitle);
  late final TextEditingController _content = TextEditingController(text: _oldContent);
  bool _saving = false;

  bool get _isNew => widget.edit == null;
  bool get _canSave => _title.text.trim().isNotEmpty && _content.text.trim().isNotEmpty;
  bool get _dirty => _title.text != _oldTitle || _content.text != _oldContent;

  @override
  void dispose() {
    _title.dispose();
    _content.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_canSave || _saving) return;
    setState(() => _saving = true);
    final t = _title.text.trim();
    final c = _content.text.trim();
    try {
      if (_isNew) {
        await _store.addPost(title: t, content: c, authorName: widget.authorName);
      } else {
        await _store.updatePost(postId: widget.edit!.id, title: t, content: c);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      debugPrint('게시글 저장 실패: $e');
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('저장하지 못했어요. 인터넷 연결을 확인하고 다시 시도해 주세요.')),
      );
    }
  }

  /// 쓰던 내용이 있으면 나가기 전에 한 번 물어봐요.
  Future<void> _confirmExit() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (dctx) => AlertDialog(
        title: const Text('작성을 그만할까요?'),
        content: const Text('작성 중인 내용은 저장되지 않아요.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dctx, false), child: const Text('계속 쓰기')),
          FilledButton(onPressed: () => Navigator.pop(dctx, true), child: const Text('나가기')),
        ],
      ),
    );
    if (leave == true && mounted) Navigator.pop(context, false);
  }

  InputDecoration _fieldDecoration(String label, String hint, {bool multiline = false}) => InputDecoration(
        labelText: label,
        hintText: hint,
        alignLabelWithHint: multiline,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      );

  Widget _tip(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Padding(padding: EdgeInsets.only(top: 2), child: Icon(Icons.check_circle_outline, size: 16)),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: Theme.of(context).textTheme.bodySmall)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    return PopScope(
      canPop: !_dirty || _saving,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _confirmExit();
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(children: [
            // 헤더: 시간표 앱의 상단 바와 같은 구성 (T 로고 + 작은 라벨 + 큰 제목)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 12, 16, 8),
              child: Row(children: [
                IconButton(onPressed: () => Navigator.maybePop(context), icon: const Icon(Icons.arrow_back)),
                Container(
                  width: 36,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: primary, borderRadius: BorderRadius.circular(11)),
                  child: const Text('T', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 19)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('CAMPUS COMMUNITY', style: theme.textTheme.labelMedium),
                    Text(_isNew ? '새 글 작성' : '글 수정', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
                  ]),
                ),
              ]),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  // 커뮤니티 탭 상단과 같은 그라데이션 안내 카드
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: [primary.withOpacity(.18), primary.withOpacity(.05)]),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(_isNew ? 'WRITE A POST' : 'EDIT YOUR POST', style: theme.textTheme.labelSmall),
                      const SizedBox(height: 8),
                      Text(_isNew ? '무슨 이야기를 나눌까요?' : '내용을 다듬어 보세요', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 5),
                      const Text('같은 캠퍼스 학생들과 익명으로 정보를 나눠보세요.'),
                    ]),
                  ),
                  const SizedBox(height: 12),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          CircleAvatar(radius: 16, backgroundColor: primary.withOpacity(.15), child: Icon(Icons.person_outline, size: 18, color: primary)),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _isNew ? '${widget.authorName}(으)로 게시돼요' : '${_old?['authorName'] ?? '익명'}(으)로 게시된 글이에요',
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ),
                        ]),
                        const SizedBox(height: 16),
                        TextField(
                          controller: _title,
                          autofocus: _isNew,
                          maxLength: 60,
                          textInputAction: TextInputAction.next,
                          decoration: _fieldDecoration('제목', '제목을 입력하세요'),
                          onChanged: (_) => setState(() {}),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _content,
                          minLines: 8,
                          maxLines: null,
                          maxLength: 1000,
                          keyboardType: TextInputType.multiline,
                          textAlignVertical: TextAlignVertical.top,
                          decoration: _fieldDecoration('내용', '수업, 시험, 학교생활 이야기를 자유롭게 적어 보세요', multiline: true),
                          onChanged: (_) => setState(() {}),
                        ),
                      ]),
                    ),
                  ),
                  const SizedBox(height: 12),
                  // 작성 팁 카드
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Icon(Icons.lightbulb_outline, size: 18, color: primary),
                          const SizedBox(width: 8),
                          const Text('작성 팁', style: TextStyle(fontWeight: FontWeight.bold)),
                        ]),
                        _tip(context, '수업, 시험, 시설 등 도움이 되는 정보를 나눠 주세요.'),
                        _tip(context, '이름, 연락처, 학번 같은 개인정보는 적지 말아 주세요.'),
                        _tip(context, '서로 존중하는 말투로 작성해 주세요.'),
                      ]),
                    ),
                  ),
                ]),
              ),
            ),
            // 하단 고정 버튼 (키보드가 올라오면 함께 올라와요)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton.icon(
                  onPressed: _canSave && !_saving ? _save : null,
                  icon: Icon(_isNew ? Icons.send : Icons.check),
                  label: Text(_isNew ? '게시하기' : '저장하기', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// 게시글 상세 + 댓글 화면 (Firestore 실시간 반영)
class PostDetailPage extends StatefulWidget {
  const PostDetailPage({super.key, required this.post, required this.authorName});

  final DocumentReference<Map<String, dynamic>> post;
  final String authorName;

  @override
  State<PostDetailPage> createState() => _PostDetailPageState();
}

class _PostDetailPageState extends State<PostDetailPage> {
  final CommunityStore _store = CommunityStore();
  final TextEditingController _input = TextEditingController();
  late final _postStream = widget.post.snapshots();
  late final _commentsStream = _store.watchComments(widget.post.id);
  bool _busy = false;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _edit(PostSnap snap) async {
    await showPostEditor(context, authorName: widget.authorName, edit: snap);
  }

  Future<void> _delete() async {
    if (_busy) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('게시글 삭제'),
        content: const Text('이 게시글과 댓글을 삭제할까요?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('취소')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('삭제')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await _store.deletePost(widget.post.id);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      debugPrint('게시글 삭제 실패: $e');
      _toast('삭제하지 못했어요.');
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addComment() async {
    final text = _input.text.trim();
    if (text.isEmpty || _busy) return;
    _input.clear();
    try {
      await _store.addComment(postId: widget.post.id, content: text, authorName: widget.authorName);
    } catch (e) {
      debugPrint('댓글 저장 실패: $e');
      _toast('댓글을 등록하지 못했어요.');
    }
  }

  Future<void> _deleteComment(String commentId) async {
    try {
      await _store.deleteComment(widget.post.id, commentId);
    } catch (e) {
      debugPrint('댓글 삭제 실패: $e');
      _toast('댓글을 삭제하지 못했어요.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final uid = _store.currentUserId;
    return StreamBuilder<PostSnap>(
      stream: _postStream,
      builder: (context, snap) {
        if (snap.hasError) {
          return Scaffold(appBar: AppBar(title: const Text('게시글')), body: const Center(child: Text('게시글을 불러오지 못했어요.')));
        }
        if (!snap.hasData) {
          return Scaffold(appBar: AppBar(title: const Text('게시글')), body: const Center(child: CircularProgressIndicator()));
        }
        final post = snap.data!.data();
        if (post == null) {
          return Scaffold(appBar: AppBar(title: const Text('게시글')), body: const Center(child: Text('삭제되었거나 찾을 수 없는 게시글이에요.')));
        }
        final mine = post['authorId'] == uid;
        final at = (post['createdAt'] as Timestamp?)?.toDate();
        final author = (post['authorName'] ?? '익명').toString();

        return Scaffold(
          appBar: AppBar(
            title: const Text('게시글'),
            actions: [
              if (mine)
                PopupMenuButton<String>(
                  enabled: !_busy,
                  onSelected: (v) => v == 'edit' ? _edit(snap.data!) : _delete(),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Text('수정')),
                    PopupMenuItem(value: 'delete', child: Text('삭제')),
                  ],
                ),
            ],
          ),
          body: Column(children: [
            Expanded(
              child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: _commentsStream,
                builder: (context, cs) {
                  final comments = cs.data?.docs ?? [];
                  return ListView(padding: const EdgeInsets.all(16), children: [
                    Text((post['title'] ?? '').toString(), style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    Text('$author${mine ? ' (나)' : ''}${at == null ? '' : ' · ${timeAgo(at)}'}', style: theme.textTheme.bodySmall),
                    const SizedBox(height: 16),
                    Text((post['content'] ?? '').toString(), style: theme.textTheme.bodyLarge),
                    const Divider(height: 36),
                    Text('댓글 ${comments.length}', style: const TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    if (cs.hasError)
                      const Padding(padding: EdgeInsets.symmetric(vertical: 20), child: Center(child: Text('댓글을 불러오지 못했어요.')))
                    else if (cs.data == null)
                      const Padding(padding: EdgeInsets.symmetric(vertical: 20), child: Center(child: CircularProgressIndicator()))
                    else if (comments.isEmpty)
                      const Padding(padding: EdgeInsets.symmetric(vertical: 20), child: Center(child: Text('첫 댓글을 남겨보세요.'))),
                    ...comments.map((d) {
                      final c = d.data();
                      final cMine = c['authorId'] == uid;
                      final cAt = (c['createdAt'] as Timestamp?)?.toDate();
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text((c['content'] ?? '').toString()),
                        subtitle: Text('${c['authorName'] ?? '익명'}${cMine ? ' (나)' : ''}${cAt == null ? '' : ' · ${timeAgo(cAt)}'}'),
                        trailing: cMine ? IconButton(onPressed: () => _deleteComment(d.id), icon: const Icon(Icons.close, size: 20)) : null,
                      );
                    }),
                  ]);
                },
              ),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 8, 8),
                child: Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _input,
                      decoration: const InputDecoration(hintText: '댓글을 입력하세요', border: OutlineInputBorder(), isDense: true),
                      onSubmitted: (_) => _addComment(),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton.filled(onPressed: _addComment, icon: const Icon(Icons.send)),
                ]),
              ),
            ),
          ]),
        );
      },
    );
  }
}
