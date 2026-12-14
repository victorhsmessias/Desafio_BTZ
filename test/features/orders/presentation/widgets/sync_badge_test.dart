import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pedidos_em_campo/app/theme/app_palette.dart';
import 'package:pedidos_em_campo/app/theme/app_theme.dart';
import 'package:pedidos_em_campo/core/sync/sync_status.dart';
import 'package:pedidos_em_campo/features/orders/presentation/widgets/sync_badge.dart';
import 'package:pedidos_em_campo/features/orders/presentation/widgets/sync_button.dart';

void main() {
  Future<void> pump(WidgetTester tester, Widget child) => tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(body: Center(child: child)),
    ),
  );

  for (final (status, label, icon, background, foreground) in [
    (
      SyncStatus.synced,
      'Sincronizado',
      Icons.check_circle_outline,
      const Color(0xFFE3F3EA),
      const Color(0xFF136B42),
    ),
    (
      SyncStatus.pending,
      'Pendente',
      Icons.cloud_upload_outlined,
      const Color(0xFFFFF0D4),
      const Color(0xFF7E4D00),
    ),
    (
      SyncStatus.conflict,
      'Conflito',
      Icons.warning_amber_rounded,
      const Color(0xFFFCE5E3),
      const Color(0xFFA3221A),
    ),
  ]) {
    testWidgets('badge "$label"', (tester) async {
      await pump(tester, SyncBadge(status: status));

      expect(find.text(label), findsOneWidget);
      expect(tester.widget<Icon>(find.byIcon(icon)).color, foreground);
      expect(tester.widget<Text>(find.text(label)).style?.color, foreground);
      final box = tester.widget<Container>(
        find.descendant(
          of: find.byType(SyncBadge),
          matching: find.byType(Container),
        ),
      );
      expect((box.decoration! as BoxDecoration).color, background);
      expect(find.bySemanticsLabel('Sincronização: $label'), findsOneWidget);
    });
  }

  testWidgets('badge tocável: responde ao toque e tem a área mínima', (
    tester,
  ) async {
    var taps = 0;
    await pump(
      tester,
      SyncBadge(status: SyncStatus.conflict, onTap: () => taps++),
    );

    await tester.tap(find.text('Conflito'));
    expect(taps, 1);
    expect(
      tester.getSize(find.byType(SyncBadge)).height,
      greaterThanOrEqualTo(44),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('Sincronização: Conflito')),
      isSemantics(
        label: 'Sincronização: Conflito',
        isButton: true,
        hasTapAction: true,
      ),
    );
  });

  testWidgets('botão de sincronizar: contador, 99+ e toque', (tester) async {
    var taps = 0;
    Future<void> button(int pending) => pump(
      tester,
      SyncButton(pending: pending, syncing: false, onPressed: () => taps++),
    );

    await button(0);
    expect(find.byType(Text), findsNothing);
    expect(find.byTooltip('Sincronizar agora'), findsOneWidget);

    await button(2);
    expect(find.text('2'), findsOneWidget);
    final counter = tester.element(find.text('2')).palette.pendingCounter;
    expect(
      tester.widget<Text>(find.text('2')).style?.color,
      counter.foreground,
    );

    await button(120);
    expect(find.text('99+'), findsOneWidget);

    await tester.tap(find.byType(SyncButton));
    expect(taps, 1);
    expect(
      tester.getSize(find.byType(SyncButton)).shortestSide,
      greaterThanOrEqualTo(44),
    );
  });

  testWidgets('badge tocável: um único nó com ação de toque, de ao menos '
      '44 x 44, que responde ao leitor de tela', (tester) async {
    final semantics = tester.ensureSemantics();
    var taps = 0;
    await pump(
      tester,
      SyncBadge(status: SyncStatus.conflict, onTap: () => taps++),
    );

    final tappable = find.semantics.byAction(SemanticsAction.tap);
    expect(tappable, findsOne);
    final node = tappable.evaluate().single;
    expect(node.label, 'Sincronização: Conflito');
    expect(node.rect.width, greaterThanOrEqualTo(44));
    expect(node.rect.height, greaterThanOrEqualTo(44));

    tester.semantics.tap(tappable);
    expect(taps, 1);
    semantics.dispose();
  });

  testWidgets('botão de sincronizar: com pendência, diz "Sincronizando…" '
      'durante o envio', (tester) async {
    final semantics = tester.ensureSemantics();
    Future<void> button({required bool syncing}) => pump(
      tester,
      SyncButton(pending: 2, syncing: syncing, onPressed: () {}),
    );

    await button(syncing: true);
    expect(
      tester.getSemantics(find.byType(SyncButton)),
      isSemantics(label: 'Sincronizando…', isButton: true, hasTapAction: true),
    );
    expect(find.byTooltip('Sincronizando…'), findsOneWidget);

    await button(syncing: false);
    expect(
      tester.getSemantics(find.byType(SyncButton)),
      isSemantics(label: 'Sincronizar agora, 2 pedidos pendentes'),
    );
    semantics.dispose();
  });
}
