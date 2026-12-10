import 'dart:async';
import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'app_repository.dart';
import 'onboarding_screen.dart';
import 'legal_content.dart';
import 'push_notifications.dart';

const _ink = Color(0xFF172144);
const _paper = Color(0xFFF8F7F3);
const _lime = Color(0xFFFFD34D);
const _coral = Color(0xFFEF476F);

class RealHomeScreen extends StatefulWidget {
  const RealHomeScreen({super.key});

  @override
  State<RealHomeScreen> createState() => _RealHomeScreenState();
}

class _RealHomeScreenState extends State<RealHomeScreen> {
  final _repository = AppRepository.instance;
  late final Stream<List<DatingProfile>> _profiles;
  late final Stream<DatingProfile?> _myProfile;
  late final Stream<List<CommunityPostData>> _posts;
  late final Stream<List<CommunityPostData>> _myPosts;
  late final Stream<List<ConversationData>> _conversations;
  final _postLikes = <String, Stream<Set<String>>>{};
  final _postComments = <String, Stream<List<Map<String, dynamic>>>>{};
  final _postAuthors = <String, Future<DatingProfile?>>{};
  final _subscriptions = <StreamSubscription<Set<String>>>[];
  Set<String> _liked = {};
  final Set<String> _checkedLikes = {};
  Set<String> _passed = {};
  Set<String> _blocked = {};
  int _tab = 0;
  bool _busy = false;

