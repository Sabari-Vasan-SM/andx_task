import 'package:flutter/material.dart';

import '../theme/andx_theme.dart';

/// Reusable monochrome pulsing skeleton block animating between
/// `surface-container` (#F1F1F1) and `surface-container-high` (#EBEBEB).
class SkeletonBox extends StatefulWidget {
  const SkeletonBox({
    super.key,
    required this.width,
    required this.height,
    this.borderRadius = 8,
  });

  final double width;
  final double height;
  final double borderRadius;

  @override
  State<SkeletonBox> createState() => _SkeletonBoxState();
}

class _SkeletonBoxState extends State<SkeletonBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<Color?> _colorAnim;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    )..repeat(reverse: true);
    _colorAnim = ColorTween(
      begin: AndxColors.surfaceContainer,
      end: AndxColors.surfaceContainerHigh,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _colorAnim,
      builder: (context, child) {
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            color: _colorAnim.value ?? AndxColors.surfaceContainer,
            borderRadius: BorderRadius.circular(widget.borderRadius),
          ),
        );
      },
    );
  }
}

/// Account balance & header skeleton card shown during initial load.
class AccountBalanceSkeleton extends StatelessWidget {
  const AccountBalanceSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Loading account balance',
      child: Container(
        key: const Key('account_balance_skeleton'),
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: AndxColors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AndxColors.outlineVariant),
        ),
        child: const Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkeletonBox(width: 110, height: 14, borderRadius: 9999),
                  SizedBox(height: 10),
                  SkeletonBox(width: 180, height: 34, borderRadius: 8),
                  SizedBox(height: 10),
                  SkeletonBox(width: 160, height: 14, borderRadius: 9999),
                ],
              ),
            ),
            SizedBox(width: 12),
            SkeletonBox(width: 80, height: 80, borderRadius: 12),
          ],
        ),
      ),
    );
  }
}

/// 5 stacked activity row skeletons inside the bordered Recent Activity container.
class HistoryListSkeleton extends StatelessWidget {
  const HistoryListSkeleton({super.key, this.rowCount = 5});

  final int rowCount;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Loading activity history',
      child: Container(
        key: const Key('history_list_skeleton'),
        decoration: BoxDecoration(
          color: AndxColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AndxColors.outlineVariant),
        ),
        child: Column(
          children: [
            for (var i = 0; i < rowCount; i++) ...[
              if (i > 0)
                const Divider(
                  height: 1,
                  thickness: 1,
                  color: AndxColors.outlineVariant,
                ),
              const Padding(
                padding: EdgeInsets.all(16),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SkeletonBox(width: 96, height: 18, borderRadius: 6),
                          SizedBox(height: 8),
                          SkeletonBox(width: 190, height: 14, borderRadius: 6),
                        ],
                      ),
                    ),
                    SizedBox(width: 12),
                    SkeletonBox(width: 76, height: 26, borderRadius: 9999),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Transfer confirmation / reconciling skeleton placeholder.
class TransferSubmittingSkeleton extends StatelessWidget {
  const TransferSubmittingSkeleton({
    super.key,
    this.label = 'Submitting…',
  });

  final String label;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      label: label,
      child: Container(
        key: const Key('transfer_submitting_skeleton'),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: AndxColors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AndxColors.outlineVariant),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              label,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            const SkeletonBox(width: 140, height: 14, borderRadius: 9999),
            const SizedBox(height: 8),
            const SkeletonBox(width: 200, height: 14, borderRadius: 9999),
            const SizedBox(height: 16),
            const SkeletonBox(
              width: double.infinity,
              height: 48,
              borderRadius: 9999,
            ),
          ],
        ),
      ),
    );
  }
}
