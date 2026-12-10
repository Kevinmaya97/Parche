import 'dart:convert';
import 'dart:typed_data';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:audioplayers/audioplayers.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide User;
import 'app_repository.dart';
import 'onboarding_screen.dart';
import 'real_home_screen.dart';
import 'launch_screen.dart';
import 'supabase_config.dart';
import 'legal_content.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ParcheApp());
}

const ink = Color(0xFF172144);
const muted = Color(0xFF87877E);
const paper = Color(0xFFF8F7F3);
const lime = Color(0xFFFFD34D);
const coral = Color(0xFFEF476F);

Widget _brokenPhoto() => Container(
      color: const Color(0xFFECEBE3),
      child: const Icon(Icons.broken_image_outlined, size: 52),
    );

String _authError(FirebaseAuthException error) {
  final code = error.code.replaceFirst('auth/', '');
  final message = error.message?.trim();
  final friendly = switch (code) {
    'email-already-in-use' => 'Ese correo ya tiene una cuenta. Inicia sesión.',
    'invalid-email' => 'El correo no tiene un formato válido.',
    'weak-password' => 'Usa una contraseña de al menos 6 caracteres.',
    'user-not-found' ||
    'wrong-password' ||
    'invalid-credential' =>
      'Correo o contraseña incorrectos.',
    'operation-not-allowed' ||
    'admin-restricted-operation' =>
      'El proveedor está desactivado. Activa Google o Correo/contraseña en Firebase Console > Authentication.',
    'configuration-not-found' =>
      'Firebase no tiene configurado el proveedor Google. En Firebase Console > Authentication, inicia la configuracion y activa Google; guarda un correo de asistencia.',
    'unauthorized-domain' =>
      'Dominio no autorizado. En Firebase Console > Authentication > Settings, agrega localhost a Dominios autorizados.',
    'popup-blocked' =>
      'Chrome bloqueó la ventana de Google. Permite las ventanas emergentes para este sitio.',
    'popup-closed-by-user' =>
      'Se cerró la ventana de Google antes de terminar.',
    'auth-domain-config-required' =>
      'Falta configurar el dominio de Firebase Authentication.',
    'network-request-failed' =>
      'Sin conexión con Firebase. Revisa internet e intenta otra vez.',
    'too-many-requests' =>
      'Demasiados intentos. Espera un momento y vuelve a probar.',
    _ => null,
  };
  if (friendly != null) return friendly;
  if (message != null && message.isNotEmpty && message != 'Error') {
    return '$message (código: $code)';
  }
  return 'Firebase no pudo completar el acceso (código: ${code.isEmpty ? 'desconocido' : code}).';
}

Future<void> _restoreLocalProfileForUser(User user) async {
  final preferences = await SharedPreferences.getInstance();
  final email = user.email?.trim().toLowerCase();
  if (email == null || email.isEmpty) return;

  final previousUids = preferences
      .getKeys()
      .where((key) => key.startsWith('profile_email_'))
      .where((key) => preferences.getString(key)?.trim().toLowerCase() == email)
      .map((key) => key.substring('profile_email_'.length))
      .where((uid) => uid != user.uid)
      .toSet();
  if (previousUids.length == 1) {
    final previousUid = previousUids.single;
    final asyncPreferences = SharedPreferencesAsync();
    const profileFields = [
      'profile_name',
      'profile_email',
      'profile_city',
      'profile_bio',
      'dating_age',
      'dating_gender',
      'dating_looking',
      'dating_interests',
      'dating_photos',
    ];
    for (final field in profileFields) {
      final targetKey = '${field}_${user.uid}';
      if (await asyncPreferences.getString(targetKey) == null) {
        final savedValue =
            await asyncPreferences.getString('${field}_$previousUid');
        if (savedValue != null) {
          await asyncPreferences.setString(targetKey, savedValue);
        }
      }
    }
    final completionKey = 'dating_profile_complete_${user.uid}';
    if (await asyncPreferences.getBool(completionKey) != true &&
        await asyncPreferences
                .getBool('dating_profile_complete_$previousUid') ==
            true) {
      await asyncPreferences.setBool(completionKey, true);
    }
  }

  final asyncPreferences = SharedPreferencesAsync();
  await asyncPreferences.setString('profile_uid', user.uid);
  await asyncPreferences.setString('profile_email_${user.uid}', email);
}

