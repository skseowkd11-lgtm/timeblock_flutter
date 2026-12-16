import 'package:flutter/material.dart';
import 'community_detail.dart';
import 'community_store.dart';

class CommunityFeed extends StatefulWidget {
  const CommunityFeed({super.key, required this.authorName});

  final String authorName;

  @override
  State<CommunityFeed> createState() => _CommunityFeedState();
}

class _CommunityFeedState extends State<CommunityFeed> {
  final _store = CommunityStore();
  late final _posts = _store.watchPosts();
  String _query = '';

  Future<void> _writePost() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => _PostComposer(
          onPublish: (title, content) => _store.addPost(
            title: title,
            content: content,
            authorName: widget.authorName,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 12, 12),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: Theme.of(context).colorScheme.primary,
                foregroundColor: Theme.of(context).colorScheme.onPrimary,
                child: const Text('T'),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '캠퍼스 커뮤니티',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              IconButton.filled(
                tooltip: '글쓰기',
                onPressed: _writePost,
                icon: const Icon(Icons.edit_outlined),
              ),
            ],
          ),
        ),
        Container(
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: LinearGradient(
              colors: [
                Theme.of(context).colorScheme.primaryContainer,
                Theme.of(context).colorScheme.surfaceContainerLow,
              ],
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '우리 학교 이야기',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              const Text('같은 캠퍼스 학생들과 익명으로 정보를 나눠보세요.'),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: '게시글 검색',
            ),
            onChanged: (value) => setState(() {
              _query = value.trim().toLowerCase();
            }),
          ),
        ),
        Expanded(
          child: StreamBuilder(
            stream: _posts,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const Center(child: Text('게시글을 불러오지 못했어요.'));
              }

              final data = snapshot.data;
              if (data == null) {
                return const Center(child: CircularProgressIndicator());
              }

              final posts = data.docs.where((post) {
                final fields = post.data();
                final title = (fields['title'] ?? '').toString().toLowerCase();
                final content = (fields['content'] ?? '').toString().toLowerCase();
                return title.contains(_query) || content.contains(_query);
              }).toList();

              if (posts.isEmpty) {
                return Center(
                  child: Text(_query.isEmpty ? '아직 게시글이 없어요.' : '검색 결과가 없어요.'),
                );
              }

              return ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: posts.length,
                itemBuilder: (context, index) {
                  final fields = posts[index].data();
                  return Card(
                    child: ListTile(
                      onTap: () {
                        Navigator.of(context).push<void>(
                          MaterialPageRoute<void>(
                            builder: (_) => CommunityDetail(
                              post: posts[index].reference,
                              authorName: widget.authorName,
                            ),
                          ),
                        );
                      },
                      title: Text((fields['title'] ?? '').toString()),
                      subtitle: Text(
                        '${fields['authorName'] ?? '익명'}\n${fields['content'] ?? ''}',
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _PostComposer extends StatefulWidget {
  const _PostComposer({required this.onPublish});

  final Future<void> Function(String title, String content) onPublish;

  @override
  State<_PostComposer> createState() => _PostComposerState();
}

class _PostComposerState extends State<_PostComposer> {
  String _title = '';
  String _content = '';
  bool _saving = false;
  String? _error;

  Future<void> _publish() async {
    if (_saving || _title.trim().isEmpty || _content.trim().isEmpty) return;

    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      await widget.onPublish(_title.trim(), _content.trim());
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      debugPrint('게시글 저장 실패: $error');
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = '게시글을 올리지 못했어요. 다시 시도해 주세요.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final canPublish =
        !_saving && _title.trim().isNotEmpty && _content.trim().isNotEmpty;

    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('게시글 작성'),
          actions: [
            TextButton(
              onPressed: canPublish ? _publish : null,
              child: Text(_saving ? '올리는 중…' : '올리기'),
            ),
          ],
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              TextField(
                enabled: !_saving,
                decoration: const InputDecoration(labelText: '제목'),
                textInputAction: TextInputAction.next,
                onChanged: (value) => setState(() => _title = value),
              ),
              const SizedBox(height: 16),
              TextField(
                enabled: !_saving,
                minLines: 8,
                maxLines: null,
                keyboardType: TextInputType.multiline,
                decoration: const InputDecoration(
                  labelText: '내용',
                  alignLabelWithHint: true,
                  border: OutlineInputBorder(),
                ),
                onChanged: (value) => setState(() => _content = value),
              ),
              if (_error != null) Text(_error!),
            ],
          ),
        ),
      ),
    );
  }
}