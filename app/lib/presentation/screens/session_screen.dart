import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../blocs/auth/auth_bloc.dart';
import '../theme/andx_theme.dart';

/// Screen 2: Select Fixture Account (`select_fixture_account`).
class SessionScreen extends StatelessWidget {
  const SessionScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: (constraints.maxHeight - 48).clamp(0, double.infinity),
                ),
                child: BlocBuilder<AuthBloc, AuthState>(
                  builder: (context, state) {
                    final isLoading = state is AuthAuthenticating;
                    final loadingUser =
                        state is AuthAuthenticating ? state.userId : null;
                    final message =
                        state is AuthUnauthenticated ? state.message : null;

                    return Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Top App Bar
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Flexible(
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 32,
                                        height: 32,
                                        decoration: const BoxDecoration(
                                          color: AndxColors.primary,
                                          shape: BoxShape.circle,
                                        ),
                                        child: const Icon(
                                          Icons.terminal,
                                          color: AndxColors.onPrimary,
                                          size: 18,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Flexible(
                                        child: Text(
                                          'ANDX Lab Session',
                                          style: textTheme.titleLarge,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AndxColors.surfaceContainerLow,
                                    borderRadius: BorderRadius.circular(9999),
                                    border: Border.all(
                                      color: AndxColors.outlineVariant,
                                    ),
                                  ),
                                  child: Text(
                                    '31337',
                                    style: textTheme.labelMedium?.merge(
                                      AndxTheme.tabularStyle,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 24),
                            Text(
                              'Select Fixture Account',
                              style: textTheme.headlineLarge,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Lab fixture selector for alice and bob (chainId 31337, asset TEST). '
                              'Not production authentication.',
                              style: textTheme.bodyMedium?.copyWith(
                                color: AndxColors.onSurfaceVariant,
                              ),
                            ),
                            if (message != null) ...[
                              const SizedBox(height: 16),
                              Semantics(
                                liveRegion: true,
                                child: Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: AndxColors.errorContainer,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: AndxColors.error),
                                  ),
                                  child: Text(
                                    message,
                                    style: textTheme.bodyMedium?.copyWith(
                                      color: AndxColors.onErrorContainer,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(height: 24),
                            _FixtureAccountCard(
                              userId: 'alice',
                              label: 'Sign in as alice',
                              subtitle: 'Asset TEST • Fixture #01',
                              avatarAsset:
                                  'assets/illustrations/avatar_alice.png',
                              isPrimaryBorder: true,
                              isLoading: isLoading && loadingUser == 'alice',
                              disabled: isLoading,
                              onPressed: () {
                                context.read<AuthBloc>().add(
                                  const AuthLoginRequested('alice'),
                                );
                              },
                            ),
                            const SizedBox(height: 16),
                            _FixtureAccountCard(
                              userId: 'bob',
                              label: 'Sign in as bob',
                              subtitle: 'Asset TEST • Fixture #02',
                              avatarAsset:
                                  'assets/illustrations/avatar_bob.png',
                              isPrimaryBorder: false,
                              isLoading: isLoading && loadingUser == 'bob',
                              disabled: isLoading,
                              onPressed: () {
                                context.read<AuthBloc>().add(
                                  const AuthLoginRequested('bob'),
                                );
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 24),
                        // Footer metadata
                        Container(
                          padding: const EdgeInsets.only(top: 16),
                          decoration: const BoxDecoration(
                            border: Border(
                              top: BorderSide(color: AndxColors.outlineVariant),
                            ),
                          ),
                          child: Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            spacing: 8,
                            runSpacing: 4,
                            children: [
                              Text(
                                'Local Devnet Fixture',
                                style: textTheme.bodySmall,
                              ),
                              Text(
                                '2 Accounts Ready',
                                style: textTheme.labelMedium?.merge(
                                  AndxTheme.tabularStyle,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _FixtureAccountCard extends StatelessWidget {
  const _FixtureAccountCard({
    required this.userId,
    required this.label,
    required this.subtitle,
    required this.avatarAsset,
    required this.isPrimaryBorder,
    required this.isLoading,
    required this.disabled,
    required this.onPressed,
  });

  final String userId;
  final String label;
  final String subtitle;
  final String avatarAsset;
  final bool isPrimaryBorder;
  final bool isLoading;
  final bool disabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: AndxColors.surface,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          key: Key('login_$userId'),
          borderRadius: BorderRadius.circular(16),
          onTap: disabled ? null : onPressed,
          child: Container(
            constraints: const BoxConstraints(minHeight: 80),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isPrimaryBorder
                    ? AndxColors.onSurface
                    : AndxColors.outlineVariant,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AndxColors.surfaceContainerLow,
                    border: Border.all(color: AndxColors.outlineVariant),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Image.asset(
                    avatarAsset,
                    fit: BoxFit.cover,
                    semanticLabel: '$userId avatar',
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: textTheme.titleMedium),
                      const SizedBox(height: 2),
                      Text(subtitle, style: textTheme.bodySmall),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isPrimaryBorder
                        ? AndxColors.primary
                        : AndxColors.surfaceContainerLow,
                    border: isPrimaryBorder
                        ? null
                        : Border.all(color: AndxColors.outlineVariant),
                  ),
                  child: isLoading
                      ? Center(
                          child: SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: isPrimaryBorder
                                  ? AndxColors.onPrimary
                                  : AndxColors.onSurface,
                            ),
                          ),
                        )
                      : Icon(
                          Icons.arrow_forward,
                          size: 18,
                          color: isPrimaryBorder
                              ? AndxColors.onPrimary
                              : AndxColors.onSurface,
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