class ParcheApp extends StatelessWidget {
  const ParcheApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Parche',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          scaffoldBackgroundColor: paper,
          colorScheme: ColorScheme.fromSeed(seedColor: ink, surface: paper)
              .copyWith(primary: ink, secondary: lime),
          navigationBarTheme: const NavigationBarThemeData(
            backgroundColor: Color(0xFFFFFCF7),
            indicatorColor: lime,
          ),
          fontFamily: 'Roboto',
        ),
        home: const LaunchScreen(next: AuthGate()),
      );
}

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  String? _profileUid;
  Future<bool>? _profileCheck;
  Future<bool>? _legalCheck;

  Future<bool> _profileIsComplete(User user) async {
    await _restoreLocalProfileForUser(user);
    return await AppRepository.instance.getProfile(user.uid) != null;
  }

  Future<bool> _profileCheckFor(User user) {
    if (_profileUid != user.uid || _profileCheck == null) {
      _profileUid = user.uid;
      _profileCheck = _profileIsComplete(user);
    }
    return _profileCheck!;
  }

  void _refreshProfile() {
    setState(() => _profileCheck = null);
  }

  void _refreshLegal() {
    setState(() {
      _legalCheck = null;
      _profileCheck = null;
    });
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<User?>(
        stream: FirebaseAuth.instance.userChanges(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Scaffold(
                body: Center(child: CircularProgressIndicator()));
          }
          final user = snapshot.data;
          if (user == null) {
            _profileUid = null;
            _profileCheck = null;
            _legalCheck = null;
            return const WelcomeScreen();
          }
          if (_profileUid != user.uid) {
            _profileUid = user.uid;
            _profileCheck = null;
            _legalCheck = null;
          }
          final usesEmailPassword =
              user.providerData.any((info) => info.providerId == 'password');
          if (usesEmailPassword && !user.emailVerified) {
            return EmailVerificationScreen(user: user);
          }
          _legalCheck ??=
              AppRepository.instance.hasAcceptedCurrentLegal(user.uid);
          return FutureBuilder<bool>(
            future: _legalCheck,
            builder: (context, legalSnapshot) {
              if (!legalSnapshot.hasData && !legalSnapshot.hasError) {
                return const Scaffold(
                    body: Center(child: CircularProgressIndicator()));
              }
              if (legalSnapshot.hasError) {
                return Scaffold(
                    body: Center(
                        child: FilledButton(
                            onPressed: _refreshLegal,
                            child: const Text('Reintentar conexión'))));
              }
              if (legalSnapshot.data != true) {
                return LegalAcceptanceScreen(onAccepted: _refreshLegal);
              }
              return FutureBuilder<bool>(
                future: _profileCheckFor(user),
                builder: (context, profileSnapshot) {
                  if (profileSnapshot.connectionState ==
                      ConnectionState.waiting) {
                    return const Scaffold(
                        body: Center(child: CircularProgressIndicator()));
                  }
                  if (profileSnapshot.hasError) {
                    return Scaffold(
                      body: Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text(
                                  'No se pudo cargar tu perfil. Comprueba la conexión con Firestore.'),
                              const SizedBox(height: 12),
                              FilledButton(
                                onPressed: _refreshProfile,
                                child: const Text('Reintentar'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }
                  if (profileSnapshot.data == true) {
                    return const RealHomeScreen();
                  }
                  return OnboardingScreen(
                    isEditing: false,
                    onComplete: _refreshProfile,
                  );
                },
              );
            },
          );
        },
      );
}

class LegalAcceptanceScreen extends StatefulWidget {
  const LegalAcceptanceScreen({super.key, required this.onAccepted});
  final VoidCallback onAccepted;

  @override
  State<LegalAcceptanceScreen> createState() => _LegalAcceptanceScreenState();
}

class _LegalAcceptanceScreenState extends State<LegalAcceptanceScreen> {
  bool _accepted = false;
  bool _saving = false;
  String? _error;

  Future<void> _save() async {
    if (!_accepted || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await AppRepository.instance.acceptCurrentLegal();
      widget.onAccepted();
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'No se pudo guardar tu aceptación. Reintenta.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Antes de continuar'), actions: [
          TextButton(
              onPressed: () => FirebaseAuth.instance.signOut(),
              child: const Text('Salir')),
        ]),
        body: Center(
            child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(24),
              children: [
                const Icon(Icons.verified_user_outlined, size: 54),
                const SizedBox(height: 18),
                const Text('Tu seguridad y tus datos importan',
                    style:
                        TextStyle(fontSize: 25, fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                const Text(
                    'Lee los documentos antes de decidir. Puedes abrirlos completos aquí mismo.'),
                const SizedBox(height: 14),
                _legalLinks(context),
                CheckboxListTile(
                  value: _accepted,
                  onChanged: (value) =>
                      setState(() => _accepted = value ?? false),
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text(
                      'He leído y acepto los Términos de uso y la Política de tratamiento de datos.'),
                ),
                if (_error != null)
                  Text(_error!, style: const TextStyle(color: Colors.red)),
                const SizedBox(height: 12),
                FilledButton(
                    onPressed: _accepted && !_saving ? _save : null,
                    child:
                        Text(_saving ? 'Guardando…' : 'Aceptar y continuar')),
              ]),
        )),
      );
}

Widget _legalLinks(BuildContext context) => Wrap(spacing: 12, children: [
      TextButton(
          onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                  builder: (_) => const LegalDocumentScreen(
                      document: LegalDocument.terms))),
          child: const Text('Leer términos de uso')),
      TextButton(
          onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                  builder: (_) => const LegalDocumentScreen(
                      document: LegalDocument.privacy))),
          child: const Text('Leer política de datos')),
    ]);

class EmailVerificationScreen extends StatefulWidget {
  const EmailVerificationScreen({super.key, required this.user});

  final User user;

  @override
  State<EmailVerificationScreen> createState() =>
      _EmailVerificationScreenState();
}

class _EmailVerificationScreenState extends State<EmailVerificationScreen> {
  bool _working = false;

  Future<void> _checkVerification() async {
    setState(() => _working = true);
    try {
      await FirebaseAuth.instance.currentUser?.reload();
      final user = FirebaseAuth.instance.currentUser;
      if (user?.emailVerified == true) {
        if (mounted) {
          Navigator.of(context).pushAndRemoveUntil(
            MaterialPageRoute<void>(builder: (_) => const AuthGate()),
            (_) => false,
          );
        }
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'Aún no aparece verificado. Abre el enlace del correo y vuelve a intentarlo.'),
        ));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo revisar la verificación: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _resendLink() async {
    setState(() => _working = true);
    try {
      await FirebaseAuth.instance.currentUser?.sendEmailVerification();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Enlace enviado. Revisa también la carpeta de spam.'),
        ));
      }
    } on FirebaseAuthException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_authError(error))));
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Verifica tu correo'),
          actions: [
            TextButton(
              onPressed:
                  _working ? null : () async => FirebaseAuth.instance.signOut(),
              child: const Text('Salir'),
            ),
          ],
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.mark_email_unread_outlined,
                      size: 64, color: muted),
                  const SizedBox(height: 20),
                  const Text('Revisa tu correo',
                      style:
                          TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 10),
                  Text(
                    'Enviamos un enlace de verificación a ${widget.user.email ?? 'tu correo'}. Ábrelo y luego vuelve aquí.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: muted, height: 1.5),
                  ),
                  const SizedBox(height: 26),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _working ? null : _checkVerification,
                      child: const Text('Ya verifiqué mi correo'),
                    ),
                  ),
                  TextButton(
                    onPressed: _working ? null : _resendLink,
                    child: const Text('Reenviar enlace'),
                  ),
                  if (_working) const CircularProgressIndicator(),
                ],
              ),
            ),
          ),
        ),
      );
}

