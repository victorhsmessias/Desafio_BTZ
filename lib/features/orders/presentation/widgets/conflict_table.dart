import 'package:material_ui/material_ui.dart';

import '../../../../app/theme/app_palette.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/utils/formatters.dart';
import '../../domain/order_conflict.dart';
import '../conflict_rows.dart';

class ConflictTable extends StatelessWidget {
  const ConflictTable({
    super.key,
    required this.conflict,
    required this.now,
    required this.compare,
  });

  final OrderConflict conflict;
  final DateTime now;
  final bool compare;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          _HeaderRow(conflict: conflict, now: now, compare: compare),
          for (final row in conflictRows(conflict)) ...[
            Divider(height: 1, color: palette.divider),
            _DataRow(row: row, compare: compare),
          ],
          Divider(height: 2, thickness: 2, color: palette.border),
          _DataRow(
            row: conflictTotalRow(conflict),
            compare: compare,
            isTotal: true,
          ),
        ],
      ),
    );
  }
}

class _HeaderRow extends StatelessWidget {
  const _HeaderRow({
    required this.conflict,
    required this.now,
    required this.compare,
  });

  final OrderConflict conflict;
  final DateTime now;
  final bool compare;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final server = conflict.server;

    Widget column(String title, String caption, {Color? color}) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Text(title, style: text.item.copyWith(color: color)),
        Text(caption, style: text.caption),
      ],
    );

    return _Cells(
      compare: compare,
      label: Align(
        alignment: Alignment.bottomLeft,
        child: Text('Campo', style: text.caption),
      ),
      mine: column(
        'Sua versão',
        'No aparelho · ${Formatters.moment(conflict.mine.updatedAt, now)}',
        color: scheme.primary,
      ),
      server: server == null
          ? const SizedBox.shrink()
          : column(
              'Servidor',
              'Alterado · ${Formatters.moment(server.updatedAt, now)}',
            ),
    );
  }
}

class _DataRow extends StatelessWidget {
  const _DataRow({
    required this.row,
    required this.compare,
    this.isTotal = false,
  });

  final ConflictRow row;
  final bool compare;
  final bool isTotal;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final palette = context.palette;
    final highlight = compare && row.differs;

    Widget cell(String value, {bool missing = false}) => Align(
      alignment: Alignment.centerLeft,
      child: Text(
        value,
        style: text.body.copyWith(
          fontWeight: isTotal
              ? FontWeight.w800
              : highlight
              ? FontWeight.w700
              : null,
          color: missing ? palette.syncConflict.foreground : null,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );

    return Semantics(
      container: true,
      label: compare
          ? '${row.label}: sua versão ${row.mine}, servidor ${row.server}'
                '${row.differs ? ', diferente' : ''}'
          : '${row.label}: ${row.mine}',
      excludeSemantics: true,
      child: _Cells(
        compare: compare,
        highlight: highlight,
        label: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            row.label,
            style: text.body.copyWith(
              fontWeight: isTotal ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        ),
        mine: cell(row.mine, missing: row.mineMissing),
        server: cell(row.server ?? '', missing: row.serverMissing),
      ),
    );
  }
}

class _Cells extends StatelessWidget {
  const _Cells({
    required this.compare,
    required this.label,
    required this.mine,
    required this.server,
    this.highlight = false,
  });

  final bool compare;
  final Widget label;
  final Widget mine;
  final Widget server;
  final bool highlight;

  static const _labelFlex = 6;
  static const _valueFlex = 7;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    Widget cell(Widget child, {required int flex, bool isValue = false}) =>
        Expanded(
          flex: flex,
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md - 2,
              vertical: AppSpacing.md,
            ),
            decoration: BoxDecoration(
              color: isValue && highlight ? palette.diff : null,
              border: isValue
                  ? Border(left: BorderSide(color: palette.divider))
                  : null,
            ),
            child: child,
          ),
        );

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          cell(label, flex: _labelFlex),
          cell(mine, flex: _valueFlex, isValue: true),
          if (compare) cell(server, flex: _valueFlex, isValue: true),
        ],
      ),
    );
  }
}
