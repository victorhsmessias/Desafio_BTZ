import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/theme/app_palette.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_typography.dart';
import '../../domain/order_item.dart';

class QuantityStepper extends StatefulWidget {
  const QuantityStepper({
    super.key,
    required this.value,
    required this.productName,
    required this.onChanged,
    required this.onRemove,
    this.enabled = true,
    this.hasError = false,
  });

  final int value;
  final String productName;
  final ValueChanged<int> onChanged;
  final VoidCallback onRemove;
  final bool enabled;
  final bool hasError;

  @override
  State<QuantityStepper> createState() => _QuantityStepperState();
}

class _QuantityStepperState extends State<QuantityStepper> {
  late final _controller = TextEditingController(text: '${widget.value}');
  final _focus = FocusNode();

  static const _fieldWidth = 56.0;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocusChange);
  }

  @override
  void didUpdateWidget(QuantityStepper oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (int.tryParse(_controller.text) != widget.value && !_focus.hasFocus) {
      _controller.text = '${widget.value}';
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onFocusChange() {
    if (!_focus.hasFocus) _controller.text = '${widget.value}';
  }

  void _typed(String text) {
    final parsed = int.tryParse(text);
    if (parsed != null && parsed >= OrderItem.minQuantity) {
      widget.onChanged(parsed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final palette = context.palette;
    final text = Theme.of(context).textTheme;
    final atMin = widget.value <= OrderItem.minQuantity;
    final atMax = widget.value >= OrderItem.maxQuantity;
    final borderColor = widget.hasError ? scheme.error : palette.inputBorder;

    return Container(
      height: AppSizes.minTouch + 4,
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
        borderRadius: BorderRadius.circular(AppRadius.button),
        border: Border.all(color: borderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: atMin
                ? 'Remover ${widget.productName}'
                : 'Diminuir ${widget.productName}',
            color: atMin ? palette.noticeError.foreground : scheme.primary,
            onPressed: !widget.enabled
                ? null
                : atMin
                ? widget.onRemove
                : () => widget.onChanged(widget.value - 1),
            icon: Icon(atMin ? Icons.delete_outline : Icons.remove),
          ),
          Semantics(
            container: true,
            label: 'Quantidade de ${widget.productName}',
            child: GestureDetector(
              excludeFromSemantics: true,
              behavior: HitTestBehavior.opaque,
              onTap: widget.enabled ? _focus.requestFocus : null,
              child: Container(
                width: _fieldWidth,
                color: scheme.surface,
                alignment: Alignment.center,
                child: TextField(
                  controller: _controller,
                  focusNode: _focus,
                  enabled: widget.enabled,
                  textAlign: TextAlign.center,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(
                      '${OrderItem.maxQuantity}'.length,
                    ),
                  ],
                  style: text.body.copyWith(
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                  decoration: const InputDecoration(
                    isDense: true,
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                  ),
                  onChanged: _typed,
                  onSubmitted: (_) => _focus.unfocus(),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Aumentar ${widget.productName}',
            color: scheme.primary,
            onPressed: !widget.enabled || atMax
                ? null
                : () => widget.onChanged(widget.value + 1),
            icon: const Icon(Icons.add),
          ),
        ],
      ),
    );
  }
}
