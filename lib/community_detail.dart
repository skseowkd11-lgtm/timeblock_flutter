import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'community_store.dart';

class CommunityDetail extends StatefulWidget {
  const CommunityDetail({
    super.key,
    required this.post,
    required this.authorName,
  });

  final DocumentReference<Map<String, dynamic>> post;
  final String authorName;

  @override
  State<CommunityDetail> createState() => _CommunityDetailState();
}

class _CommunityDetailState extends State<CommunityDetail> {
  final _store = CommunityStore();
  late final _postStream = widget.post.snapshots();
  late final _commentsStream = _store.watchComments(widget.post.id);
  bool _busy = false;

  Future<void> _save(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);

    try {
      await action();
    } catch (error) {
      debugPrint('커뮤니티 저장 실패: $error');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('변경사항을 저장하지 못했어요.')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openEditor({Map<String, dynamic>? post}) async {
    final editing = post != null;
    var title = (post?['title'] ?? '').toString();
    var content = (post?['content'] ?? '').toString();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          title: Text(editing ? '게시글 수정' : '댓글 작성'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (editing)
                  TextFormField(
                    initialValue: title,
                    decoration: const InputDecoration(labelText: '제목'),
                    onChanged: (value) => refresh(() => title = value),
                  ),
                TextFormField(
                  initialValue: content,
                  decoration: InputDecoration(labelText: editing ? '내용' : '댓글'),
                  minLines: 3,
                  maxLines: 6,
                  onChanged: (value) => refresh(() => content = value),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: content.trim().isEmpty ||
                  (editing && title.trim().isEmpty)
                  ? null
                  : () => Navigator.pop(dialogContext, true),
              child: Text(editing ? '저장' : '등록'),
            ),
          ],
        ),
      ),
    );

    if (!mounted || confirmed != true) return;
    await _save(() {
      if (editing) {
        return _store.updatePost(
          postId: widget.post.id,
          title: title,
          content: content,
        );
      }
      return _store.addComment(
        postId: widget.post.id,
        content: content,
        authorName: widget.authorName,
      );
    });
  }

  Future<void> _confirmDelete({String? commentId}) async {
    final label = commentId == null ? '게시글' : '댓글';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('$label 삭제'),
        content: Text('이 ${label}을 삭제할까요?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('삭제'),
          ),
        ],
      ),
    );

    if (!mounted || confirmed != true) return;
    await _save(() async {
      if (commentId != null) {
        await _store.deleteComment(widget.post.id, commentId);
      } else {
        await _store.deletePost(widget.post.id);
        if (mounted) Navigator.pop(context);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final uid = _store.currentUserId;

    return Scaffold(
      appBar: AppBar(title: const Text('게시글')),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: _postStream,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(child: Text('게시글을 불러오지 못했어요.'));
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final post = snapshot.data!.data();
          if (post == null) {
            return const Center(child: Text('삭제되었거나 찾을 수 없는 게시글이에요.'));
          }

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                (post['title'] ?? '').toString(),
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              Text((post['authorName'] ?? '익명').toString()),
              const SizedBox(height: 12),
              Text((post['content'] ?? '').toString()),
              if (post['authorId'] == uid)
                Wrap(
                  children: [
                    TextButton(
                      onPressed: _busy ? null : () => _openEditor(post: post),
                      child: const Text('수정'),
                    ),
                    TextButton(
                      onPressed: _busy ? null : () => _confirmDelete(),
                      child: const Text('삭제'),
                    ),
                  ],
                ),
              const Divider(height: 32),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('댓글'),
                trailing: TextButton(
                  onPressed: _busy ? null : () => _openEditor(),
                  child: const Text('댓글 쓰기'),
                ),
              ),
              StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: _commentsStream,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return const Text('댓글을 불러오지 못했어요.');
                  }
                  final comments = snapshot.data?.docs;
                  if (comments == null) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (comments.isEmpty) {
                    return const Text('아직 댓글이 없어요.');
                  }

                  return Column(
                    children: [
                      for (final comment in comments)
                        ListTile(
                          title: Text((comment.data()['content'] ?? '').toString()),
                          subtitle: Text(
                            (comment.data()['authorName'] ?? '익명').toString(),
                          ),
                          trailing: comment.data()['authorId'] == uid
                              ? IconButton(
                            tooltip: '댓글 삭제',
                            onPressed: _busy
                                ? null
                                : () => _confirmDelete(commentId: comment.id),
                            icon: const Icon(Icons.delete_outline),
                          )
                              : null,
                        ),
                    ],
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }
}