import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide User;

import 'supabase_config.dart';
import 'legal_content.dart';

class DatingProfile {
  const DatingProfile({
    required this.uid,
    required this.name,
    required this.age,
    required this.gender,
    required this.looking,
    required this.city,
    required this.bio,
    required this.interests,
    required this.photoUrls,
  });

  final String uid;
  final String name;
  final int age;
  final String gender;
  final String looking;
  final String city;
  final String bio;
  final List<String> interests;
  final List<String> photoUrls;

  static DatingProfile? fromSnapshot(
      DocumentSnapshot<Map<String, dynamic>> snapshot) {
    final data = snapshot.data();
    if (data == null || data['uid'] != snapshot.id) return null;
    final photos = (data['photoUrls'] as List<dynamic>? ?? [])
        .whereType<String>()
        .toList();
    final age = data['age'];
    if (age is! int || age < 18 || photos.isEmpty) return null;
    return DatingProfile(
      uid: snapshot.id,
      name: data['name'] as String? ?? '',
      age: age,
      gender: data['gender'] as String? ?? '',
      looking: data['looking'] as String? ?? '',
      city: data['city'] as String? ?? '',
      bio: data['bio'] as String? ?? '',
      interests: (data['interests'] as List<dynamic>? ?? [])
          .whereType<String>()
          .toList(),
      photoUrls: photos,
    );
  }
}

class CommunityPostData {
  const CommunityPostData({
    required this.id,
    required this.authorUid,
    required this.caption,
    required this.imageUrl,
    required this.createdAt,
  });

  final String id;
  final String authorUid;
  final String caption;
  final String? imageUrl;
  final DateTime createdAt;

