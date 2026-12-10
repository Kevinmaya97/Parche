// ignore: deprecated_member_use
import 'package:flutter/material.dart';

// Increment this identifier whenever either document changes materially.
const legalVersion = '2026-11-22-v3';

enum LegalDocument { terms, privacy }

class LegalDocumentScreen extends StatelessWidget {
  const LegalDocumentScreen({super.key, required this.document});

  final LegalDocument document;

  @override
  Widget build(BuildContext context) {
    final terms = document == LegalDocument.terms;
    return Scaffold(
      appBar: AppBar(
          title: Text(terms ? 'Términos de uso' : 'Tratamiento de datos')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text('Parche · versión $legalVersion',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 16),
          SelectableText(terms ? _terms : _privacy,
              style: const TextStyle(height: 1.55, fontSize: 15)),
          const SizedBox(height: 32),
        ],
      ),
    );
  }
}

const _terms = '''TÉRMINOS DE USO — BORRADOR PENDIENTE DE REVISIÓN LEGAL

Responsable del servicio: Nova Force Developers. Dirección de contacto: Manzana 28 Casa 18, Aurora, Pasto, Nariño, Colombia. Teléfono: +57 315 054 2101. Correo: novaforcelabs@gmail.com.

1. Servicio y edad. Parche permite descubrir perfiles, compartir publicaciones y conversar con otras personas. Solo pueden usarlo personas de 18 años o más. Debes suministrar información verdadera y respetar a los demás.

2. Contenido y conducta. Eres responsable del contenido que publicas o envías. No se permiten acoso, amenazas, suplantación, estafas, explotación sexual, contenido de menores, material íntimo sin consentimiento ni actividades ilegales. Puedes denunciar perfiles y publicaciones y bloquear a otros usuarios. Parche podrá revisar reportes y retirar contenido o suspender cuentas conforme a la ley y a estas reglas.

3. Encuentros presenciales. Parche no organiza, supervisa ni garantiza los encuentros entre usuarios, ni verifica por sí mismo las afirmaciones de cada persona. Si decides encontrarte con alguien, toma precauciones: elige un lugar público, avisa a alguien de confianza y no compartas dinero ni datos sensibles. Cada persona responde por sus propias acciones. Esta cláusula no excluye ni limita responsabilidades que legalmente no puedan excluirse, ni elimina las obligaciones de Parche frente a la seguridad, los datos personales o la atención de denuncias.

4. Uso del contenido. Conservas los derechos sobre tus fotos y publicaciones. Concedes a Parche una autorización limitada para almacenarlas, mostrarlas a otros usuarios según la función utilizada y operar el servicio. No uses contenido ajeno sin permiso.

5. Cuenta y terminación. Puedes cerrar sesión, reportar abusos y solicitar eliminación de tu cuenta y datos. Una solicitud de eliminación debe ser atendida por el responsable; el cierre de sesión no elimina datos. Parche podrá restringir cuentas por incumplimiento, con los límites que establezca la ley.

6. Privacidad y cambios. El tratamiento de datos se describe en la Política de tratamiento de datos. Los cambios sustanciales a estos términos requerirán una nueva aceptación antes de seguir usando el servicio.

7. Ley aplicable. Este servicio se dirige a usuarios en Colombia. La presente redacción es un borrador y requiere revisión legal antes de su publicación.''';

const _privacy =
    '''POLÍTICA DE TRATAMIENTO DE DATOS PERSONALES — BORRADOR PENDIENTE DE REVISIÓN LEGAL

Responsable: Nova Force Developers. Dirección de contacto: Manzana 28 Casa 18, Aurora, Pasto, Nariño, Colombia. Teléfono: +57 315 054 2101. Correo para consultas, reclamos y supresión: novaforcelabs@gmail.com.

1. Datos tratados. Parche trata datos de cuenta y autenticación (correo e identificador), nombre, edad, género, preferencias, ciudad, biografía, intereses, fotografías, publicaciones, reacciones, comentarios, coincidencias, conversaciones, bloqueos y reportes. Si aceptas notificaciones, guardamos un identificador técnico del dispositivo para enviarte avisos; se elimina al cerrar sesión en ese dispositivo. La ubicación del dispositivo, si autorizas el permiso, se usa para sugerir una ciudad; no debe almacenarse una ubicación precisa en el perfil público.

2. Finalidades. Crear y administrar tu cuenta; mostrar tu perfil a otros usuarios; descubrir personas compatibles; permitir publicaciones, coincidencias y chat; avisarte de me gusta, comentarios, matches y mensajes cuando autorices notificaciones; prevenir fraude y abuso; atender reportes, solicitudes y obligaciones legales; mantener la seguridad y funcionamiento del servicio. No vendemos datos personales. Cualquier finalidad adicional deberá informarse y, cuando proceda, contar con autorización separada.

3. Visibilidad y proveedores. Tu perfil, fotos y publicaciones se muestran a otros usuarios autenticados. Las fotos de perfil y publicaciones se alojan actualmente en un bucket público de Supabase: una persona que tenga su URL puede acceder a ellas. Firebase presta autenticación y base de datos; Supabase presta almacenamiento de imágenes. Estos proveedores pueden tratar datos fuera de Colombia conforme a sus condiciones y a las reglas aplicables.

4. Conservación. Se conservarán los datos mientras la cuenta esté activa y durante el tiempo necesario para atender solicitudes, seguridad u obligaciones legales. Los periodos concretos y excepciones deben definirse antes de publicar. Eliminar un perfil visible no equivale por sí solo a borrar todos los datos y archivos asociados.

5. Tus derechos. Puedes conocer, actualizar, rectificar y solicitar la supresión de tus datos, revocar la autorización cuando corresponda y presentar consultas o reclamos al responsable mediante el canal de contacto indicado. También puedes acudir a la Superintendencia de Industria y Comercio cuando proceda. La solicitud de eliminación debe poder iniciarse desde la app y desde una página web pública.

6. Seguridad y menores. Parche aplica controles de acceso a datos mediante autenticación y reglas de seguridad. Ningún sistema ofrece seguridad absoluta. El servicio es solo para mayores de edad. Si se detecta una cuenta de un menor, podrá bloquearse y tratarse conforme a las obligaciones legales.

7. Cambios. Los cambios sustanciales de esta política se comunicarán y, cuando sea necesario, se solicitará una nueva autorización. Versión: $legalVersion.''';
