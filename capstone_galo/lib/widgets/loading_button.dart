import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// Full-width main action that shows a spinner (and can't be tapped again)
/// while [loading].
class LoadingButton extends StatelessWidget {
  const LoadingButton({
    super.key,
    required this.label,
    required this.loading,
    required this.onPressed,
  });

  final String label;
  final bool loading;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
      onPressed: loading ? null : onPressed,
      child: AnimatedSwitcher(
        duration: motionDuration(context, AppDurations.fast),
        child: loading
            ? const SizedBox.square(
                dimension: 22,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              )
            : Text(label),
      ),
    );
  }
}
