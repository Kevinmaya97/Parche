import 'package:firebase_core/firebase_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'firebase_options.dart';
import 'supabase_config.dart';

class LaunchScreen extends StatefulWidget {
  const LaunchScreen({super.key, required this.next});

  final Widget next;

  @override
  State<LaunchScreen> createState() => _LaunchScreenState();
}

class _LaunchScreenState extends State<LaunchScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation;
  late final Animation<double> _opacity;
  late final Animation<double> _scale;
  bool _finished = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _animation = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _opacity = CurvedAnimation(parent: _animation, curve: Curves.easeOut);
    _scale = Tween<double>(begin: 0.92, end: 1).animate(
      CurvedAnimation(parent: _animation, curve: Curves.easeOutBack),
    );
    _animation.forward();
    _start();
  }

  Future<void> _start() async {
    setState(() => _error = null);
    try {
      await Future.wait([
        Future<void>.delayed(const Duration(seconds: 3)),
        _initializeServices(),
      ]);
      if (mounted) setState(() => _finished = true);
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'No se pudo iniciar la app. Revisa tu conexión e inténtalo de nuevo.');
      }
    }
  }

  Future<void> _initializeServices() async {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    }
    if (supabaseConfigured) {
      await Supabase.initialize(
        url: supabaseUrl,
        publishableKey: supabaseAnonKey,
      );
    }
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_finished) return widget.next;

    return Scaffold(
      backgroundColor: const Color(0xFFF8F7F2),
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FadeTransition(
                  opacity: _opacity,
                  child: ScaleTransition(
                    scale: _scale,
                    child: Image.asset(
                      'assets/images/parche_logo.png',
                      width: 330,
                      fit: BoxFit.contain,
                      semanticLabel: 'Parche',
                    ),
                  ),
                ),
                const SizedBox(height: 26),
                if (_error == null)
                  const SizedBox(
                    width: 28,
                    height: 28,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: Color(0xFF093FA9),
                    ),
                  )
                else ...[
                  Text(_error!, textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  FilledButton(
                      onPressed: _start, child: const Text('Reintentar')),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
