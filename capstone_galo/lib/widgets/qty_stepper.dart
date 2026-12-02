import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// Small orange circle button: filled (e.g. +) or outlined (e.g. −).
/// The visible circle is [size]; the tap target is [tapSize] (48 px, the
/// Android minimum, unless a cramped layout asks for less).
class RoundIconButton extends StatelessWidget {
  const RoundIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.filled = true,
    this.size = 26,
    this.tapSize = 48,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final bool filled;
  final double size;
  final double tapSize;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final tap = size < tapSize ? tapSize : size;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        excludeSemantics: true,
        child: InkResponse(
          onTap: onPressed,
          radius: tap / 2,
          child: SizedBox.square(
            dimension: tap,
            child: Center(
              child: Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: filled ? colors.primary : null,
                  border: filled
                      ? null
                      : Border.all(color: colors.primary, width: 1.5),
                ),
                child: Icon(
                  icon,
                  size: size * 0.65,
                  color: filled ? colors.onPrimary : colors.primary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// − qty + control for the dish called [name]. The number pops when it
/// changes.
class QtyStepper extends StatelessWidget {
  const QtyStepper({
    super.key,
    required this.name,
    required this.qty,
    required this.onAdd,
    required this.onRemove,
    this.size = 26,
    this.tapSize = 48,
  });

  /// Dish name, so screen readers say "One more Adobo", not just "Increase".
  final String name;
  final int qty;
  final VoidCallback onAdd;
  final VoidCallback onRemove;

  /// Diameter of the visible circles.
  final double size;

  /// See [RoundIconButton.tapSize].
  final double tapSize;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        RoundIconButton(
          icon: qty <= 1 ? Icons.delete_outline_rounded : Icons.remove_rounded,
          tooltip: qty <= 1 ? 'Remove $name' : 'One less $name',
          onPressed: onRemove,
          filled: false,
          size: size,
          tapSize: tapSize,
        ),
        ConstrainedBox(
          // Fits "99" without the buttons jumping.
          constraints: const BoxConstraints(minWidth: 24),
          child: Semantics(
            label: '$qty in cart',
            excludeSemantics: true,
            child: AnimatedSwitcher(
              duration: motionDuration(context, AppDurations.fast),
              transitionBuilder: (child, anim) => FadeTransition(
                opacity: anim,
                child: ScaleTransition(scale: anim, child: child),
              ),
              child: Text(
                '$qty',
                key: ValueKey(qty),
                textAlign: TextAlign.center,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ),
        RoundIconButton(
          icon: Icons.add_rounded,
          tooltip: 'One more $name',
          onPressed: onAdd,
          size: size,
          tapSize: tapSize,
        ),
      ],
    );
  }
}