  factory CommunityPostData.fromSnapshot(
      QueryDocumentSnapshot<Map<String, dynamic>> snapshot) {
    final data = snapshot.data();
    return CommunityPostData(
      id: snapshot.id,
      authorUid: data['authorUid'] as String? ?? '',
      caption: data['caption'] as String? ?? '',
      imageUrl: data['imageUrl'] as String?,
      createdAt: (data['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
    );
  }
}

class ConversationData {
  const ConversationData({
    required this.id,
    required this.participants,
    required this.createdAt,
  });

  final String id;
  final List<String> participants;
  final DateTime createdAt;

  factory ConversationData.fromSnapshot(
      QueryDocumentSnapshot<Map<String, dynamic>> snapshot) {
    final data = snapshot.data();
    return ConversationData(
      id: snapshot.id,
      participants: (data['participants'] as List<dynamic>? ?? [])
          .whereType<String>()
          .toList(),
      createdAt: (data['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
    );
  }
}

class ChatMessageData {
  const ChatMessageData({
    required this.senderUid,
    required this.text,
    required this.createdAt,
  });

  final String senderUid;
  final String text;
  final DateTime createdAt;

  factory ChatMessageData.fromSnapshot(
      QueryDocumentSnapshot<Map<String, dynamic>> snapshot) {
    final data = snapshot.data();
    return ChatMessageData(
      senderUid: data['senderUid'] as String? ?? '',
      text: data['text'] as String? ?? '',
      createdAt: (data['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
    );
  }
}

class AppRepository {
  AppRepository._();
  static final instance = AppRepository._();

  // Enterprise Native Mode databases have a named ID instead of (default).
  final FirebaseFirestore _db = FirebaseFirestore.instanceFor(
    app: Firebase.app(),
    databaseId: 'parche',
  );

  CollectionReference<Map<String, dynamic>> get _profiles =>
      _db.collection('profiles');
  CollectionReference<Map<String, dynamic>> get _posts =>
      _db.collection('posts');
  CollectionReference<Map<String, dynamic>> get _conversations =>
      _db.collection('conversations');

  String get _uid {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) throw StateError('Debes iniciar sesión.');
    return uid;
  }

  Future<DatingProfile?> getProfile(String uid) async =>
      DatingProfile.fromSnapshot(await _profiles.doc(uid).get());

  DocumentReference<Map<String, dynamic>> _legalAcceptance(String uid) => _db
      .collection('legal_acceptances')
      .doc(uid)
      .collection('acceptances')
      .doc(legalVersion);

  Future<bool> hasAcceptedCurrentLegal(String uid) async =>
      (await _legalAcceptance(uid).get()).exists;

  Future<void> acceptCurrentLegal() async {
    final uid = _uid;
    final reference = _legalAcceptance(uid);
    if ((await reference.get()).exists) return;
    await reference.set({
      'uid': uid,
      'version': legalVersion,
      'acceptedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<bool> hasDeletionRequest() async =>
      (await _db.collection('deletion_requests').doc(_uid).get()).exists;

  Future<void> requestAccountDeletion() async {
    final uid = _uid;
    final reference = _db.collection('deletion_requests').doc(uid);
    if ((await reference.get()).exists) return;
    await reference.set({
      'uid': uid,
      'requestedAt': FieldValue.serverTimestamp(),
      'status': 'pending',
    });
  }

  Stream<List<DatingProfile>> watchProfiles() =>
      _profiles.limit(100).snapshots().map((snapshot) => snapshot.docs
          .map(DatingProfile.fromSnapshot)
          .whereType<DatingProfile>()
          .toList());

  Stream<DatingProfile?> watchProfile(String uid) =>
      _profiles.doc(uid).snapshots().map(DatingProfile.fromSnapshot);

  Future<void> saveProfile(DatingProfile profile) async {
    if (profile.uid != _uid) throw StateError('Perfil no autorizado.');
    final reference = _profiles.doc(profile.uid);
    await _db.runTransaction((transaction) async {
      final existing = await transaction.get(reference);
      final data = <String, dynamic>{
        'uid': profile.uid,
        'name': profile.name,
        'age': profile.age,
        'gender': profile.gender,
        'looking': profile.looking,
        'city': profile.city,
        'bio': profile.bio,
        'interests': profile.interests,
        'photoUrls': profile.photoUrls,
        'updatedAt': FieldValue.serverTimestamp(),
      };
      if (existing.exists) {
        transaction.update(reference, data);
      } else {
        transaction.set(reference, {
          ...data,
          'createdAt': FieldValue.serverTimestamp(),
        });
      }
    });
  }

  Stream<Set<String>> watchOutgoingLikes() => _profiles
      .doc(_uid)
      .collection('likes')
      .snapshots()
      .map((snapshot) => snapshot.docs.map((doc) => doc.id).toSet());

  Stream<Set<String>> watchPasses() => _profiles
      .doc(_uid)
      .collection('passes')
      .snapshots()
      .map((snapshot) => snapshot.docs.map((doc) => doc.id).toSet());

  Stream<Set<String>> watchBlocks() => _profiles
      .doc(_uid)
      .collection('blocks')
      .snapshots()
      .map((snapshot) => snapshot.docs.map((doc) => doc.id).toSet());

  Future<void> passProfile(String targetUid) => _profiles
      .doc(_uid)
      .collection('passes')
      .doc(targetUid)
      .set({'targetUid': targetUid, 'createdAt': FieldValue.serverTimestamp()});

  Future<bool> likeProfile(String targetUid) async {
    final uid = _uid;
    if (uid == targetUid) throw StateError('No puedes darte me gusta.');
    await _profiles.doc(uid).collection('likes').doc(targetUid).set({
      'targetUid': targetUid,
      'createdAt': FieldValue.serverTimestamp(),
    });
    return ensureMutualMatch(targetUid);
  }

  Future<bool> ensureMutualMatch(String targetUid) async {
    final uid = _uid;
    if (uid == targetUid) return false;
    final outgoing =
        await _profiles.doc(uid).collection('likes').doc(targetUid).get();
    if (!outgoing.exists) return false;
    final incoming =
        await _profiles.doc(targetUid).collection('likes').doc(uid).get();
    if (!incoming.exists) return false;
    final participants = [uid, targetUid]..sort();
    final id = participants.join('_');
    final reference = _conversations.doc(id);
    await _db.runTransaction((transaction) async {
      final existing = await transaction.get(reference);
      if (!existing.exists) {
        transaction.set(reference, {
          'participants': participants,
          'createdAt': FieldValue.serverTimestamp(),
        });
      }
    });
    return true;
  }

  Future<void> blockProfile(String targetUid) => _profiles
      .doc(_uid)
      .collection('blocks')
      .doc(targetUid)
      .set({'targetUid': targetUid, 'createdAt': FieldValue.serverTimestamp()});

  Stream<List<CommunityPostData>> watchPosts() => _posts
      .orderBy('createdAt', descending: true)
      .limit(50)
      .snapshots()
      .map((snapshot) =>
          snapshot.docs.map(CommunityPostData.fromSnapshot).toList());

  Stream<List<CommunityPostData>> watchPostsByAuthor(String uid) =>
      _posts.where('authorUid', isEqualTo: uid).snapshots().map((snapshot) =>
          snapshot.docs.map(CommunityPostData.fromSnapshot).toList()
            ..sort((a, b) => b.createdAt.compareTo(a.createdAt)));

  Future<void> createPost(String caption, String? imageUrl) async {
    final uid = _uid;
    await _posts.add({
      'authorUid': uid,
      'caption': caption.trim(),
      if (imageUrl != null) 'imageUrl': imageUrl,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> deletePost(String postId) => _posts.doc(postId).delete();

  Stream<bool> watchPostLiked(String postId) => _posts
      .doc(postId)
      .collection('likes')
      .doc(_uid)
      .snapshots()
      .map((snapshot) => snapshot.exists);

  Stream<Set<String>> watchPostLikes(String postId) => _posts
      .doc(postId)
      .collection('likes')
      .snapshots()
      .map((snapshot) => snapshot.docs.map((doc) => doc.id).toSet());

  Future<void> togglePostLike(String postId, bool liked) async {
    final uid = _uid;
    final reference = _posts.doc(postId).collection('likes').doc(uid);
    if (liked) {
      await reference.delete();
    } else {
      await reference.set({
        'uid': uid,
        'createdAt': FieldValue.serverTimestamp(),
      });
    }
  }

  Stream<List<Map<String, dynamic>>> watchComments(String postId) => _posts
      .doc(postId)
      .collection('comments')
      .orderBy('createdAt')
      .limit(100)
      .snapshots()
      .map((snapshot) => snapshot.docs.map((doc) => doc.data()).toList());

  Future<void> addComment(String postId, String text) =>
      _posts.doc(postId).collection('comments').add({
        'authorUid': _uid,
        'text': text.trim(),
        'createdAt': FieldValue.serverTimestamp(),
      });

  Stream<List<ConversationData>> watchConversations() => _conversations
      .where('participants', arrayContains: _uid)
      .snapshots()
      .map((snapshot) =>
          snapshot.docs.map(ConversationData.fromSnapshot).toList()
            ..sort((a, b) => b.createdAt.compareTo(a.createdAt)));

  Stream<List<ChatMessageData>> watchMessages(String conversationId) =>
      _conversations
          .doc(conversationId)
          .collection('messages')
          .orderBy('createdAt')
          .limit(100)
          .snapshots()
          .map((snapshot) =>
              snapshot.docs.map(ChatMessageData.fromSnapshot).toList());

  Future<void> sendMessage(String conversationId, String text) =>
      _conversations.doc(conversationId).collection('messages').add({
        'senderUid': _uid,
        'text': text.trim(),
        'createdAt': FieldValue.serverTimestamp(),
      });

  Future<void> reportContent({
    required String targetType,
    required String targetId,
    required String reason,
  }) =>
      _db.collection('reports').add({
        'reporterUid': _uid,
        'targetType': targetType,
        'targetId': targetId,
        'reason': reason,
        'createdAt': FieldValue.serverTimestamp(),
      });

  Future<String> uploadImage(Uint8List bytes) async {
    if (!supabaseConfigured) {
      throw StateError('Falta configurar Supabase para subir imágenes.');
    }
    if (bytes.isEmpty || bytes.length > 650 * 1024) {
      throw StateError('La imagen debe pesar menos de 650 KB.');
    }
    final mime = _imageMime(bytes);
    if (mime == null) {
      throw StateError('Elige una imagen JPEG, PNG o WebP.');
    }
    final token = await FirebaseAuth.instance.currentUser!.getIdToken(true);
    final response = await Supabase.instance.client.functions.invoke(
      'profile-photos',
      headers: {'Authorization': 'Bearer $token'},
      body: {
        'action': 'upload',
        'content_type': mime,
        'image_base64': base64Encode(bytes),
      },
    );
    if (response.status < 200 || response.status >= 300) {
      throw StateError('No se pudo subir la imagen (${response.status}).');
    }
    final data = response.data;
    if (data is! Map || data['url'] is! String) {
      throw StateError('Supabase no devolvió la URL de la imagen.');
    }
    return data['url'] as String;
  }

  String? _imageMime(Uint8List bytes) {
    if (bytes.length >= 3 &&
        bytes[0] == 0xff &&
        bytes[1] == 0xd8 &&
        bytes[2] == 0xff) {
      return 'image/jpeg';
    }
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4e &&
        bytes[3] == 0x47) {
      return 'image/png';
    }
    if (bytes.length >= 12 &&
        String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
        String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP') {
      return 'image/webp';
    }
    return null;
  }
}