  String get _uid => FirebaseAuth.instance.currentUser!.uid;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(PushNotifications.instance
          .start(
        _uid,
        onForeground: (title, body) => _showMessage(
          body.isEmpty ? title : '$title: $body',
        ),
      )
          .catchError((Object error) {
        _showMessage('No se pudieron activar las notificaciones.');
      }));
    });
    _profiles = _repository.watchProfiles();
    _myProfile = _repository.watchProfile(_uid);
    _posts = _repository.watchPosts();
    _myPosts = _repository.watchPostsByAuthor(_uid);
    _conversations = _repository.watchConversations();
    _subscriptions.addAll([
      _repository.watchOutgoingLikes().listen((ids) {
        if (mounted) setState(() => _liked = ids);
        for (final targetUid in ids.difference(_checkedLikes)) {
          _checkedLikes.add(targetUid);
          unawaited(_repository
              .ensureMutualMatch(targetUid)
              .then((_) {}, onError: (Object error) => _showError(error)));
        }
      }, onError: _showError),
      _repository.watchPasses().listen((ids) {
        if (mounted) setState(() => _passed = ids);
      }, onError: _showError),
      _repository.watchBlocks().listen((ids) {
        if (mounted) setState(() => _blocked = ids);
      }, onError: _showError),
    ]);
  }

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    super.dispose();
  }

  void _showMessage(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  void _showError(Object error) {
    _showMessage('No se pudo completar la acción: $error');
  }

  Future<void> _signOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('¿Cerrar sesión?'),
        content: const Text('Podrás volver a entrar con tu cuenta.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Cerrar sesión'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await PushNotifications.instance.stop();
      await FirebaseAuth.instance.signOut();
    }
  }

  Future<void> _requestDeletion() async {
    bool alreadyRequested;
    try {
      alreadyRequested = await _repository.hasDeletionRequest();
    } catch (error) {
      _showError(error);
      return;
    }
    if (!mounted) return;
    if (alreadyRequested) {
      _showMessage('Tu solicitud de eliminación ya fue registrada.');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Solicitar eliminación de cuenta'),
        content: const Text(
            'Registraremos tu solicitud para eliminar la cuenta y sus datos asociados. La eliminación no es inmediata: el responsable debe procesarla. No basta con cerrar sesión.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Enviar solicitud')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _repository.requestAccountDeletion();
      _showMessage(
          'Solicitud registrada. La cuenta sigue activa hasta que se procese.');
    } catch (error) {
      _showError(error);
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      _showError(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool _compatible(DatingProfile me, DatingProfile other) {
    bool accepts(String looking, String gender) =>
        looking == 'Todas las personas' ||
        (looking == 'Mujeres' && gender == 'Mujer') ||
        (looking == 'Hombres' && gender == 'Hombre');
    return accepts(me.looking, other.gender) &&
        accepts(other.looking, me.gender);
  }

  Future<void> _report(String type, String id) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Reportar contenido'),
        children: [
          for (final value in [
            'Acoso',
            'Contenido inapropiado',
            'Suplantación',
            'Menor de edad',
            'Otro motivo',
          ])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, value),
              child: Text(value),
            ),
        ],
      ),
    );
    if (reason == null) return;
    await _run(() async {
      await _repository.reportContent(
          targetType: type, targetId: id, reason: reason);
      _showMessage(
          'Reporte enviado. Gracias por ayudarnos a cuidar la comunidad.');
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: _paper,
        appBar: AppBar(
          backgroundColor: _paper,
          titleSpacing: 18,
          title: Row(mainAxisSize: MainAxisSize.min, children: [
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.82, end: 1),
              duration: const Duration(milliseconds: 550),
              curve: Curves.easeOutBack,
              builder: (context, value, child) => Transform.scale(
                scale: value,
                child: child,
              ),
              child: Image.asset('assets/images/parche_icon.png',
                  height: 37, width: 37),
            ),
            const SizedBox(width: 10),
            const Text('Parche',
                style: TextStyle(
                    color: _ink,
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.8)),
          ]),
          actions: [
            if (_tab == 4)
              TextButton.icon(
                onPressed: _signOut,
                icon: const Icon(Icons.logout_rounded, size: 19),
                label: const Text('Salir'),
              ),
            const SizedBox(width: 8),
          ],
        ),
        body: StreamBuilder<DatingProfile?>(
          stream: _myProfile,
          builder: (context, ownSnapshot) {
            if (ownSnapshot.hasError) {
              return _status(
                  'No se pudo cargar tu perfil. Revisa tu conexión.');
            }
            if (ownSnapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            final me = ownSnapshot.data;
            if (me == null) {
              return _status(
                  'Tu perfil aún no está disponible. Vuelve a guardar tus datos.');
            }
            return StreamBuilder<List<DatingProfile>>(
              stream: _profiles,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return _status(
                      'No se pudieron cargar los perfiles. Revisa Firestore y tu conexión.');
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final profiles = snapshot.data!;
                return Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: switch (_tab) {
                      0 => _discover(me, profiles),
                      1 => _feed(me),
                      2 => _matches(),
                      3 => _chats(),
                      _ => _profile(me),
                    },
                  ),
                );
              },
            );
          },
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (value) => setState(() => _tab = value),
          destinations: const [
            NavigationDestination(
                icon: Icon(Icons.explore_outlined), label: 'Descubrir'),
            NavigationDestination(
                icon: Icon(Icons.view_stream_outlined), label: 'Comunidad'),
            NavigationDestination(
                icon: Icon(Icons.favorite_border), label: 'Matches'),
            NavigationDestination(
                icon: Icon(Icons.chat_bubble_outline), label: 'Chats'),
            NavigationDestination(
                icon: Icon(Icons.person_outline), label: 'Perfil'),
          ],
        ),
      );

  Widget _status(String text) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(text,
              textAlign: TextAlign.center,
              style: const TextStyle(color: _ink, fontSize: 17)),
        ),
      );

  Widget _discover(DatingProfile me, List<DatingProfile> profiles) {
    final candidates = profiles
        .where((profile) => profile.uid != _uid)
        .where((profile) => !_liked.contains(profile.uid))
        .where((profile) => !_passed.contains(profile.uid))
        .where((profile) => !_blocked.contains(profile.uid))
        .where((profile) => _compatible(me, profile))
        .toList();
    if (candidates.isEmpty) {
      final others = profiles.where((profile) => profile.uid != _uid).toList();
      if (others.isEmpty) {
        return _status(
            'Aún no hay otros perfiles publicados. Si alguien acaba de registrarse, comprueba que haya terminado de guardar su foto y perfil.');
      }
      if (others.every((profile) => !_compatible(me, profile))) {
        return _status(
            'Hay otros perfiles, pero las preferencias de género no coinciden en ambos sentidos. Revisa "Busco" en tu perfil y pide a la otra persona que revise el suyo.');
      }
      if (others.every((profile) => _liked.contains(profile.uid))) {
        return _status(
            'Ya enviaste un me gusta a todos los perfiles compatibles. Si es mutuo, aparecerán en Matches.');
      }
      return _status('Ya viste todos los perfiles compatibles disponibles.');
    }
    final candidate = candidates.first;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: AspectRatio(
            aspectRatio: 0.8,
            child: Image.network(candidate.photoUrls.first,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) =>
                    const Center(child: Icon(Icons.person, size: 72))),
          ),
        ),
        const SizedBox(height: 18),
        Row(children: [
          Expanded(
              child: Text('${candidate.name}, ${candidate.age}',
                  style: const TextStyle(
                      fontSize: 27, fontWeight: FontWeight.bold))),
          PopupMenuButton<String>(
            tooltip: 'Seguridad',
            onSelected: (value) {
              if (value == 'report') {
                _report('profile', candidate.uid);
              } else {
                _run(() async {
                  await _repository.blockProfile(candidate.uid);
                  _showMessage('Perfil bloqueado.');
                });
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'report', child: Text('Reportar perfil')),
              PopupMenuItem(value: 'block', child: Text('Bloquear perfil')),
            ],
          ),
        ]),
        Text(candidate.city, style: const TextStyle(color: Colors.black54)),
        if (candidate.bio.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(candidate.bio),
        ],
        if (candidate.interests.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(
              spacing: 6,
              children: candidate.interests
                  .map((value) => Chip(label: Text(value)))
                  .toList()),
        ],
        const SizedBox(height: 16),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          OutlinedButton.icon(
            onPressed: _busy
                ? null
                : () => _run(() => _repository.passProfile(candidate.uid)),
            icon: const Icon(Icons.close),
            label: const Text('Pasar'),
          ),
          const SizedBox(width: 14),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: _coral),
            onPressed: _busy
                ? null
                : () => _run(() async {
                      final matched =
                          await _repository.likeProfile(candidate.uid);
                      _showMessage(matched
                          ? '¡Es un match! Ya pueden conversar en Chats.'
                          : 'Me gusta enviado. Si también le gustas, aparecerá un chat.');
                      if (matched && mounted) setState(() => _tab = 2);
                    }),
            icon: const Icon(Icons.favorite),
            label: const Text('Me gusta'),
          ),
        ]),
      ],
    );
  }

  Future<void> _createPost(DatingProfile me) async {
    final draft = await showModalBottomSheet<(String, XFile?)>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: _paper,
      builder: (_) => _PostComposerSheet(profile: me),
    );
    if (draft == null) return;
    await _run(() async {
      String? imageUrl;
      if (draft.$2 != null) {
        imageUrl = await _repository.uploadImage(await draft.$2!.readAsBytes());
      }
      await _repository.createPost(draft.$1, imageUrl);
      _showMessage('Publicación compartida.');
    });
  }

  Widget _feed(DatingProfile me) => StreamBuilder<List<CommunityPostData>>(
        stream: _posts,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return _status('No se pudieron cargar las publicaciones.');
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final posts = snapshot.data!
              .where((post) => !_blocked.contains(post.authorUid))
              .toList();
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: posts.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Material(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: _busy ? null : () => _createPost(me),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(children: [
                              CircleAvatar(
                                backgroundColor: _lime,
                                backgroundImage: me.photoUrls.isNotEmpty
                                    ? NetworkImage(me.photoUrls.first)
                                    : null,
                                child: me.photoUrls.isEmpty
                                    ? const Icon(Icons.person_outline)
                                    : null,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text('¿Qué plan tienes en mente?',
                                    style: TextStyle(
                                        color: _ink.withValues(alpha: 0.68),
                                        fontSize: 16)),
                              ),
                            ]),
                            const SizedBox(height: 14),
                            const Divider(height: 1),
                            const SizedBox(height: 12),
                            const Row(children: [
                              Icon(Icons.photo_outlined,
                                  color: _coral, size: 20),
                              SizedBox(width: 7),
                              Text('Foto'),
                              Spacer(),
                              Text('Compartir en Parche',
                                  style:
                                      TextStyle(fontWeight: FontWeight.w600)),
                              SizedBox(width: 5),
                              Icon(Icons.arrow_forward, size: 18),
                            ]),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }
              return _postCard(posts[index - 1]);
            },
          );
        },
      );

  Widget _postCard(CommunityPostData post) => Card(
        margin: const EdgeInsets.only(bottom: 14),
        color: Colors.white,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: FutureBuilder<DatingProfile?>(
                  future: _postAuthors.putIfAbsent(post.authorUid,
                      () => _repository.getProfile(post.authorUid)),
                  builder: (context, snapshot) {
                    final author = snapshot.data;
                    return InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: post.authorUid == _uid
                          ? null
                          : () => Navigator.push(
                                context,
                                MaterialPageRoute<void>(
                                  builder: (_) =>
                                      _PublicProfileScreen(uid: post.authorUid),
                                ),
                              ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(children: [
                          CircleAvatar(
                            radius: 20,
                            backgroundColor: _lime,
                            backgroundImage:
                                author?.photoUrls.isNotEmpty == true
                                    ? NetworkImage(author!.photoUrls.first)
                                    : null,
                            child: author == null
                                ? const Icon(Icons.person_outline, size: 20)
                                : null,
                          ),
                          const SizedBox(width: 10),
                          Flexible(
                            child: Text(author?.name ?? 'Miembro de Parche',
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700, color: _ink)),
                          ),
                          if (post.authorUid != _uid) ...[
                            const SizedBox(width: 4),
                            const Icon(Icons.chevron_right,
                                size: 17, color: Colors.black45),
                          ],
                        ]),
                      ),
                    );
                  },
                ),
              ),
              PopupMenuButton<String>(
                onSelected: (value) {
                  if (value == 'report') {
                    _report('post', post.id);
                  } else if (value == 'block') {
                    _run(() async {
                      await _repository.blockProfile(post.authorUid);
                      _showMessage('Usuario bloqueado.');
                    });
                  } else if (value == 'delete') {
                    _run(() => _repository.deletePost(post.id));
                  }
                },
                itemBuilder: (_) => [
                  if (post.authorUid == _uid)
                    const PopupMenuItem(
                        value: 'delete', child: Text('Eliminar publicación')),
                  if (post.authorUid != _uid) ...[
                    const PopupMenuItem(
                        value: 'report', child: Text('Reportar publicación')),
                    const PopupMenuItem(
                        value: 'block', child: Text('Bloquear usuario')),
                  ],
                ],
              ),
            ]),
            if (post.caption.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(post.caption),
            ],
            if (post.imageUrl != null) ...[
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.network(post.imageUrl!,
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stackTrace) =>
                        const Icon(Icons.broken_image_outlined)),
              ),
            ],
            const SizedBox(height: 10),
            Row(children: [
              StreamBuilder<Set<String>>(
                stream: _postLikes.putIfAbsent(
                    post.id, () => _repository.watchPostLikes(post.id)),
                builder: (context, snapshot) {
                  final likes = snapshot.data ?? <String>{};
                  final liked = likes.contains(_uid);
                  return TextButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _run(
                            () => _repository.togglePostLike(post.id, liked)),
                    icon: Icon(liked ? Icons.favorite : Icons.favorite_border,
                        color: liked ? _coral : _ink),
                    label: Text('${likes.length}',
                        style: const TextStyle(color: _ink)),
                  );
                },
              ),
              StreamBuilder<List<Map<String, dynamic>>>(
                stream: _postComments.putIfAbsent(
                    post.id, () => _repository.watchComments(post.id)),
                builder: (context, snapshot) => TextButton.icon(
                  onPressed: () => _comments(post),
                  icon: const Icon(Icons.chat_bubble_outline, color: _ink),
                  label: Text('${snapshot.data?.length ?? 0}',
                      style: const TextStyle(color: _ink)),
                ),
              ),
            ]),
          ]),
        ),
      );

  Future<void> _comments(CommunityPostData post) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: _paper,
      builder: (_) => _CommentsSheet(postId: post.id),
    );
  }

  Widget _matches() => StreamBuilder<List<ConversationData>>(
        stream: _conversations,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return _status('No se pudieron cargar tus matches.');
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final matches = snapshot.data!
              .where((conversation) =>
                  conversation.participants.length == 2 &&
                  conversation.participants.contains(_uid) &&
                  !conversation.participants
                      .any((uid) => _blocked.contains(uid)))
              .toList();
          if (matches.isEmpty) {
            return _status(
                'Todavía no tienes matches. Cuando dos personas se den Me gusta, aparecerán aquí.');
          }
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: matches.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return const Padding(
                  padding: EdgeInsets.only(bottom: 14),
                  child: Text('Conexiones mutuas',
                      style:
                          TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                );
              }
              final conversation = matches[index - 1];
              final otherUid =
                  conversation.participants.firstWhere((uid) => uid != _uid);
              return FutureBuilder<DatingProfile?>(
                future: _repository.getProfile(otherUid),
                builder: (context, profileSnapshot) {
                  final profile = profileSnapshot.data;
                  return Card(
                    color: Colors.white,
                    margin: const EdgeInsets.only(bottom: 12),
                    child: ListTile(
                      contentPadding: const EdgeInsets.all(12),
                      leading: CircleAvatar(
                        radius: 29,
                        backgroundImage: profile?.photoUrls.isNotEmpty == true
                            ? NetworkImage(profile!.photoUrls.first)
                            : null,
                        child: profile == null
                            ? const Icon(Icons.person_outline)
                            : null,
                      ),
                      title: Text(profile?.name ?? 'Miembro de Parche',
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text(profile?.city ?? 'Match mutuo'),
                      trailing: const Icon(Icons.chat_bubble_outline),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => _ChatScreen(
                              conversation: conversation, otherUid: otherUid),
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          );
        },
      );

  Widget _chats() => StreamBuilder<List<ConversationData>>(
        stream: _conversations,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return _status('No se pudieron cargar tus chats.');
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final conversations = snapshot.data!
              .where((conversation) =>
                  conversation.participants.length == 2 &&
                  !conversation.participants
                      .any((uid) => _blocked.contains(uid)))
              .toList();
          if (conversations.isEmpty) {
            return _status(
                'Cuando dos personas se gusten, podrán conversar aquí.');
          }
          return ListView.builder(
            itemCount: conversations.length,
            itemBuilder: (context, index) {
              final conversation = conversations[index];
              final otherUid =
                  conversation.participants.firstWhere((uid) => uid != _uid);
              return FutureBuilder<DatingProfile?>(
                future: _repository.getProfile(otherUid),
                builder: (context, snapshot) => ListTile(
                  leading: CircleAvatar(
                    backgroundImage: snapshot.data?.photoUrls.isNotEmpty == true
                        ? NetworkImage(snapshot.data!.photoUrls.first)
                        : null,
                    child:
                        snapshot.data == null ? const Icon(Icons.person) : null,
                  ),
                  title: Text(snapshot.data?.name ?? 'Miembro de Parche'),
                  subtitle: const Text('Abrir conversación'),
                  onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => _ChatScreen(
                            conversation: conversation, otherUid: otherUid),
                      )),
                ),
              );
            },
          );
        },
      );

  Widget _profile(DatingProfile me) => ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _ProfileGallery(photos: me.photoUrls),
          const SizedBox(height: 18),
          Text('${me.name}, ${me.age}',
              style: const TextStyle(
                  color: _ink, fontSize: 29, fontWeight: FontWeight.w800)),
          const SizedBox(height: 5),
          Row(children: [
            const Icon(Icons.location_on_outlined, size: 18, color: _coral),
            const SizedBox(width: 4),
            Text(me.city, style: const TextStyle(color: Colors.black54)),
          ]),
          if (me.bio.isNotEmpty) ...[
            const SizedBox(height: 13),
            Text(me.bio, style: const TextStyle(fontSize: 16, height: 1.4)),
          ],
          if (me.interests.isNotEmpty) ...[
            const SizedBox(height: 14),
            Wrap(
                spacing: 7,
                runSpacing: 5,
                children: me.interests
                    .map((value) => Chip(label: Text(value)))
                    .toList()),
          ],
          const SizedBox(height: 20),
          FilledButton.icon(
            style: FilledButton.styleFrom(
                backgroundColor: _lime, foregroundColor: _ink),
            onPressed: () async {
              await Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const OnboardingScreen(isEditing: true),
                  ));
            },
            icon: const Icon(Icons.edit_outlined),
            label: const Text('Editar perfil'),
          ),
          const SizedBox(height: 12),
          TextButton.icon(
            onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                    builder: (_) => const LegalDocumentScreen(
                        document: LegalDocument.terms))),
            icon: const Icon(Icons.description_outlined),
            label: const Text('Términos de uso'),
          ),
          TextButton.icon(
            onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                    builder: (_) => const LegalDocumentScreen(
                        document: LegalDocument.privacy))),
            icon: const Icon(Icons.privacy_tip_outlined),
            label: const Text('Tratamiento de datos'),
          ),
          TextButton.icon(
            onPressed: _requestDeletion,
            icon: const Icon(Icons.person_remove_outlined),
            label: const Text('Solicitar eliminación de cuenta'),
          ),
          const SizedBox(height: 28),
          const Row(children: [
            Icon(Icons.grid_view_rounded, color: _coral),
            SizedBox(width: 9),
            Text('Mis publicaciones',
                style: TextStyle(
                    color: _ink, fontSize: 22, fontWeight: FontWeight.w800)),
          ]),
          const SizedBox(height: 14),
          StreamBuilder<List<CommunityPostData>>(
            stream: _myPosts,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return _status('No se pudieron cargar tus publicaciones.');
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.data!.isEmpty) {
                return const _EmptyPostsMessage(
                    message:
                        'Aún no has publicado nada. Comparte tu primer plan en Comunidad.');
              }
              return Column(
                children:
                    snapshot.data!.map((post) => _postCard(post)).toList(),
              );
            },
          ),
        ],
      );
}