class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  bool _signingIn = false;
  String? _error;

  Future<void> _signInGoogle() async {
    setState(() {
      _signingIn = true;
      _error = null;
    });
    try {
      late final UserCredential credential;
      if (kIsWeb) {
        credential =
            await FirebaseAuth.instance.signInWithPopup(GoogleAuthProvider());
      } else {
        await GoogleSignIn.instance.initialize();
        final account = await GoogleSignIn.instance.authenticate();
        final googleAuth = account.authentication;
        credential = await FirebaseAuth.instance.signInWithCredential(
          GoogleAuthProvider.credential(idToken: googleAuth.idToken),
        );
      }
      final user = credential.user;
      if (user != null) {
        await _restoreLocalProfileForUser(user);
        final preferences = SharedPreferencesAsync();
        if (user.displayName?.isNotEmpty == true) {
          await preferences.setString(
              'profile_name_${user.uid}', user.displayName!);
        }
        if (user.email?.isNotEmpty == true) {
          await preferences.setString('profile_email_${user.uid}', user.email!);
        }
      }
    } on FirebaseAuthException catch (error) {
      _showError(_authError(error));
    } catch (_) {
      _showError(
          'No se pudo iniciar con Google. Revisa la configuración de Firebase.');
    } finally {
      if (mounted) setState(() => _signingIn = false);
    }
  }

  void _showError(String message) {
    if (mounted) setState(() => _error = message);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(26, 28, 26, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Container(
                      width: 36,
                      height: 36,
                      decoration: const BoxDecoration(
                          color: lime, shape: BoxShape.circle),
                      child: const Icon(Icons.favorite, size: 19)),
                  const SizedBox(width: 10),
                  const Text('parche',
                      style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -1.2)),
                ]),
                const Spacer(),
                const Text('Tu gente,\ntu parche.',
                    style: TextStyle(
                        fontSize: 54,
                        height: 1.0,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -2.8)),
                const SizedBox(height: 18),
                const Text(
                    'Conoce personas, comparte tu mundo y arma planes cerca de ti.',
                    style: TextStyle(color: muted, fontSize: 17, height: 1.45)),
                const SizedBox(height: 30),
                SizedBox(
                  width: double.infinity,
                  height: 56,
                  child: FilledButton.icon(
                    onPressed: _signingIn ? null : _signInGoogle,
                    icon: const Icon(Icons.g_mobiledata, size: 28),
                    label: Text(
                      _signingIn ? 'Conectando...' : 'Continuar con Google',
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: ink,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18)),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 54,
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const RegistrationScreen(
                          initialLoginMode: true,
                        ),
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: ink,
                      side: const BorderSide(color: Color(0xFFE3E1D8)),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18)),
                    ),
                    child: const Text('Iniciar sesi\u00f3n con correo',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w700)),
                  ),
                ),
                Center(
                  child: TextButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const RegistrationScreen(
                          initialLoginMode: false,
                        ),
                      ),
                    ),
                    child: const Text('Crear cuenta con correo'),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  _AuthErrorNotice(message: _error!),
                ],
                const SizedBox(height: 16),
                Center(child: _legalLinks(context)),
                const Text(
                    'La aceptación se solicitará expresamente antes de crear tu perfil.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: muted, fontSize: 11, height: 1.4)),
              ],
            ),
          ),
        ),
      );
}

class RegistrationScreen extends StatefulWidget {
  const RegistrationScreen({super.key, this.initialLoginMode = true});

  final bool initialLoginMode;

  @override
  State<RegistrationScreen> createState() => _RegistrationScreenState();
}

class _RegistrationScreenState extends State<RegistrationScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _saving = false;
  bool _loginMode = true;
  bool _acceptedLegal = false;
  String? _error;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _loginMode = widget.initialLoginMode;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _saveProfile() async {
    if (!_formKey.currentState!.validate()) return;
    if (!_loginMode && !_acceptedLegal) {
      setState(() => _error =
          'Debes aceptar los términos y la política de datos para crear tu cuenta.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
      _statusMessage = null;
    });
    try {
      final auth = FirebaseAuth.instance;
      final credential = _loginMode
          ? await auth.signInWithEmailAndPassword(
              email: _emailController.text.trim(),
              password: _passwordController.text,
            )
          : await auth.createUserWithEmailAndPassword(
              email: _emailController.text.trim(),
              password: _passwordController.text,
            );
      final user = credential.user!;
      if (!_loginMode) await AppRepository.instance.acceptCurrentLegal();
      await _restoreLocalProfileForUser(user);
      if (!_loginMode) {
        await user.updateDisplayName(_nameController.text.trim());
        try {
          await user.sendEmailVerification();
        } on FirebaseAuthException {
          // La pantalla de verificación permite reenviar el enlace.
        }
      }
      final preferences = SharedPreferencesAsync();
      await preferences.setString(
          'profile_email_${user.uid}', user.email ?? '');
      if (!_loginMode) {
        await preferences.setString(
            'profile_name_${user.uid}', _nameController.text.trim());
      }
      if (mounted) {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute<void>(builder: (_) => const AuthGate()),
          (_) => false,
        );
      }
    } on FirebaseAuthException catch (error) {
      if (mounted) {
        setState(() {
          if (error.code == 'email-already-in-use') {
            _loginMode = true;
            _error =
                'Ese correo ya tiene una cuenta. Inicia sesi\u00f3n o usa Olvidaste tu contrase\u00f1a.';
          } else {
            _error = _authError(error);
          }
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() =>
            _error = 'No se pudo completar el registro. Intenta de nuevo.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _sendPasswordReset() async {
    final email = _emailController.text.trim();
    if (!email.contains('@') || !email.contains('.')) {
      setState(() {
        _error =
            'Escribe tu correo para enviarte el enlace de recuperaci\u00f3n.';
        _statusMessage = null;
      });
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
      _statusMessage = null;
    });
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
      if (mounted) {
        setState(() => _statusMessage =
            'Enviamos un enlace a $email. Revisa tambi\u00e9n spam.');
      }
    } on FirebaseAuthException catch (error) {
      if (mounted) setState(() => _error = _authError(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String? _required(String? value, String field) =>
      value == null || value.trim().isEmpty ? 'Escribe $field' : null;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          backgroundColor: paper,
          title: Text(_loginMode ? 'Iniciar sesión' : 'Crear cuenta'),
        ),
        body: SafeArea(
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 14, 24, 28),
              children: [
                Text(
                    _loginMode
                        ? 'Qué bueno verte de nuevo.'
                        : 'Tu gente, tu parche.',
                    style: const TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -1)),
                const SizedBox(height: 8),
                Text(
                    _loginMode
                        ? 'Ingresa con tu correo y contraseña.'
                        : 'Crea tu acceso. Después completarás tu perfil con fotos, ciudad e intereses.',
                    style: const TextStyle(color: muted, height: 1.4)),
                const SizedBox(height: 24),
                if (!_loginMode)
                  TextFormField(
                    controller: _nameController,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                        labelText: 'Nombre',
                        prefixIcon: Icon(Icons.person_outline)),
                    validator: (value) => _required(value, 'tu nombre'),
                  ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _emailController,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                      labelText: 'Correo electrónico',
                      prefixIcon: Icon(Icons.mail_outline)),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Escribe tu correo';
                    }
                    if (!value.contains('@') || !value.contains('.')) {
                      return 'Escribe un correo válido';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _passwordController,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Contraseña',
                    prefixIcon: Icon(Icons.lock_outline),
                  ),
                  validator: (value) {
                    if (value == null || value.isEmpty) {
                      return 'Escribe tu contrase\u00f1a';
                    }
                    if (!_loginMode && value.length < 6) {
                      return 'Usa al menos 6 caracteres';
                    }
                    return null;
                  },
                ),
                if (_loginMode)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: _saving ? null : _sendPasswordReset,
                      child: const Text('Olvidaste tu contrase\u00f1a?'),
                    ),
                  ),
                if (!_loginMode) ...[
                  _legalLinks(context),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: _acceptedLegal,
                    onChanged: _saving
                        ? null
                        : (value) =>
                            setState(() => _acceptedLegal = value ?? false),
                    title: const Text(
                        'He leído y acepto los Términos de uso y la Política de tratamiento de datos.'),
                  ),
                ],
                const SizedBox(height: 20),
                SizedBox(
                  height: 54,
                  child: FilledButton(
                    onPressed: _saving ? null : _saveProfile,
                    style: FilledButton.styleFrom(
                        backgroundColor: ink, foregroundColor: Colors.white),
                    child: _saving
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : Text(
                            _loginMode
                                ? 'Iniciar sesión'
                                : 'Crear cuenta y enviar enlace',
                            style:
                                const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  _AuthErrorNotice(message: _error!),
                ],
                if (_statusMessage != null) ...[
                  const SizedBox(height: 10),
                  _AuthErrorNotice(message: _statusMessage!),
                ],
                TextButton(
                  onPressed: _saving
                      ? null
                      : () => setState(() {
                            _loginMode = !_loginMode;
                            _error = null;
                            _statusMessage = null;
                          }),
                  child: Text(_loginMode
                      ? '¿No tienes cuenta? Regístrate'
                      : '¿Ya tienes cuenta? Inicia sesión'),
                ),
              ],
            ),
          ),
        ),
      );
}

