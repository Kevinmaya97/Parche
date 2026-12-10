const {onDocumentCreated} = require('firebase-functions/v2/firestore');
const {logger} = require('firebase-functions');
const {initializeApp} = require('firebase-admin/app');
const {getFirestore} = require('firebase-admin/firestore');
const {getMessaging} = require('firebase-admin/messaging');

initializeApp();
const db = getFirestore('parche');
const region = 'southamerica-east1';

async function notify(uid, title, body, type, id, eventId) {
  if (!uid) return;
  const devices = await db.collection('push_tokens').doc(uid)
      .collection('devices').get();
  const docs = devices.docs.filter((doc) =>
    typeof doc.data().token === 'string' && doc.data().token.length > 0);
  if (docs.length === 0) return;

  for (let offset = 0; offset < docs.length; offset += 500) {
    const batch = docs.slice(offset, offset + 500);
    const response = await getMessaging().sendEachForMulticast({
      tokens: batch.map((doc) => doc.data().token),
      notification: {title, body},
      data: {type, id, eventId},
      android: {priority: 'high'},
    });
    await Promise.all(response.responses.map(async (result, index) => {
      if (result.success) return;
      const code = result.error?.code;
      if (code === 'messaging/registration-token-not-registered' ||
          code === 'messaging/invalid-registration-token') {
        await batch[index].ref.delete();
      } else {
        logger.warn('No se pudo enviar una notificación', {code, uid});
      }
    }));
  }
}

async function isBlocked(a, b) {
  const [left, right] = await Promise.all([
    db.doc(`profiles/${a}/blocks/${b}`).get(),
    db.doc(`profiles/${b}/blocks/${a}`).get(),
  ]);
  return left.exists || right.exists;
}

exports.onProfileLike = onDocumentCreated({
  document: 'profiles/{senderUid}/likes/{targetUid}', database: 'parche', region,
}, async (event) => {
  const {senderUid, targetUid} = event.params;
  if (senderUid === targetUid || await isBlocked(senderUid, targetUid)) return;
  await notify(targetUid, 'Nuevo me gusta',
      'A alguien le gustó tu perfil en Parche.', 'profile_like', senderUid,
      event.id);
});

exports.onPostLike = onDocumentCreated({
  document: 'posts/{postId}/likes/{senderUid}', database: 'parche', region,
}, async (event) => {
  const {postId, senderUid} = event.params;
  const post = await db.doc(`posts/${postId}`).get();
  const authorUid = post.data()?.authorUid;
  if (!authorUid || authorUid === senderUid ||
      await isBlocked(senderUid, authorUid)) return;
  await notify(authorUid, 'Me gusta en tu publicación',
      'A alguien le gustó tu publicación en Parche.', 'post_like', postId,
      event.id);
});

exports.onPostComment = onDocumentCreated({
  document: 'posts/{postId}/comments/{commentId}', database: 'parche', region,
}, async (event) => {
  const {postId} = event.params;
  const post = await db.doc(`posts/${postId}`).get();
  const authorUid = post.data()?.authorUid;
  const senderUid = event.data?.data()?.authorUid;
  if (!authorUid || !senderUid || authorUid === senderUid ||
      await isBlocked(senderUid, authorUid)) return;
  await notify(authorUid, 'Nuevo comentario',
      'Comentaron tu publicación en Parche.', 'comment', postId, event.id);
});

exports.onMatch = onDocumentCreated({
  document: 'conversations/{conversationId}', database: 'parche', region,
}, async (event) => {
  const participants = event.data?.data()?.participants;
  if (!Array.isArray(participants) || participants.length !== 2 ||
      await isBlocked(participants[0], participants[1])) return;
  await Promise.all(participants.map((uid) => notify(uid, '¡Nuevo match!',
      'Se gustaron mutuamente. Ya pueden conversar en Parche.',
      'match', event.params.conversationId, event.id)));
});

exports.onChatMessage = onDocumentCreated({
  document: 'conversations/{conversationId}/messages/{messageId}',
  database: 'parche', region,
}, async (event) => {
  const senderUid = event.data?.data()?.senderUid;
  const conversation = await db.doc(
      `conversations/${event.params.conversationId}`).get();
  const participants = conversation.data()?.participants;
  if (!senderUid || !Array.isArray(participants) ||
      participants.length !== 2 || !participants.includes(senderUid)) return;
  const otherUid = participants.find((uid) => uid !== senderUid);
  if (!otherUid || await isBlocked(senderUid, otherUid)) return;
  await notify(otherUid, 'Nuevo mensaje',
      'Tienes un mensaje nuevo en Parche.', 'message',
      event.params.conversationId, event.id);
});