class _ProfileGallery extends StatefulWidget {
  const _ProfileGallery({required this.photos});

  final List<String> photos;

  @override
  State<_ProfileGallery> createState() => _ProfileGalleryState();
}

class _ProfileGalleryState extends State<_ProfileGallery> {
  int _page = 0;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: SizedBox(
          height: 330,
          child: Stack(children: [
            PageView.builder(
              itemCount: widget.photos.length,
              onPageChanged: (page) => setState(() => _page = page),
              itemBuilder: (context, index) => Image.network(
                widget.photos[index],
                width: double.infinity,
                fit: BoxFit.cover,
                loadingBuilder: (context, child, progress) => progress == null
                    ? child
                    : const ColoredBox(
                        color: Color(0xFFE9E7E0),
                        child: Center(child: CircularProgressIndicator())),
                errorBuilder: (context, error, stackTrace) => const ColoredBox(
                  color: Color(0xFFE9E7E0),
                  child: Center(
                      child: Icon(Icons.broken_image_outlined, size: 48)),
                ),
              ),
            ),
            if (widget.photos.length > 1)
              Positioned(
                right: 12,
                bottom: 12,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                  decoration: BoxDecoration(
                    color: _ink.withValues(alpha: 0.82),
                    borderRadius: BorderRadius.circular(30),
                  ),
                  child: Text('${_page + 1}/${widget.photos.length}',
                      style: const TextStyle(color: Colors.white)),
                ),
              ),
          ]),
        ),
      );
}

