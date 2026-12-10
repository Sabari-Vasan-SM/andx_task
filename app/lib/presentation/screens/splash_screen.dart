import 'package:flutter/material.dart';

import '../theme/andx_theme.dart';

/// Screen 1: ANDX Lab — Splash (`andx_lab_splash`).
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key, required this.onOpenSession});

  final VoidCallback onOpenSession;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: (constraints.maxHeight - 64).clamp(0, double.infinity),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Top Environment Pill
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: AndxColors.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(9999),
                            border: Border.all(
                              color: AndxColors.outlineVariant,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: const BoxDecoration(
                                  color: AndxColors.primary,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'chainId 31337',
                                style: textTheme.labelMedium?.merge(
                                  AndxTheme.tabularStyle,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Semantics(
                          label: 'Asset TEST',
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: AndxColors.surfaceContainer,
                              borderRadius: BorderRadius.circular(9999),
                              border: Border.all(
                                color: AndxColors.outlineVariant,
                              ),
                            ),
                            child: Text('TEST', style: textTheme.labelMedium),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    // Center Illustration & Wordmark
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(24),
                          child: Image.asset(
                            'assets/illustrations/splash_vault.png',
                            width: 240,
                            height: 240,
                            fit: BoxFit.contain,
                            semanticLabel: 'ANDX Lab monochrome vault artwork',
                          ),
                        ),
                        const SizedBox(height: 24),
                        Text(
                          'ANDX Lab',
                          textAlign: TextAlign.center,
                          style: textTheme.displaySmall,
                        ),
                        const SizedBox(height: 8),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 260),
                          child: Text(
                            'Local EVM fixture wallet & transfer testbench',
                            textAlign: TextAlign.center,
                            style: textTheme.bodyMedium?.copyWith(
                              color: AndxColors.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    // Bottom Action & Version Tag
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Semantics(
                          button: true,
                          label: 'Open Lab Session',
                          child: SizedBox(
                            height: 52,
                            child: FilledButton(
                              key: const Key('open_lab_session_button'),
                              onPressed: onOpenSession,
                              child: const Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Flexible(
                                    child: Text(
                                      'Open Lab Session',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  SizedBox(width: 8),
                                  Icon(Icons.arrow_forward, size: 18),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'v1.0 • Fixture Mode',
                          textAlign: TextAlign.center,
                          style: textTheme.labelMedium?.copyWith(
                            color: AndxColors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
