import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class CommunityStore {
  CollectionReference<Map<String, dynamic>> get _posts =>
      FirebaseFirestore.instance.collection('posts');

  CollectionReference<Map<String, dynamic>> _comments(String postId) =>
      _posts.doc(postId).collection('comments');

  String get currentUserId {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw StateError('커뮤니티를 이용하려면 로그인해 주세요.');
    }
    return user.uid;
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> watchPosts() =>
      _posts.orderBy('createdAt', descending: true).snapshots();

  Stream<QuerySnapshot<Map<String, dynamic>>> watchComments(String postId) =>
      _comments(postId).orderBy('createdAt').snapshots();

  Future<void> addPost({
    required String title,
    required String content,
    required String authorName,
  }) async {
    await _posts.add({
      'title': title.trim(),
      'content': content.trim(),
      'authorId': currentUserId,
      'authorName': authorName,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> updatePost({
    required String postId,
    required String title,
    required String content,
  }) =>
      _posts.doc(postId).update({
        'title': title.trim(),
        'content': content.trim(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

  /// 글을 지울 때 하위 comments 도 함께 지워요. (Firestore 는 자동으로 지우지 않아요)
  Future<void> deletePost(String postId) async {
    final comments = await _comments(postId).get();
    final batch = FirebaseFirestore.instance.batch();
    for (final d in comments.docs) {
      batch.delete(d.reference);
    }
    batch.delete(_posts.doc(postId));
    await batch.commit();
  }

  Future<void> addComment({
    required String postId,
    required String content,
    required String authorName,
  }) async {
    await _comments(postId).add({
      'content': content.trim(),
      'authorId': currentUserId,
      'authorName': authorName,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> deleteComment(String postId, String commentId) =>
      _comments(postId).doc(commentId).delete();
}