class _EmptyPostsMessage extends StatelessWidget {
  const _EmptyPostsMessage({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Text(message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.black54)),
      );
}

class _PublicProfileScreen extends StatefulWidget {
  const _PublicProfileScreen({required this.uid});

  final String uid;

  @override
  State<_PublicProfileScreen> createState() => _PublicProfileScreenState();
}

class _PublicProfileScreenState extends State<_PublicProfileScreen> {
  late final Stream<DatingProfile?> _profile;
  late final Stream<List<CommunityPostData>> _posts;

  @override
  void initState() {
    super.initState();
    _profile = AppRepository.instance.watchProfile(widget.uid);
    _posts = AppRepository.instance.watchPostsByAuthor(widget.uid);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: _paper,
        appBar: AppBar(
          backgroundColor: _paper,
          title: const Text('Perfil',
              style: TextStyle(color: _ink, fontWeight: FontWeight.w800)),
        ),
        body: StreamBuilder<DatingProfile?>(
          stream: _profile,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Center(child: Text('No se pudo cargar el perfil.'));
            }
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            final profile = snapshot.data;
            if (profile == null) {
              return const Center(
                  child: Text('Este perfil ya no está disponible.'));
            }
            return ListView(padding: const EdgeInsets.all(20), children: [
              _ProfileGallery(photos: profile.photoUrls),
              const SizedBox(height: 18),
              Text('${profile.name}, ${profile.age}',
                  style: const TextStyle(
                      color: _ink, fontSize: 29, fontWeight: FontWeight.w800)),
              const SizedBox(height: 5),
              Row(children: [
                const Icon(Icons.location_on_outlined, size: 18, color: _coral),
                const SizedBox(width: 4),
                Text(profile.city,
                    style: const TextStyle(color: Colors.black54)),
              ]),
              if (profile.bio.isNotEmpty) ...[
                const SizedBox(height: 13),
                Text(profile.bio,
                    style: const TextStyle(fontSize: 16, height: 1.4)),
              ],
              if (profile.interests.isNotEmpty) ...[
                const SizedBox(height: 14),
                Wrap(
                  spacing: 7,
                  runSpacing: 5,
                  children: profile.interests
                      .map((value) => Chip(label: Text(value)))
                      .toList(),
                ),
              ],
              const SizedBox(height: 28),
              const Text('Publicaciones',
                  style: TextStyle(
                      color: _ink, fontSize: 22, fontWeight: FontWeight.w800)),
              const SizedBox(height: 14),
              StreamBuilder<List<CommunityPostData>>(
                stream: _posts,
                builder: (context, postSnapshot) {
                  if (postSnapshot.hasError) {
                    return const _EmptyPostsMessage(
                        message: 'No se pudieron cargar las publicaciones.');
                  }
                  if (!postSnapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (postSnapshot.data!.isEmpty) {
                    return const _EmptyPostsMessage(
                        message: 'Aún no hay publicaciones.');
                  }
                  return Column(
                    children: postSnapshot.data!
                        .map((post) => _ProfilePostPreview(post: post))
                        .toList(),
                  );
                },
              ),
            ]);
          },
        ),
      );
}

