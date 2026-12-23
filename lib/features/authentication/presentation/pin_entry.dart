import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../design_system/motion/motion_tokens.dart';
import '../domain/pin_service.dart';

/// Dot display + numeric keypad. [onComplete] runs once all digits are
/// entered; the entry clears itself when it finishes.
class PinEntry extends StatefulWidget {
  const PinEntry({super.key, required this.onComplete, this.enabled = true});
  final Future<void> Function(String pin) onComplete;
  final bool enabled;

  @override
  State<PinEntry> createState() => _PinEntryState();
}

class _PinEntryState extends State<PinEntry> {
  String _digits = '';
  bool _busy = false;

  Future<void> _add(String d) async {
    if (_busy || !widget.enabled || _digits.length >= PinService.pinLength) {
      return;
    }
    unawaited(HapticFeedback.selectionClick());
    setState(() => _digits += d);
    if (_digits.length == PinService.pinLength) {
      _busy = true;
      final pin = _digits;
      await widget.onComplete(pin);
      if (!mounted) return;
      setState(() {
        _digits = '';
        _busy = false;
      });
    }
  }

  void _back() {
    if (_busy || _digits.isEmpty) return;
    setState(() => _digits = _digits.substring(0, _digits.length - 1));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    Widget key(String label, {VoidCallback? onTap, IconData? icon}) => Expanded(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xs),
        child: Semantics(
          button: true,
          label: icon != null ? 'Delete' : label,
          child: InkWell(
            borderRadius: BorderRadius.circular(AppRadii.md),
            onTap: onTap,
            child: SizedBox(
              height: 60,
              child: Center(
                child: icon != null
                    ? Icon(icon, color: p.textSecondary)
                    : Text(
                        label,
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
              ),
            ),
          ),
        ),
      ),
    );

    return Semantics(
      container: true,
      label:
          'PIN entry, ${_digits.length} of ${PinService.pinLength} digits entered',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < PinService.pinLength; i++)
                AnimatedContainer(
                  duration: Motion.d(context, Motion.small),
                  margin: const EdgeInsets.all(6),
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i < _digits.length
                        ? AppColors.cyan
                        : Colors.transparent,
                    border: Border.all(color: AppColors.cyan, width: 2),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xl),
          for (final row in const [
            ['1', '2', '3'],
            ['4', '5', '6'],
            ['7', '8', '9'],
          ])
            Row(children: [for (final d in row) key(d, onTap: () => _add(d))]),
          Row(
            children: [
              const Expanded(child: SizedBox()),
              key('0', onTap: () => _add('0')),
              key('', icon: Icons.backspace_outlined, onTap: _back),
            ],
          ),
        ],
      ),
    );
  }
}