class _AuthErrorNotice extends StatelessWidget {
  const _AuthErrorNotice({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFFE9E8DF),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.info_outline, color: ink, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(color: ink, height: 1.35, fontSize: 14),
              ),
            ),
          ],
        ),
      );
}

class _ComposePostDialog extends StatefulWidget {
  const _ComposePostDialog({required this.imagePicker});

  final ImagePicker imagePicker;

  @override
  State<_ComposePostDialog> createState() => _ComposePostDialogState();
}

class _ComposePostDialogState extends State<_ComposePostDialog> {
  final _captionController = TextEditingController();
  XFile? _selectedImage;
  bool _pickingImage = false;
  String? _pickerError;

  @override
  void dispose() {
    _captionController.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    setState(() {
      _pickingImage = true;
      _pickerError = null;
    });
    try {
      final file = await widget.imagePicker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1200,
        maxHeight: 1200,
        imageQuality: 72,
      );
      if (!mounted) return;
      setState(() => _selectedImage = file ?? _selectedImage);
    } catch (_) {
      if (!mounted) return;
      setState(() =>
          _pickerError = 'No se pudo abrir la galer\u00eda. Intenta otra vez.');
    } finally {
      if (mounted) setState(() => _pickingImage = false);
    }
  }

  void _publish() {
    final caption = _captionController.text.trim();
    if (caption.isEmpty && _selectedImage == null) return;
    Navigator.of(context).pop((caption: caption, image: _selectedImage));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Comparte tu parche'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _captionController,
              maxLength: 240,
              maxLines: 4,
              decoration: const InputDecoration(
                hintText:
                    '\u00bfQu\u00e9 plan, lugar o momento quieres compartir?',
                helperText: 'El texto es opcional si agregas una foto.',
                border: OutlineInputBorder(),
              ),
            ),
            TextButton.icon(
              onPressed: _pickingImage ? null : _pickImage,
              icon: _pickingImage
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(_selectedImage == null
                      ? Icons.add_photo_alternate_outlined
                      : Icons.check_circle_outline),
              label: Text(_pickingImage
                  ? 'Abriendo galer\u00eda...'
                  : _selectedImage == null
                      ? 'Agregar una foto'
                      : 'Cambiar foto'),
            ),
            if (_pickerError != null)
              Align(
                alignment: Alignment.centerLeft,
                child: Text(_pickerError!,
                    style: const TextStyle(color: Colors.red)),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(onPressed: _publish, child: const Text('Publicar')),
        ],
      );
}

class CommunityPost {
  CommunityPost({
    required this.id,
    required this.author,
    required this.location,
    required this.caption,
    required this.icon,
    required this.color,
    required this.label,
    this.imageUrl,
    this.likes = 0,
    List<String>? comments,
  }) : comments = comments ?? [];

  final int id;
  final String author;
  final String location;
  final String caption;
  final IconData icon;
  final Color color;
  final String label;
  final String? imageUrl;
  int likes;
  final List<String> comments;
}

class ChatMessage {
  ChatMessage(this.text,
      {required this.isMine, this.audioPath, this.seen = false});

  final String text;
  final bool isMine;
  final String? audioPath;
  bool seen;
}

class ChatConversation {
  ChatConversation({
    required this.name,
    required this.city,
    required this.photo,
    required this.messages,
    this.isOnline = false,
  });

  final String name;
  final String city;
  final String photo;
  final List<ChatMessage> messages;
  bool isOnline;

