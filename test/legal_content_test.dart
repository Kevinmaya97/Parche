// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parche/legal_content.dart';

void main() {
  testWidgets('términos muestra la advertencia sobre encuentros',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: LegalDocumentScreen(document: LegalDocument.terms),
    ));

    expect(find.textContaining('Encuentros presenciales'), findsOneWidget);
    expect(find.textContaining('no organiza, supervisa ni garantiza'),
        findsOneWidget);
    expect(
        find.textContaining('Responsable del servicio: Nova Force Developers'),
        findsOneWidget);
  });

  testWidgets('política explica la visibilidad de las fotos', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: LegalDocumentScreen(document: LegalDocument.privacy),
    ));

    expect(find.textContaining('bucket público de Supabase'), findsOneWidget);
    expect(find.textContaining('solicitar la supresión'), findsOneWidget);
    expect(find.textContaining('Responsable: Nova Force Developers'),
        findsOneWidget);
    expect(find.textContaining('+57 315 054 2101'), findsOneWidget);
  });
}
