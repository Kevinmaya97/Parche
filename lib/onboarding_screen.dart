import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide User;
import 'app_repository.dart';
import 'supabase_config.dart';

const _ink = Color(0xFF172144);
const _muted = Color(0xFF87877E);
const _paper = Color(0xFFF8F7F3);
const _lime = Color(0xFFFFD34D);

class _ProfilePhoto {
  const _ProfilePhoto.local(this.bytes) : url = null;
  const _ProfilePhoto.remote(this.url) : bytes = null;

  final Uint8List? bytes;
  final String? url;
}

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({
    super.key,
    required this.isEditing,
    this.onComplete,
  });

  final bool isEditing;
  final VoidCallback? onComplete;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _ageController = TextEditingController();
  final _cityController = TextEditingController();
  final _bioController = TextEditingController();
  final _picker = ImagePicker();
  final _preferences = SharedPreferencesAsync();

  static const _genders = [
    'Mujer',
    'Hombre',
    'No binario',
    'Prefiero describirlo'
  ];
  static const _lookingFor = ['Mujeres', 'Hombres', 'Todas las personas'];
  static const _colombianCities = [
    'Bogotá',
    'Medellín',
    'Cali',
    'Barranquilla',
    'Cartagena',
    'Bucaramanga',
    'Pereira',
    'Manizales',
    'Santa Marta',
    'Villavicencio',
    'Cúcuta',
    'Pasto',
    'Ibagué',
    'Neiva',
    'Armenia',
    'Popayán',
    'Montería',
    'Sincelejo',
    'Tunja',
    'Valledupar',
    'Riohacha',
    'Quibdó',
    'Florencia',
    'Yopal',
    'Mocoa',
    'Leticia',
    'Arauca',
    'San Andrés',
    'Soacha',
    'Envigado',
    'Itagüí',
    'Palmira',
    'Buenaventura',
  ];
  static const _interestOptions = [
    'Café',
    'Viajes',
    'Música',
    'Senderismo',
    'Baile',
    'Comida',
    'Mascotas',
    'Cine',
    'Deporte',
    'Arte',
    'Planes tranquilos',
  ];

  String? _gender;
  String? _looking;
  final _interests = <String>{};
  final _photos = <_ProfilePhoto>[];
  final _originalPhotoUrls = <String>{};
  bool _locating = false;
  bool _saving = false;
  bool _loading = true;
  String? _locationMessage;
  TextEditingController? _cityAutocompleteController;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _ageController.dispose();
    _cityController.dispose();
    _bioController.dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    final uid = user.uid;
    final photoJson = await _preferences.getString('dating_photos_$uid');
    final interestJson = await _preferences.getString('dating_interests_$uid');
    await _loadAllProfileValues(uid);
    DatingProfile? cloudProfile;
    try {
      cloudProfile = await AppRepository.instance.getProfile(uid);
    } catch (_) {
      // Local values are kept only to prefill profiles created by older builds.
    }
    final photos = <_ProfilePhoto>[];
    if (cloudProfile != null) {
      photos.addAll(cloudProfile.photoUrls.map(_ProfilePhoto.remote));
    } else if (photoJson != null) {
      try {
        for (final value
            in (jsonDecode(photoJson) as List<dynamic>).cast<String>()) {
          if (value.startsWith('http://') || value.startsWith('https://')) {
            photos.add(_ProfilePhoto.remote(value));
          } else {
            photos.add(_ProfilePhoto.local(base64Decode(value)));
          }
        }
      } catch (_) {
        // Ignore an older or incomplete local photo cache.
      }
    }
    if (!mounted) return;
    setState(() {
      _nameController.text = cloudProfile?.name ??
          _preferencesValue('profile_name_$uid') ??
          user.displayName ??
          '';
      _ageController.text = cloudProfile?.age.toString() ??
          _preferencesValue('dating_age_$uid') ??
          '';
      _cityController.text =
          cloudProfile?.city ?? _preferencesValue('profile_city_$uid') ?? '';
      _bioController.text =
          cloudProfile?.bio ?? _preferencesValue('profile_bio_$uid') ?? '';
      _gender = cloudProfile?.gender ?? _preferencesValue('dating_gender_$uid');
      _looking =
          cloudProfile?.looking ?? _preferencesValue('dating_looking_$uid');
      if (cloudProfile != null) {
        _interests.addAll(cloudProfile.interests);
      } else if (interestJson != null) {
        try {
          _interests.addAll(
              (jsonDecode(interestJson) as List<dynamic>).cast<String>());
        } catch (_) {
          // Ignore malformed optional interests.
        }
      }
      _photos
        ..clear()
        ..addAll(photos);
      _originalPhotoUrls
        ..clear()
        ..addAll(photos
            .where((photo) => photo.url != null)
            .map((photo) => photo.url!));
      _loading = false;
    });
    if (!widget.isEditing) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _detectLocation(quiet: true);
      });
    }
  }

  // SharedPreferencesAsync has no synchronous getter; these values are loaded below.
  final Map<String, String?> _loadedValues = {};
  String? _preferencesValue(String key) => _loadedValues[key];

  Future<void> _loadAllProfileValues(String uid) async {
    for (final key in [
      'profile_name_$uid',
      'dating_age_$uid',
      'profile_city_$uid',
      'profile_bio_$uid',
      'dating_gender_$uid',
      'dating_looking_$uid',
    ]) {
      _loadedValues[key] = await _preferences.getString(key);
    }
  }

  Future<void> _pickPhotos() async {
    if (_photos.length >= 4) {
      _showMessage('Puedes agregar hasta 4 fotos por ahora.');
      return;
    }
    try {
      final selected = await _picker.pickMultiImage(
        limit: 4 - _photos.length,
        maxWidth: 1200,
        maxHeight: 1200,
        imageQuality: 72,
      );
      for (final file in selected) {
        if (_photos.length >= 4) break;
        final bytes = await file.readAsBytes();
        if (bytes.length > 650 * 1024) {
          _showMessage(
              'Una foto quedó muy pesada. Elige otra de menor tamaño.');
          continue;
        }
        setState(() => _photos.add(_ProfilePhoto.local(bytes)));
      }
    } catch (error) {
      _showMessage('No se pudieron abrir tus fotos: $error');
    }
  }

  Future<void> _detectLocation({bool quiet = false}) async {
    setState(() {
      _locating = true;
      _locationMessage = null;
    });
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) throw Exception('Activa la ubicación del dispositivo.');
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw Exception(
            'Permite el acceso a la ubicación o escribe tu ciudad.');
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings:
            const LocationSettings(accuracy: LocationAccuracy.medium),
      );
      String city;
      if (kIsWeb) {
        city = _nearestColombianCity(position.latitude, position.longitude);
      } else {
        final placemarks = await Geocoding().placemarkFromCoordinates(
          position.latitude,
          position.longitude,
        );
        final place = placemarks.firstOrNull;
        city = place?.locality?.trim().isNotEmpty == true
            ? place!.locality!.trim()
            : place?.subAdministrativeArea?.trim().isNotEmpty == true
                ? place!.subAdministrativeArea!.trim()
                : _nearestColombianCity(position.latitude, position.longitude);
      }
      if (!mounted) return;
      setState(() {
        _cityController.text = city;
        _cityAutocompleteController?.text = city;
        _locationMessage = 'Ciudad detectada: $city';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() =>
          _locationMessage = error.toString().replaceFirst('Exception: ', ''));
      if (!quiet) _showMessage(_locationMessage!);
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  String _nearestColombianCity(double latitude, double longitude) {
    const cities = <(String, double, double)>[
      ('Bogotá', 4.7110, -74.0721),
      ('Medellín', 6.2442, -75.5812),
      ('Cali', 3.4516, -76.5320),
      ('Barranquilla', 10.9639, -74.7964),
      ('Cartagena', 10.3910, -75.4794),
      ('Bucaramanga', 7.1193, -73.1227),
      ('Pereira', 4.8143, -75.6946),
      ('Manizales', 5.0703, -75.5138),
      ('Santa Marta', 11.2408, -74.1990),
      ('Villavicencio', 4.1420, -73.6266),
      ('Cúcuta', 7.8891, -72.4967),
      ('Pasto', 1.2136, -77.2811),
      ('Ibagué', 4.4389, -75.2322),
    ];
    var nearest = cities.first;
    var nearestDistance = double.infinity;
    for (final city in cities) {
      final distance = Geolocator.distanceBetween(
        latitude,
        longitude,
        city.$2,
        city.$3,
      );
      if (distance < nearestDistance) {
        nearest = city;
        nearestDistance = distance;
      }
    }
    return nearestDistance <= 100000 ? nearest.$1 : 'Otra ciudad';
  }

  Future<void> _saveProfile() async {
    if (!_formKey.currentState!.validate()) return;
    if (_photos.isEmpty) {
      _showMessage('Agrega al menos una foto para continuar.');
      return;
    }
    if (_gender == null || _looking == null) {
      _showMessage('Completa los datos para encontrar personas compatibles.');
      return;
    }
    setState(() => _saving = true);
    try {
      final user = FirebaseAuth.instance.currentUser!;
      final name = _nameController.text.trim();
      final savedPhotoUrls = <String>[];
      for (var index = 0; index < _photos.length; index++) {
        final photo = _photos[index];
        if (photo.url != null) {
          savedPhotoUrls.add(photo.url!);
        } else {
          final url = await AppRepository.instance.uploadImage(photo.bytes!);
          savedPhotoUrls.add(url);
          // A failed Firestore write can be retried without selecting/uploading
          // the same image again.
          _photos[index] = _ProfilePhoto.remote(url);
        }
      }
      await AppRepository.instance.saveProfile(DatingProfile(
        uid: user.uid,
        name: name,
        age: int.parse(_ageController.text.trim()),
        gender: _gender!,
        looking: _looking!,
        city: _cityController.text.trim(),
        bio: _bioController.text.trim(),
        interests: _interests.toList(),
        photoUrls: savedPhotoUrls,
      ));
      // The cloud profile is the source of truth. Only mark local data complete
      // after the photo upload and Firestore write have both succeeded.
      try {
        await _preferences.setString('profile_name_${user.uid}', name);
        await _preferences.setString(
            'profile_email_${user.uid}', user.email ?? '');
        await _preferences.setString(
            'profile_city_${user.uid}', _cityController.text.trim());
        await _preferences.setString(
            'profile_bio_${user.uid}', _bioController.text.trim());
        await _preferences.setString(
            'dating_age_${user.uid}', _ageController.text.trim());
        await _preferences.setString('dating_gender_${user.uid}', _gender!);
        await _preferences.setString('dating_looking_${user.uid}', _looking!);
        await _preferences.setString(
            'dating_interests_${user.uid}', jsonEncode(_interests.toList()));
        await _preferences.setString(
          'dating_photos_${user.uid}',
          jsonEncode(savedPhotoUrls),
        );
        await _preferences.setBool('dating_profile_complete_${user.uid}', true);
      } catch (_) {
        // A local cache failure must not invalidate a committed cloud profile.
      }
      for (final oldUrl
          in _originalPhotoUrls.difference(savedPhotoUrls.toSet())) {
        try {
          await _deletePhoto(user, oldUrl);
        } catch (_) {
          // The profile is already saved; an orphan photo can be cleaned later.
        }
      }
      try {
        await user.updateDisplayName(name);
      } catch (_) {
        // Authentication's display name is optional; the saved profile is not.
      }
      if (!mounted) return;
      if (widget.isEditing) {
        Navigator.of(context).pop(true);
      } else {
        widget.onComplete?.call();
      }
    } catch (error) {
      _showMessage('No se pudo guardar el perfil: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deletePhoto(User user, String url) async {
    if (!supabaseConfigured) return;
    final marker = '/storage/v1/object/public/profile-photos/';
    final markerIndex = url.indexOf(marker);
    if (markerIndex < 0) return;
    final path =
        Uri.decodeComponent(url.substring(markerIndex + marker.length));
    final response = await Supabase.instance.client.functions.invoke(
      'profile-photos',
      headers: {'Authorization': 'Bearer ${await user.getIdToken(true)}'},
      body: {'action': 'delete', 'path': path},
    );
    if (response.status < 200 || response.status >= 300) {
      throw Exception('No se pudo borrar una foto anterior de Supabase.');
    }
  }

  void _showMessage(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    return Scaffold(
      backgroundColor: _paper,
      appBar: AppBar(
        backgroundColor: _paper,
        title: Text(
            widget.isEditing ? 'Editar perfil' : 'Tu perfil para conectar'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              child: Form(
                key: _formKey,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(22, 8, 22, 30),
                  children: [
                    Text(
                      widget.isEditing
                          ? 'Así te verá tu próximo parche.'
                          : 'Primero, cuéntanos de ti.',
                      style: const TextStyle(
                          fontSize: 27,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -.8),
                    ),
                    const SizedBox(height: 7),
                    const Text(
                        'Completa tu perfil para encontrar personas con intereses en común.',
                        style: TextStyle(color: _muted, height: 1.4)),
                    const SizedBox(height: 22),
                    _sectionTitle(
                        'Tus fotos', 'La primera será tu foto principal'),
                    const SizedBox(height: 12),
                    _photoPicker(),
                    const SizedBox(height: 20),
                    _sectionTitle('Lo básico',
                        'Solo mostramos la ciudad, no tu ubicación exacta.'),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _nameController,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                          labelText: 'Cómo te llamas',
                          prefixIcon: Icon(Icons.person_outline)),
                      validator: (value) =>
                          value == null || value.trim().isEmpty
                              ? 'Escribe tu nombre'
                              : null,
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _ageController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                          labelText: 'Edad (debes tener 18 años o más)',
                          prefixIcon: Icon(Icons.cake_outlined)),
                      validator: (value) {
                        final age = int.tryParse(value ?? '');
                        if (age == null || age < 18 || age > 100) {
                          return 'Ingresa una edad valida, de 18 a 100 anos';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: _gender,
                      decoration: const InputDecoration(
                          labelText: 'Cómo te identificas',
                          prefixIcon: Icon(Icons.wc_outlined)),
                      items: _genders
                          .map((item) =>
                              DropdownMenuItem(value: item, child: Text(item)))
                          .toList(),
                      onChanged: (value) => setState(() => _gender = value),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: _looking,
                      decoration: const InputDecoration(
                          labelText: '¿A quién te gustaría conocer?',
                          prefixIcon: Icon(Icons.favorite_border)),
                      items: _lookingFor
                          .map((item) =>
                              DropdownMenuItem(value: item, child: Text(item)))
                          .toList(),
                      onChanged: (value) => setState(() => _looking = value),
                    ),
                    const SizedBox(height: 10),
                    Autocomplete<String>(
                      optionsBuilder: (value) {
                        final query = value.text.trim().toLowerCase();
                        if (query.isEmpty) {
                          return const Iterable<String>.empty();
                        }
                        return _colombianCities.where(
                            (city) => city.toLowerCase().startsWith(query));
                      },
                      onSelected: (city) {
                        _cityController.text = city;
                        setState(() => _locationMessage = '$city, Colombia');
                      },
                      optionsViewBuilder: (context, select, options) => Align(
                        alignment: Alignment.topLeft,
                        child: Material(
                          elevation: 5,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 220),
                            child: ListView(
                              padding: EdgeInsets.zero,
                              shrinkWrap: true,
                              children: options
                                  .map((city) => ListTile(
                                        title: Text(city),
                                        subtitle: const Text('Colombia'),
                                        onTap: () => select(city),
                                      ))
                                  .toList(),
                            ),
                          ),
                        ),
                      ),
                      fieldViewBuilder:
                          (context, controller, focusNode, onSubmitted) {
                        _cityAutocompleteController = controller;
                        if (_cityController.text.isNotEmpty &&
                            controller.text.isEmpty) {
                          controller.text = _cityController.text;
                        }
                        return TextFormField(
                          controller: controller,
                          focusNode: focusNode,
                          textCapitalization: TextCapitalization.words,
                          onChanged: (value) => _cityController.text = value,
                          decoration: InputDecoration(
                            labelText: 'Ciudad',
                            prefixIcon: const Icon(Icons.location_on_outlined),
                            suffixIcon: IconButton(
                              tooltip: 'Detectar mi ciudad',
                              onPressed: _locating ? null : _detectLocation,
                              icon: _locating
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2))
                                  : const Icon(Icons.my_location),
                            ),
                          ),
                          validator: (_) => _cityController.text.trim().isEmpty
                              ? 'Detecta o escribe tu ciudad'
                              : null,
                          onFieldSubmitted: (_) => onSubmitted(),
                        );
                      },
                    ),
                    if (_locationMessage != null) ...[
                      const SizedBox(height: 5),
                      Text(_locationMessage!,
                          style: const TextStyle(color: _muted, fontSize: 12)),
                    ],
                    const SizedBox(height: 20),
                    _sectionTitle('Cuéntales algo de ti',
                        'Una buena bio ayuda a iniciar la conversación.'),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _bioController,
                      maxLength: 240,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        hintText:
                            '¿Qué plan te emociona? ¿Qué disfrutas hacer?',
                        border: OutlineInputBorder(),
                        alignLabelWithHint: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    _sectionTitle('Tus intereses',
                        'Elige algunos para encontrar afinidades.'),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 2,
                      children: _interestOptions.map((interest) {
                        final selected = _interests.contains(interest);
                        return FilterChip(
                          label: Text(interest),
                          selected: selected,
                          selectedColor: _lime,
                          onSelected: (value) => setState(() {
                            if (value) {
                              _interests.add(interest);
                            } else {
                              _interests.remove(interest);
                            }
                          }),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 18),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                          color: const Color(0xFFEFEFE5),
                          borderRadius: BorderRadius.circular(14)),
                      child: Text(
                        user?.email == null
                            ? 'Tu perfil se guarda en este dispositivo.'
                            : supabaseConfigured
                                ? 'Tus fotos se subirán a Supabase Storage y tu perfil se guardará en Firebase para que otras personas puedan encontrarte.'
                                : 'Falta configurar Supabase para subir tus fotos. Crea supabase.env.json con la URL y la clave pública del proyecto.',
                        style: const TextStyle(
                            color: _muted, fontSize: 12, height: 1.4),
                      ),
                    ),
                    const SizedBox(height: 18),
                    SizedBox(
                      height: 54,
                      child: FilledButton(
                        onPressed: _saving ? null : _saveProfile,
                        style: FilledButton.styleFrom(
                            backgroundColor: _ink,
                            foregroundColor: Colors.white),
                        child: _saving
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2))
                            : Text(
                                widget.isEditing
                                    ? 'Guardar cambios'
                                    : 'Listo, empezar a conocer gente',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700)),
                      ),
                    ),
                    if (widget.isEditing)
                      Center(
                          child: TextButton(
                              onPressed: () => Navigator.of(context).pop(false),
                              child: const Text('Cancelar'))),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _sectionTitle(String title, String subtitle) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style:
                  const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          const SizedBox(height: 3),
          Text(subtitle, style: const TextStyle(color: _muted, fontSize: 12)),
        ],
      );

  Widget _photoPicker() => GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: math.min(_photos.length + 1, 4),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 4,
          crossAxisSpacing: 9,
          mainAxisSpacing: 9,
          childAspectRatio: .78,
        ),
        itemBuilder: (context, index) {
          if (index == _photos.length) {
            return Material(
              color: Colors.white,
              borderRadius: BorderRadius.circular(15),
              child: InkWell(
                onTap: _pickPhotos,
                borderRadius: BorderRadius.circular(15),
                child: const Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.add_a_photo_outlined, color: _muted),
                    SizedBox(height: 5),
                    Text('Agregar',
                        style: TextStyle(fontSize: 11, color: _muted))
                  ],
                ),
              ),
            );
          }
          return ClipRRect(
            borderRadius: BorderRadius.circular(15),
            child: Stack(fit: StackFit.expand, children: [
              _photos[index].url != null
                  ? Image.network(_photos[index].url!, fit: BoxFit.cover)
                  : Image.memory(_photos[index].bytes!, fit: BoxFit.cover),
              if (index == 0)
                const Positioned(
                    left: 5,
                    bottom: 5,
                    child: DecoratedBox(
                        decoration: BoxDecoration(
                            color: _lime,
                            borderRadius: BorderRadius.all(Radius.circular(8))),
                        child: Padding(
                            padding: EdgeInsets.symmetric(
                                horizontal: 6, vertical: 3),
                            child: Text('Principal',
                                style: TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.w800))))),
              Positioned(
                right: 2,
                top: 2,
                child: GestureDetector(
                  onTap: () => setState(() => _photos.removeAt(index)),
                  child: const CircleAvatar(
                      radius: 12,
                      backgroundColor: Colors.white,
                      child: Icon(Icons.close, size: 15, color: _ink)),
                ),
              ),
            ]),
          );
        },
      );
}