  String get lastMessage =>
      messages.isEmpty ? 'Saluda y rompe el hielo' : messages.last.text;
}

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.conversation});

  final ChatConversation conversation;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _controller = TextEditingController();
  final _scrollController = ScrollController();
  final _recorder = AudioRecorder();
  final _player = AudioPlayer();
  bool _recording = false;

  void _showReadReceiptsPremium() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirmaciones de lectura'),
        content: const Text(
            'Ver cuándo leyeron tus mensajes será una opción Premium. La compra todavía no está habilitada en esta versión.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Entendido'))
        ],
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    _recorder.dispose();
    _player.dispose();
    super.dispose();
  }

  Future<void> _toggleRecording() async {
    try {
      if (_recording) {
        final path = await _recorder.stop();
        if (path != null && mounted) {
          setState(() {
            widget.conversation.messages.add(
              ChatMessage('Nota de voz', isMine: true, audioPath: path),
            );
            _recording = false;
          });
        }
      } else {
        if (!await _recorder.hasPermission()) {
          throw Exception('Permite el acceso al micrófono para grabar.');
        }
        final directory = await getTemporaryDirectory();
        final path =
            '${directory.path}/parche_${DateTime.now().millisecondsSinceEpoch}.m4a';
        await _recorder.start(const RecordConfig(encoder: AudioEncoder.aacLc),
            path: path);
        if (mounted) setState(() => _recording = true);
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo grabar el audio: $error')),
      );
    }
  }

  void _sendMessage() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    setState(() => widget.conversation.messages
        .add(ChatMessage(text, isMine: true, seen: true)));
    _controller.clear();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          backgroundColor: paper,
          titleSpacing: 0,
          title: Row(children: [
            CircleAvatar(
              backgroundImage: NetworkImage(widget.conversation.photo),
              onBackgroundImageError: (_, __) {},
              child: const Icon(Icons.person, color: Colors.white),
            ),
            const SizedBox(width: 10),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(widget.conversation.name,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w800)),
              Text(
                  widget.conversation.isOnline
                      ? 'En línea'
                      : widget.conversation.city,
                  style: const TextStyle(fontSize: 11, color: muted)),
            ]),
          ]),
          actions: [
            IconButton(
                tooltip: 'Vistos · Premium',
                onPressed: _showReadReceiptsPremium,
                icon: const Icon(Icons.done_all))
          ],
        ),
        body: Column(children: [
          Expanded(
            child: ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
              itemCount: widget.conversation.messages.length,
              itemBuilder: (context, index) {
                final message = widget.conversation.messages[index];
                return Align(
                  alignment: message.isMine
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  child: Container(
                    constraints: BoxConstraints(
                        maxWidth: MediaQuery.sizeOf(context).width * .76),
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 15, vertical: 11),
                    decoration: BoxDecoration(
                      color: message.isMine ? ink : Colors.white,
                      borderRadius: BorderRadius.only(
                        topLeft: const Radius.circular(18),
                        topRight: const Radius.circular(18),
                        bottomLeft: Radius.circular(message.isMine ? 18 : 5),
                        bottomRight: Radius.circular(message.isMine ? 5 : 18),
                      ),
                    ),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      message.audioPath == null
                          ? Text(message.text,
                              style: TextStyle(
                                  color: message.isMine ? Colors.white : ink,
                                  height: 1.35))
                          : IconButton(
                              tooltip: 'Reproducir nota de voz',
                              onPressed: () => _player
                                  .play(DeviceFileSource(message.audioPath!)),
                              icon: Icon(Icons.play_circle_fill,
                                  size: 36,
                                  color: message.isMine ? Colors.white : ink)),
                      if (message.isMine && message.seen)
                        const Text('Visto · Premium',
                            style:
                                TextStyle(color: Colors.white70, fontSize: 10)),
                    ]),
                  ),
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              child: Row(children: [
                IconButton(
                    onPressed: _toggleRecording,
                    icon: Icon(_recording ? Icons.stop_circle : Icons.mic,
                        color: _recording ? coral : muted)),
                Expanded(
                  child: TextField(
                    controller: _controller,
                    textCapitalization: TextCapitalization.sentences,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _sendMessage(),
                    decoration: InputDecoration(
                      hintText: _recording
                          ? 'Grabando nota de voz…'
                          : 'Escribe un mensaje...',
                      filled: true,
                      fillColor: Colors.white,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 12),
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Material(
                  color: lime,
                  shape: const CircleBorder(),
                  child: IconButton(
                      onPressed: _sendMessage,
                      icon: const Icon(Icons.send_rounded, color: ink)),
                ),
              ]),
            ),
          ),
        ]),
      );
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int tab = 0;
  int profile = 0;
  int _nextPostId = 2;
  String _displayName = 'Tu nombre';
  String _email = '';
  String _age = '';
  String _gender = '';
  String _lookingFor = '';
  List<String> _interests = [];
  List<String> _profilePhotos = [];
  final _notifications = <String>[
    '¡Bienvenido a Parche! Completa tu perfil para conectar con más gente.'
  ];
  final _imagePicker = ImagePicker();
  String _city = 'Bogotá';
  String _bio = 'Cuéntale a tu próximo parche un poco de ti.';
  final likedPosts = <int>{};
  final _posts = <CommunityPost>[
    CommunityPost(
      id: 0,
      author: 'Juan Pablo',
      location: 'Bogotá · hace 18 min',
      caption:
          'Encontré el mejor atardecer de Bogotá 🌇 ¿Quién se apunta a volver este finde?',
      icon: Icons.wb_sunny_rounded,
      color: const Color(0xFFD9A177),
      label: 'PLAN DE FINDE',
      likes: 24,
      comments: ['¡Me apunto!', '¿En qué lugar fue?'],
    ),
    CommunityPost(
      id: 1,
      author: 'Laura M.',
      location: 'Medellín · hace 1 h',
      caption: 'Domingo de cafecito, libro y cero afán ☕️📚',
      icon: Icons.local_cafe_rounded,
      color: const Color(0xFFB7C9A5),
      label: 'MOMENTOS',
      likes: 16,
      comments: ['Ese sí es un buen plan ☕'],
    ),
  ];
  final _conversations = <ChatConversation>[
    ChatConversation(
      name: 'Sofi',
      city: 'Medellín',
      photo:
          'https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=160&auto=format&fit=crop&q=80',
      isOnline: true,
      messages: [
        ChatMessage('¡Hola! Vi que también te gusta la montaña 🏔️',
            isMine: false),
        ChatMessage('¡Sí! ¿Has ido a Guatapé?', isMine: true),
        ChatMessage('Justo estaba pensando en ir este finde 😊', isMine: false),
      ],
    ),
    ChatConversation(
      name: 'Andrés',
      city: 'Bogotá',
      photo:
          'https://images.unsplash.com/photo-1500648767791-00dcc994a43e?w=160&auto=format&fit=crop&q=80',
      messages: [
        ChatMessage('¿Cuál es tu lugar favorito para tomar café?',
            isMine: false),
        ChatMessage('Hay uno buenísimo en Chapinero, te paso el dato ☕',
            isMine: true),
      ],
    ),
    ChatConversation(
      name: 'Mariana',
      city: 'Cartagena',
      photo:
          'https://images.unsplash.com/photo-1524504388940-b1c1722653e1?w=160&auto=format&fit=crop&q=80',
      messages: [
        ChatMessage('Ese atardecer en tu post está increíble 🌅',
            isMine: false),
      ],
    ),
  ];
  final names = ['Valentina', 'Sebastián', 'Mariana'];
  final cities = ['Medellín', 'Bogotá', 'Cartagena'];
  final photos = [
    'https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=900&auto=format&fit=crop&q=85',
    'https://images.unsplash.com/photo-1500648767791-00dcc994a43e?w=900&auto=format&fit=crop&q=85',
    'https://images.unsplash.com/photo-1524504388940-b1c1722653e1?w=900&auto=format&fit=crop&q=85',
  ];

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    final preferences = SharedPreferencesAsync();
    final user = FirebaseAuth.instance.currentUser;
    final uid = user?.uid;
    final name = uid == null
        ? await preferences.getString('profile_name')
        : await preferences.getString('profile_name_$uid');
    final city = uid == null
        ? await preferences.getString('profile_city')
        : await preferences.getString('profile_city_$uid');
    final bio = uid == null
        ? await preferences.getString('profile_bio')
        : await preferences.getString('profile_bio_$uid');
    final age =
        uid == null ? null : await preferences.getString('dating_age_$uid');
    final gender =
        uid == null ? null : await preferences.getString('dating_gender_$uid');
    final looking =
        uid == null ? null : await preferences.getString('dating_looking_$uid');
    final photoJson =
        uid == null ? null : await preferences.getString('dating_photos_$uid');
    final interestsJson = uid == null
        ? null
        : await preferences.getString('dating_interests_$uid');
    var profilePhotos = <String>[];
    var profileInterests = <String>[];
    try {
      if (photoJson != null) {
        profilePhotos = (jsonDecode(photoJson) as List<dynamic>).cast<String>();
      }
      if (interestsJson != null) {
        profileInterests =
            (jsonDecode(interestsJson) as List<dynamic>).cast<String>();
      }
    } catch (_) {
      // Ignore incomplete profile data saved by an earlier app version.
    }
    if (!mounted) return;
    setState(() {
      _displayName = name ?? user?.displayName ?? _displayName;
      _email = user?.email ?? '';
      _city = city ?? _city;
      _bio = bio ?? _bio;
      _age = age ?? '';
      _gender = gender ?? '';
      _lookingFor = looking ?? '';
      _interests = profileInterests;
      _profilePhotos = profilePhotos;
    });
  }

  void nextProfile() => setState(() => profile = (profile + 1) % names.length);

  void _addNotification(String text) =>
      setState(() => _notifications.insert(0, text));

  Future<void> _showNotifications() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: 360,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text('Notificaciones',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
              const SizedBox(height: 10),
              ..._notifications.map((item) => ListTile(
                    leading: const CircleAvatar(
                        backgroundColor: lime,
                        child: Icon(Icons.notifications_active_outlined,
                            color: ink)),
                    title: Text(item),
                    subtitle: const Text('Ahora'),
                  )),
            ],
          ),
        ),
      ),
    );
  }

  Future<String> _uploadCommunityPhoto(Uint8List bytes) async {
    final user = FirebaseAuth.instance.currentUser;
    if (!supabaseConfigured || user == null) {
      throw Exception('Inicia sesión y configura Supabase para guardar fotos.');
    }
    final response = await Supabase.instance.client.functions.invoke(
      'profile-photos',
      headers: {'Authorization': 'Bearer ${await user.getIdToken(true)}'},
      body: {
        'action': 'upload',
        'content_type': 'image/jpeg',
        'image_base64': base64Encode(bytes)
      },
    );
    if (response.status < 200 ||
        response.status >= 300 ||
        response.data is! Map ||
        response.data['url'] is! String) {
      throw Exception('Supabase no pudo guardar la foto de la publicación.');
    }
    return response.data['url'] as String;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
            child: Column(children: [
          Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
              child: Row(children: [
                const Text('parche',
                    style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -1.2)),
                const SizedBox(width: 8),
                Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                        color: const Color(0xFFECEBE3),
                        borderRadius: BorderRadius.circular(20)),
                    child: const Row(children: [
                      Icon(Icons.location_on, size: 13),
                      SizedBox(width: 3),
                      Text('Colombia',
                          style: TextStyle(
                              fontSize: 11, fontWeight: FontWeight.w700))
                    ])),
                const Spacer(),
                IconButton(
                    tooltip: 'Notificaciones',
                    onPressed: _showNotifications,
                    icon: Stack(clipBehavior: Clip.none, children: [
                      const Icon(Icons.notifications_none_rounded),
                      if (_notifications.isNotEmpty)
                        Positioned(
                            right: -3,
                            top: -3,
                            child: Container(
                                width: 9,
                                height: 9,
                                decoration: const BoxDecoration(
                                    color: coral, shape: BoxShape.circle))),
                    ])),
              ])),
          Expanded(
              child: IndexedStack(index: tab, children: [
            _discover(),
            _feed(),
            _likes(),
            _messages(),
            _profile(),
          ])),
        ])),
        bottomNavigationBar: NavigationBar(
          selectedIndex: tab,
          onDestinationSelected: (v) => setState(() => tab = v),
          backgroundColor: paper,
          indicatorColor: lime,
          destinations: const [
            NavigationDestination(
                icon: Icon(Icons.explore_outlined),
                selectedIcon: Icon(Icons.explore),
                label: 'Descubre'),
            NavigationDestination(
                icon: Icon(Icons.dynamic_feed_outlined),
                selectedIcon: Icon(Icons.dynamic_feed),
                label: 'Feed'),
            NavigationDestination(
                icon: Icon(Icons.favorite_border),
                selectedIcon: Icon(Icons.favorite),
                label: 'Likes'),
            NavigationDestination(
                icon: Icon(Icons.chat_bubble_outline),
                selectedIcon: Icon(Icons.chat_bubble),
                label: 'Mensajes'),
            NavigationDestination(
                icon: Icon(Icons.person_outline),
                selectedIcon: Icon(Icons.person),
                label: 'Perfil'),
          ],
        ),
      );

  Widget _discover() => Padding(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Gente que vibra\ncomo tú.',
              style: TextStyle(
                  fontSize: 28,
                  height: 1.05,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -1.1)),
          const SizedBox(height: 14),
          Expanded(
              child: GestureDetector(
            onHorizontalDragEnd: (d) {
              if ((d.primaryVelocity ?? 0).abs() > 100) nextProfile();
            },
            child: ClipRRect(
                borderRadius: BorderRadius.circular(28),
                child: Stack(fit: StackFit.expand, children: [
                  Image.network(photos[profile],
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Container(
                          color: const Color(0xFFE8B7A5),
                          child: const Icon(Icons.person,
                              size: 120, color: Colors.white))),
                  const DecoratedBox(
                      decoration: BoxDecoration(
                          gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                        Colors.transparent,
                        Colors.transparent,
                        Color(0xCC000000)
                      ],
                              stops: [
                        0,
                        .45,
                        1
                      ]))),
                  Positioned(
                      top: 14,
                      left: 14,
                      child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                              color: lime,
                              borderRadius: BorderRadius.circular(20)),
                          child: const Text('✦  EN TU ZONA',
                              style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: .6)))),
                  Positioned(
                      left: 20,
                      right: 20,
                      bottom: 20,
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Expanded(
                                      child: Text(
                                          '${names[profile]}, ${profile == 1 ? 29 : 26}',
                                          style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 30,
                                              fontWeight: FontWeight.w900,
                                              letterSpacing: -.8))),
                                  const Icon(Icons.verified,
                                      color: lime, size: 23)
                                ]),
                            const SizedBox(height: 4),
                            Row(children: [
                              const Icon(Icons.location_on,
                                  color: Colors.white70, size: 16),
                              const SizedBox(width: 3),
                              Text(cities[profile],
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w600)),
                              const SizedBox(width: 12),
                              const Icon(Icons.circle, color: lime, size: 8),
                              const SizedBox(width: 5),
                              const Text('A 3 km',
                                  style: TextStyle(
                                      color: Colors.white70, fontSize: 12))
                            ]),
                            const SizedBox(height: 11),
                            const Text(
                                'Amante del café de especialidad, los viajes y los planes espontáneos ☕️✈️',
                                style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 13,
                                    height: 1.35)),
                            const SizedBox(height: 13),
                            Wrap(
                                spacing: 7,
                                children: ['Salsa', 'Brunch', 'Montaña']
                                    .map((x) => Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 11, vertical: 6),
                                        decoration: BoxDecoration(
                                            color: Colors.white24,
                                            borderRadius:
                                                BorderRadius.circular(20)),
                                        child: Text(x,
                                            style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600))))
                                    .toList()),
                          ])),
                ])),
          )),
          const SizedBox(height: 12),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            _action(Icons.close, Colors.white, coral, nextProfile),
            const SizedBox(width: 24),
            _action(Icons.favorite, ink, lime, nextProfile, large: true),
            const SizedBox(width: 24),
            _action(Icons.chat_bubble_outline, Colors.white,
                const Color(0xFF6E82E8), nextProfile),
          ]),
        ]),
      );

  Widget _action(IconData icon, Color fg, Color bg, VoidCallback onTap,
          {bool large = false}) =>
      Material(
          color: bg,
          shape: const CircleBorder(),
          child: InkWell(
              onTap: onTap,
              customBorder: const CircleBorder(),
              child: SizedBox(
                  width: large ? 58 : 48,
                  height: large ? 58 : 48,
                  child: Icon(icon, color: fg, size: large ? 27 : 22))));

  Future<void> _composePost() async {
    final draft = await showDialog<({String caption, XFile? image})>(
      context: context,
      builder: (_) => _ComposePostDialog(imagePicker: _imagePicker),
    );
    if (draft == null ||
        (draft.caption.isEmpty && draft.image == null) ||
        !mounted) {
      return;
    }
    String? imageUrl;
    if (draft.image != null) {
      try {
        final bytes = await draft.image!.readAsBytes();
        imageUrl = await _uploadCommunityPhoto(bytes);
      } catch (error) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('No se pudo agregar la foto: $error')));
        return;
      }
    }
    setState(() => _posts.insert(
          0,
          CommunityPost(
            id: _nextPostId++,
            author: _displayName == 'Tu nombre' ? 'T\u00fa' : _displayName,
            location: '$_city Â· ahora',
            caption: draft.caption,
            imageUrl: imageUrl,
            likes: 0,
            comments: [],
            icon: Icons.celebration_rounded,
            color: const Color(0xFFB5A9D6),
            label: 'TU PARCHE',
          ),
        ));
    _addNotification(
        'Tu publicaci\u00f3n qued\u00f3 lista para compartir con la comunidad.');
  }

  Future<void> _showComments(CommunityPost post) async {
    final controller = TextEditingController();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.fromLTRB(
            20, 8, 20, MediaQuery.viewInsetsOf(sheetContext).bottom + 20),
        child: StatefulBuilder(builder: (context, refreshSheet) {
          void addComment() {
            final text = controller.text.trim();
            if (text.isEmpty) return;
            setState(() => post.comments.add(text));
            _addNotification('Comentaste en la publicación de ${post.author}.');
            controller.clear();
            refreshSheet(() {});
          }

          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Comentarios (${post.comments.length})',
                  style: const TextStyle(
                      fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              if (post.comments.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text('Sé la primera persona en comentar.',
                      style: TextStyle(color: muted)),
                )
              else
                ...post.comments.map((comment) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const CircleAvatar(
                          backgroundColor: lime,
                          child: Icon(Icons.person, color: ink, size: 18)),
                      title: Text(comment),
                      subtitle: const Text('Ahora'),
                    )),
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: controller,
                    textInputAction: TextInputAction.send,
                    decoration: const InputDecoration(
                        hintText: 'Escribe un comentario'),
                    onSubmitted: (_) => addComment(),
                  ),
                ),
                IconButton(
                    onPressed: addComment,
                    icon: const Icon(Icons.send_rounded)),
              ]),
            ],
          );
        }),
      ),
    );
    controller.dispose();
  }

  Widget _feed() => ListView(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 16),
        children: [
          const Text('El parche de hoy',
              style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -1)),
          const SizedBox(height: 4),
          const Text('Historias, planes y buena energía.',
              style: TextStyle(color: muted)),
          const SizedBox(height: 18),
          InkWell(
            onTap: _composePost,
            borderRadius: BorderRadius.circular(20),
            child: Container(
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(
                  color: Colors.white, borderRadius: BorderRadius.circular(20)),
              child: Row(children: [
                const CircleAvatar(
                    backgroundColor: lime,
                    child: Icon(Icons.person, color: ink)),
                const SizedBox(width: 12),
                const Expanded(
                    child: Text('¿Qué plan tienes en mente?',
                        style: TextStyle(color: muted))),
                IconButton(
                    onPressed: _composePost,
                    icon: const Icon(Icons.add_circle, color: ink)),
              ]),
            ),
          ),
          const SizedBox(height: 14),
          ..._posts.map(_post),
        ],
      );

  Widget _post(CommunityPost post) => Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
            color: Colors.white, borderRadius: BorderRadius.circular(22)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              CircleAvatar(
                  backgroundColor: post.color,
                  child: const Icon(Icons.person, color: Colors.white)),
              const SizedBox(width: 10),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text(post.author,
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                    Text(post.location,
                        style: const TextStyle(color: muted, fontSize: 11)),
                  ])),
              const Icon(Icons.more_horiz, color: muted),
            ]),
            if (post.caption.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(post.caption,
                  style: const TextStyle(fontSize: 14, height: 1.4)),
              const SizedBox(height: 12),
            ] else if (post.imageUrl != null) ...[
              const SizedBox(height: 4),
            ],
            if (post.imageUrl != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Image.network(post.imageUrl!,
                    height: 210,
                    width: double.infinity,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const SizedBox(
                        height: 80,
                        child:
                            Center(child: Icon(Icons.broken_image_outlined)))),
              )
            else
              Container(
                height: 150,
                width: double.infinity,
                decoration: BoxDecoration(
                    color: post.color.withValues(alpha: .35),
                    borderRadius: BorderRadius.circular(16)),
                child: Stack(children: [
                  Center(
                      child: Icon(post.icon,
                          size: 64, color: Colors.white.withValues(alpha: .9))),
                  Positioned(
                      left: 12,
                      top: 12,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 6),
                        decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14)),
                        child: Text(post.label,
                            style: const TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w900,
                                letterSpacing: .4)),
                      )),
                ]),
              ),
            const SizedBox(height: 8),
            Row(children: [
              IconButton(
                onPressed: () => setState(() {
                  if (likedPosts.contains(post.id)) {
                    likedPosts.remove(post.id);
                    post.likes--;
                  } else {
                    likedPosts.add(post.id);
                    post.likes++;
                    _addNotification(
                        'Te gustó la publicación de ${post.author}.');
                  }
                }),
                icon: Icon(
                    likedPosts.contains(post.id)
                        ? Icons.favorite
                        : Icons.favorite_border,
                    color: likedPosts.contains(post.id) ? coral : ink),
              ),
              Text('${post.likes}', style: const TextStyle(fontSize: 12)),
              const SizedBox(width: 14),
              IconButton(
                onPressed: () => _showComments(post),
                icon: const Icon(Icons.chat_bubble_outline, size: 20),
              ),
              Text('${post.comments.length}',
                  style: const TextStyle(fontSize: 12)),
              const Spacer(),
              const Icon(Icons.bookmark_border, size: 20),
            ]),
          ],
        ),
      );
  Future<void> _openConversation(ChatConversation conversation) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => ChatScreen(conversation: conversation),
      ),
    );
    if (mounted) setState(() {});
  }

  Widget _messages() => ListView(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 20),
        children: [
          const Text('Mensajes',
              style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -1)),
          const SizedBox(height: 4),
          const Text('Sigue la conversación y arma el próximo plan.',
              style: TextStyle(color: muted)),
          const SizedBox(height: 22),
          const Text('Tu gente',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          SizedBox(
            height: 88,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _conversations.length,
              separatorBuilder: (_, __) => const SizedBox(width: 16),
              itemBuilder: (context, index) {
                final conversation = _conversations[index];
                return InkWell(
                  onTap: () => _openConversation(conversation),
                  borderRadius: BorderRadius.circular(18),
                  child: SizedBox(
                    width: 62,
                    child: Column(children: [
                      Stack(children: [
                        CircleAvatar(
                          radius: 27,
                          backgroundColor: const Color(0xFFE7E4DB),
                          backgroundImage: NetworkImage(conversation.photo),
                          onBackgroundImageError: (_, __) {},
                          child: const Icon(Icons.person, color: Colors.white),
                        ),
                        if (conversation.isOnline)
                          Positioned(
                            right: 0,
                            bottom: 0,
                            child: Container(
                              width: 13,
                              height: 13,
                              decoration: BoxDecoration(
                                color: const Color(0xFF55B77A),
                                shape: BoxShape.circle,
                                border: Border.all(color: paper, width: 2),
                              ),
                            ),
                          ),
                      ]),
                      const SizedBox(height: 6),
                      Text(conversation.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 11, fontWeight: FontWeight.w600)),
                    ]),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 20),
          const Text('Conversaciones',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          ..._conversations.map((conversation) => Material(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                child: InkWell(
                  onTap: () => _openConversation(conversation),
                  borderRadius: BorderRadius.circular(18),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 13, vertical: 12),
                    child: Row(children: [
                      CircleAvatar(
                        radius: 27,
                        backgroundColor: const Color(0xFFE7E4DB),
                        backgroundImage: NetworkImage(conversation.photo),
                        onBackgroundImageError: (_, __) {},
                        child: const Icon(Icons.person, color: Colors.white),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                          child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(conversation.name,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w800)),
                          const SizedBox(height: 4),
                          Text(conversation.lastMessage,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style:
                                  const TextStyle(color: muted, fontSize: 12)),
                        ],
                      )),
                      const Icon(Icons.chevron_right, color: muted),
                    ]),
                  ),
                ),
              )),
        ],
      );

  Widget _likes() => Center(
      child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
                width: 76,
                height: 76,
                decoration:
                    const BoxDecoration(color: lime, shape: BoxShape.circle),
                child: const Icon(Icons.favorite, size: 34)),
            const SizedBox(height: 18),
            const Text('Tus conexiones empiezan aquí',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 23, fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            const Text(
                'Cuando haya química, encontrarás tus matches y conversaciones en este espacio.',
                textAlign: TextAlign.center,
                style: TextStyle(color: muted, height: 1.45)),
            const SizedBox(height: 20),
            FilledButton(
                onPressed: () => setState(() => tab = 0),
                style: FilledButton.styleFrom(
                    backgroundColor: ink, foregroundColor: Colors.white),
                child: const Text('Explorar personas'))
          ])));

  Future<void> _editProfile() async {
    if (FirebaseAuth.instance.currentUser == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Inicia sesión para guardar un perfil personal.')),
      );
      return;
    }
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => const OnboardingScreen(isEditing: true),
      ),
    );
    if (saved == true && mounted) await _loadProfile();
  }

  Future<void> _signOut() async {
    await FirebaseAuth.instance.signOut();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const AuthGate()),
      (_) => false,
    );
  }

  Widget _profile() {
    final photoWidth = MediaQuery.sizeOf(context).width - 48;
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: _profilePhotos.isEmpty
                ? const SizedBox(
                    height: 250,
                    child: Center(
                      child: CircleAvatar(
                        radius: 52,
                        backgroundColor: lime,
                        child: Icon(Icons.person, size: 54, color: ink),
                      ),
                    ),
                  )
                : AspectRatio(
                    aspectRatio: .82,
                    child: PageView.builder(
                      itemCount: _profilePhotos.length,
                      itemBuilder: (context, index) => ClipRRect(
                        borderRadius: BorderRadius.circular(24),
                        child: _profilePhotos[index].startsWith('http')
                            ? Image.network(_profilePhotos[index],
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => _brokenPhoto())
                            : Image.memory(
                                base64Decode(_profilePhotos[index]),
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => _brokenPhoto(),
                              ),
                      ),
                    ),
                  ),
          ),
        ),
        if (_profilePhotos.length > 1) ...[
          const SizedBox(height: 10),
          Center(
            child: Text('${_profilePhotos.length} fotos en tu perfil',
                style: const TextStyle(color: muted, fontSize: 12)),
          ),
        ],
        const SizedBox(height: 18),
        Center(
          child: Text(
            _age.isEmpty ? _displayName : '$_displayName, $_age',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900),
          ),
        ),
        const SizedBox(height: 7),
        Center(
          child:
              Text(_city, style: const TextStyle(color: muted, fontSize: 15)),
        ),
        if (_gender.isNotEmpty || _lookingFor.isNotEmpty) ...[
          const SizedBox(height: 11),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              if (_gender.isNotEmpty) _profileTag(_gender),
              if (_lookingFor.isNotEmpty) _profileTag('Conoce a: $_lookingFor'),
            ],
          ),
        ],
        if (_email.isNotEmpty) ...[
          const SizedBox(height: 7),
          Center(
              child: Text(_email,
                  style: const TextStyle(color: muted, fontSize: 12))),
        ],
        const SizedBox(height: 18),
        Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: photoWidth.clamp(260, 520)),
            child: Text(
              _bio.isEmpty
                  ? 'Cuéntale a tu próximo parche un poco de ti.'
                  : _bio,
              textAlign: TextAlign.center,
              style: const TextStyle(color: muted, height: 1.45, fontSize: 15),
            ),
          ),
        ),
        if (_interests.isNotEmpty) ...[
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 7,
            runSpacing: 4,
            children: _interests.map(_profileTag).toList(),
          ),
        ],
        const SizedBox(height: 20),
        Center(
          child: FilledButton.icon(
            onPressed: _editProfile,
            icon: const Icon(Icons.edit_outlined),
            label: const Text('Editar perfil'),
            style: FilledButton.styleFrom(
              backgroundColor: ink,
              foregroundColor: Colors.white,
            ),
          ),
        ),
        const SizedBox(height: 6),
        Center(
          child: TextButton.icon(
            onPressed: _signOut,
            icon: const Icon(Icons.logout),
            label: const Text('Cerrar sesión'),
          ),
        ),
      ],
    );
  }

  Widget _profileTag(String text) => Chip(
        label: Text(text),
        backgroundColor: const Color(0xFFECEBE3),
        side: BorderSide.none,
        visualDensity: VisualDensity.compact,
      );
}
