# Parche

**Parche** es una aplicación Flutter de conexiones, planes y comunidad para personas adultas en Colombia. Reúne descubrimiento de perfiles, publicaciones, coincidencias y conversaciones. El proyecto incluye plataformas Android, iOS y web.

> **Estado:** MVP en desarrollo; no está listo para producción.

## Funcionalidades

- Registro e inicio de sesión con correo/contraseña o Google mediante Firebase Authentication; verificación de correo y recuperación de contraseña.
- Onboarding de perfil con intereses, ciudad y fotos; la ubicación puede sugerir una ciudad con permiso del usuario.
- Descubrimiento de perfiles, me gusta, descartes, bloqueos y coincidencias mutuas.
- Comunidad con publicaciones, imágenes, reacciones y comentarios; chats de texto entre perfiles coincidentes.
- Reportes, notificaciones push, aceptación legal y solicitud de eliminación de cuenta.
- Pantallas demo heredadas en el código; el flujo autenticado utiliza datos reales de Firebase/Firestore.

## Arquitectura y tecnologías

| Capa | Tecnología | Uso |
| --- | --- | --- |
| Cliente | Flutter / Dart | Interfaz, navegación y estado local. |
| Identidad y datos | Firebase Authentication + Cloud Firestore | Cuentas, perfiles, interacciones, publicaciones y chats. Usa la base Firestore `parche`. |
| Eventos | Cloud Functions for Firebase (Node.js 22) + FCM | Notificaciones ante interacciones. |
| Imágenes | Supabase Storage + Edge Function | Carga y borrado de fotos; la función valida un ID token de Firebase. El bucket es público por URL. |
| Sitio legal | Firebase Hosting | Términos, privacidad y eliminación de cuenta. |

El cliente accede a Firestore mediante `lib/app_repository.dart`. Las reglas e índices están en `firestore.rules` y `firestore.indexes.json`. Las funciones de notificaciones están en `functions/`; la Edge Function de fotos está en `supabase/functions/profile-photos/`. `firebase.json` y `supabase/config.toml` contienen la configuración de despliegue.

## Instalación y ejecución

**Requisitos:** Flutter con Dart `>=3.3.0 <4.0.0`; Android Studio y Android SDK para Android; macOS y Xcode para iOS; proyectos propios de Firebase y Supabase.

```sh
flutter pub get
```

1. Configura Firebase Authentication (Correo/contraseña y Google), la base Firestore `parche` y las aplicaciones de cada plataforma. Genera tu configuración con FlutterFire CLI si vas a usar otro proyecto: `lib/firebase_options.dart` apunta a un proyecto concreto y solo contiene identificadores cliente. Coloca `android/app/google-services.json` y, para iOS, `ios/Runner/GoogleService-Info.plist` localmente. Despliega las reglas e índices de Firestore antes de probar los flujos reales.
2. Copia `supabase.env.json.example` a `supabase.env.json` y añade la URL y la clave **publishable** (o `anon` heredada) de Supabase. Nunca pongas allí `service_role`, secret keys o tokens personales.
3. Prepara el bucket `profile-photos` con `supabase/storage-setup.sql` y despliega la Edge Function `profile-photos`. Define `FIREBASE_PROJECT_ID` en su entorno. La credencial administrativa de Supabase debe permanecer solo en el servidor. `verify_jwt = false` en el gateway se compensa con la validación explícita del token Firebase en la función.

```sh
flutter run --dart-define-from-file=supabase.env.json
flutter run -d chrome --dart-define-from-file=supabase.env.json
```

Para compilar Android release, crea tu propio keystore y `android/key.properties` a partir de `android/key.properties.example`. Ambos son privados y se excluyen de Git.

```sh
flutter build appbundle --release --dart-define-from-file=supabase.env.json
```

## Estado real y pendientes

- La ruta principal autenticada usa Firestore. Las pantallas demo que permanecen en el código no representan datos persistentes de producción.
- La solicitud de eliminación se registra en Firestore, pero el repositorio no incluye un proceso automatizado que elimine cuenta, datos y archivos. Falta definir y verificar ese procedimiento.
- Términos y privacidad están marcados como borradores pendientes de revisión legal. La página de eliminación también indica que faltan plazos y proceso operativo.
- Las fotos se almacenan en un bucket público: cualquier persona con la URL puede acceder a ellas.
- La presencia del código no demuestra que las funciones, reglas o servicios estén desplegados. Cada instalación requiere configuración propia y pruebas de extremo a extremo.

## Verificación local

```sh
flutter analyze
flutter test
cd functions
npm ci
npm run check
```

## Seguridad antes de publicar el código

`.gitignore` excluye compilaciones, dependencias generadas, `.env`, JKS/keystores, propiedades de firma y credenciales locales. Las claves `apiKey` de `lib/firebase_options.dart` son identificadores públicos de cliente, **no** claves privadas; restringe su uso en Google Cloud y aplica reglas de Firestore adecuadas. Nunca subas credenciales de Firebase Admin, `service_role` de Supabase ni tokens personales.

Revisa los archivos preparados para commit y todo el historial Git. `.gitignore` no elimina secretos confirmados previamente; si aparecen en commits antiguos, retíralos del historial y rota las credenciales antes de hacer público el repositorio.

## Autor

[Kevin Maya](https://github.com/Kevinmaya97)