class _ProfilePostPreview extends StatelessWidget {
  const _ProfilePostPreview({required this.post});

  final CommunityPostData post;

  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.only(bottom: 12),
        color: Colors.white,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (post.caption.isNotEmpty)
              Text(post.caption,
                  style: const TextStyle(fontSize: 16, height: 1.4)),
            if (post.imageUrl != null) ...[
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Image.network(post.imageUrl!,
                    width: double.infinity,
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stackTrace) =>
                        const Icon(Icons.broken_image_outlined)),
              ),
            ],
          ]),
        ),
      );
}

class _PostComposerSheet extends StatefulWidget {
  const _PostComposerSheet({required this.profile});

  final DatingProfile profile;

  @override
  State<_PostComposerSheet> createState() => _PostComposerSheetState();
}

class _PostComposerSheetState extends State<_PostComposerSheet> {
  final _controller = TextEditingController();
  XFile? _image;
  Uint8List? _imageBytes;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_refresh);
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller.removeListener(_refresh);
    _controller.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1200,
        maxHeight: 1200,
        imageQuality: 72,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      if (bytes.length > 650 * 1024) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('La foto supera 650 KB. Elige una más pequeña.')));
        return;
      }
      setState(() {
        _image = picked;
        _imageBytes = bytes;
      });
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('No se pudo abrir la foto: $error')));
      }
    }
  }

  void _publish() {
    final caption = _controller.text.trim();
    if (caption.isEmpty) return;
    Navigator.of(context).pop((caption, _image));
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: SizedBox(
        height:
            ((media.size.height - media.viewInsets.bottom - media.padding.top) *
                    0.9)
                .clamp(0.0, 680.0),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Center(
              child: Container(
                width: 42,
                height: 5,
                decoration: BoxDecoration(
                    color: _ink.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(10)),
              ),
            ),
            const SizedBox(height: 16),
            Row(children: [
              const Expanded(
                child: Text('Crear publicación',
                    style:
                        TextStyle(fontSize: 23, fontWeight: FontWeight.bold)),
              ),
              IconButton(
                tooltip: 'Cerrar',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close_rounded),
              ),
            ]),
            const SizedBox(height: 14),
            Row(children: [
              CircleAvatar(
                radius: 23,
                backgroundColor: _lime,
                backgroundImage: widget.profile.photoUrls.isNotEmpty
                    ? NetworkImage(widget.profile.photoUrls.first)
                    : null,
                child: widget.profile.photoUrls.isEmpty
                    ? const Icon(Icons.person_outline)
                    : null,
              ),
              const SizedBox(width: 11),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(widget.profile.name,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                const Text('Comunidad de Parche',
                    style: TextStyle(color: Colors.black54, fontSize: 12)),
              ]),
            ]),
            const SizedBox(height: 20),
            Expanded(
              child: SingleChildScrollView(
                child: Column(children: [
                  TextField(
                    controller: _controller,
                    autofocus: true,
                    minLines: 4,
                    maxLines: 7,
                    maxLength: 500,
                    style: const TextStyle(fontSize: 19, height: 1.4),
                    decoration: const InputDecoration(
                      hintText: '¿Qué quieres compartir con la comunidad?',
                      border: InputBorder.none,
                    ),
                  ),
                  if (_imageBytes != null)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: Stack(children: [
                        Image.memory(_imageBytes!,
                            width: double.infinity,
                            height: 190,
                            fit: BoxFit.cover),
                        Positioned(
                          right: 8,
                          top: 8,
                          child: IconButton.filled(
                            tooltip: 'Quitar foto',
                            onPressed: () => setState(() {
                              _image = null;
                              _imageBytes = null;
                            }),
                            icon: const Icon(Icons.close),
                          ),
                        ),
                      ]),
                    ),
                ]),
              ),
            ),
            const Divider(),
            Row(children: [
              OutlinedButton.icon(
                onPressed: _pickImage,
                icon: const Icon(Icons.add_photo_alternate_outlined),
                label: Text(_image == null ? 'Añadir foto' : 'Cambiar foto'),
              ),
              const Spacer(),
              FilledButton.icon(
                onPressed: _controller.text.trim().isEmpty ? null : _publish,
                style: FilledButton.styleFrom(
                  backgroundColor: _ink,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                ),
                icon: const Icon(Icons.arrow_upward_rounded),
                label: const Text('Publicar'),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _CommentsSheet extends StatefulWidget {
  const _CommentsSheet({required this.postId});

  final String postId;

  @override
  State<_CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends State<_CommentsSheet> {
  final _controller = TextEditingController();
  late final Stream<List<Map<String, dynamic>>> _comments;
  final _authors = <String, Future<DatingProfile?>>{};
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _comments = AppRepository.instance.watchComments(widget.postId);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_sending) return;
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    setState(() => _sending = true);
    try {
      await AppRepository.instance.addComment(widget.postId, text);
      if (!mounted) return;
      _controller.clear();
      FocusScope.of(context).unfocus();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo enviar el comentario: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: SizedBox(
        height:
            ((media.size.height - media.viewInsets.bottom - media.padding.top) *
                    0.78)
                .clamp(0.0, 600.0),
        child: Column(children: [
          const SizedBox(height: 16),
          const Text('Comentarios',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Expanded(
            child: StreamBuilder<List<Map<String, dynamic>>>(
              stream: _comments,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const Center(
                      child: Text('No se pudieron cargar los comentarios.'));
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final items = snapshot.data!;
                if (items.isEmpty) {
                  return const Center(
                      child: Text('Sé la primera persona en comentar.'));
                }
                return ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final comment = items[index];
                    final authorUid = comment['authorUid'] as String? ?? '';
                    return FutureBuilder<DatingProfile?>(
                      future: _authors.putIfAbsent(authorUid,
                          () => AppRepository.instance.getProfile(authorUid)),
                      builder: (context, authorSnapshot) {
                        final author = authorSnapshot.data;
                        return ListTile(
                          leading: CircleAvatar(
                            backgroundImage:
                                author?.photoUrls.isNotEmpty == true
                                    ? NetworkImage(author!.photoUrls.first)
                                    : null,
                            child: author == null
                                ? const Icon(Icons.person_outline)
                                : null,
                          ),
                          title: Text(author?.name ?? 'Miembro de Parche',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Text(comment['text'] as String? ?? ''),
                          onTap: authorUid.isEmpty
                              ? null
                              : () => Navigator.push(
                                    context,
                                    MaterialPageRoute<void>(
                                      builder: (_) =>
                                          _PublicProfileScreen(uid: authorUid),
                                    ),
                                  ),
                        );
                      },
                    );
                  },
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    maxLength: 500,
                    maxLines: 1,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    decoration: InputDecoration(
                      hintText: 'Escribe un comentario',
                      counterText: '',
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  tooltip: 'Enviar comentario',
                  onPressed: _sending ? null : _send,
                  icon: _sending
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send_rounded),
                ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

class _ChatScreen extends StatefulWidget {
  const _ChatScreen({required this.conversation, required this.otherUid});
  final ConversationData conversation;
  final String otherUid;

  @override
  State<_ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<_ChatScreen> {
  final _controller = TextEditingController();
  final _repository = AppRepository.instance;
  late final Future<DatingProfile?> _otherProfile;
  late final Stream<List<ChatMessageData>> _messages;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _otherProfile = _repository.getProfile(widget.otherUid);
    _messages = _repository.watchMessages(widget.conversation.id);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await _repository.sendMessage(widget.conversation.id, text);
      _controller.clear();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('No se pudo enviar: $error')));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: _paper,
        appBar: AppBar(
          backgroundColor: _paper,
          title: FutureBuilder<DatingProfile?>(
            future: _otherProfile,
            builder: (context, snapshot) {
              final profile = snapshot.data;
              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => _PublicProfileScreen(uid: widget.otherUid),
                  ),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  CircleAvatar(
                    radius: 18,
                    backgroundColor: _lime,
                    backgroundImage: profile?.photoUrls.isNotEmpty == true
                        ? NetworkImage(profile!.photoUrls.first)
                        : null,
                    child: profile == null
                        ? const Icon(Icons.person_outline, size: 18)
                        : null,
                  ),
                  const SizedBox(width: 9),
                  Flexible(
                    child: Text(profile?.name ?? 'Chat',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: _ink, fontWeight: FontWeight.w800)),
                  ),
                ]),
              );
            },
          ),
          actions: [
            PopupMenuButton<String>(
              onSelected: (value) async {
                try {
                  if (value == 'block') {
                    await _repository.blockProfile(widget.otherUid);
                    if (context.mounted) Navigator.pop(context);
                  } else {
                    await _repository.reportContent(
                      targetType: 'profile',
                      targetId: widget.otherUid,
                      reason: 'Acoso',
                    );
                  }
                } catch (error) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                        content: Text('No se pudo completar: $error')));
                  }
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'report', child: Text('Reportar usuario')),
                PopupMenuItem(value: 'block', child: Text('Bloquear usuario')),
              ],
            ),
          ],
        ),
        body: Column(children: [
          Expanded(
              child: StreamBuilder<List<ChatMessageData>>(
            stream: _messages,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const Center(
                    child: Text('No se pudieron cargar los mensajes.'));
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              return ListView.builder(
                padding: const EdgeInsets.all(14),
                itemCount: snapshot.data!.length,
                itemBuilder: (context, index) {
                  final message = snapshot.data![index];
                  final mine = message.senderUid ==
                      FirebaseAuth.instance.currentUser?.uid;
                  return Align(
                    alignment:
                        mine ? Alignment.centerRight : Alignment.centerLeft,
                    child: Container(
                      constraints: BoxConstraints(
                        maxWidth: MediaQuery.sizeOf(context).width * 0.78,
                      ),
                      margin: const EdgeInsets.only(bottom: 9),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 15, vertical: 11),
                      decoration: BoxDecoration(
                        color: mine ? _lime : Colors.white,
                        borderRadius: BorderRadius.only(
                          topLeft: const Radius.circular(18),
                          topRight: const Radius.circular(18),
                          bottomLeft: Radius.circular(mine ? 18 : 4),
                          bottomRight: Radius.circular(mine ? 4 : 18),
                        ),
                      ),
                      child: Text(message.text,
                          style: const TextStyle(color: _ink, height: 1.35)),
                    ),
                  );
                },
              );
            },
          )),
          SafeArea(
              child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: Row(children: [
              Expanded(
                  child: TextField(
                controller: _controller,
                maxLength: 1000,
                maxLines: null,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _send(),
                decoration: InputDecoration(
                  hintText: 'Escribe un mensaje',
                  counterText: '',
                  filled: true,
                  fillColor: Colors.white,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(26),
                    borderSide: BorderSide.none,
                  ),
                ),
              )),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: _sending ? null : _send,
                icon: const Icon(Icons.send_rounded),
              ),
            ]),
          )),
        ]),
      );
}
