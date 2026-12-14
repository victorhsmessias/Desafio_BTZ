import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pedidos_em_campo/app/theme/app_theme.dart';
import 'package:pedidos_em_campo/features/orders/presentation/widgets/quantity_stepper.dart';

void main() {
  Future<void> pump(WidgetTester tester, {bool enabled = true}) =>
      tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Center(
              child: QuantityStepper(
                value: 3,
                productName: 'Café',
                enabled: enabled,
                onChanged: (_) {},
                onRemove: () {},
              ),
            ),
          ),
        ),
      );

  EditableText field(WidgetTester tester) =>
      tester.widget<EditableText>(find.byType(EditableText));

  testWidgets('o campo de quantidade tem nó próprio de ao menos 44 de altura, '
      'com rótulo e valor', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester);

    final node = tester.getSemantics(find.byType(EditableText));
    expect(node.label, 'Quantidade de Café');
    expect(node.value, '3');
    expect(node.rect.height, greaterThanOrEqualTo(44));
    semantics.dispose();
  });

  testWidgets('tocar perto da borda do campo já abre a edição', (tester) async {
    await pump(tester);
    final center = tester.getCenter(find.byType(EditableText));

    await tester.tapAt(center + const Offset(0, 18));
    await tester.pump();

    expect(field(tester).focusNode.hasFocus, isTrue);
  });

  testWidgets('desabilitado, o toque não abre a edição', (tester) async {
    await pump(tester, enabled: false);
    final center = tester.getCenter(find.byType(EditableText));

    await tester.tapAt(center + const Offset(0, 18));
    await tester.pump();

    expect(field(tester).focusNode.hasFocus, isFalse);
  });
}
