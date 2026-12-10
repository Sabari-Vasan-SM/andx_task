import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../blocs/auth/auth_bloc.dart';

/// Screen 1: Fixture Session selector for lab users (alice / bob).
class SessionScreen extends StatelessWidget {
  const SessionScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('ANDX Lab Session'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: BlocBuilder<AuthBloc, AuthState>(
            builder: (context, state) {
              final isLoading = state is AuthAuthenticating;
              final loadingUser = state is AuthAuthenticating ? state.userId : null;
              final message = state is AuthUnauthenticated ? state.message : null;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Select Fixture Account',
                    style: theme.textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Lab fixture selector for alice and bob (chainId 31337, asset TEST). '
                    'Not production authentication.',
                    style: theme.textTheme.bodyMedium,
                  ),
                  if (message != null) ...[
                    const SizedBox(height: 16),
                    Semantics(
                      liveRegion: true,
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.errorContainer,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          message,
                          style: TextStyle(
                            color: theme.colorScheme.onErrorContainer,
                          ),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  _AccountSignInButton(
                    userId: 'alice',
                    label: 'Sign in as alice',
                    isLoading: isLoading && loadingUser == 'alice',
                    disabled: isLoading,
                    onPressed: () {
                      context.read<AuthBloc>().add(
                        const AuthLoginRequested('alice'),
                      );
                    },
                  ),
                  const SizedBox(height: 16),
                  _AccountSignInButton(
                    userId: 'bob',
                    label: 'Sign in as bob',
                    isLoading: isLoading && loadingUser == 'bob',
                    disabled: isLoading,
                    onPressed: () {
                      context.read<AuthBloc>().add(
                        const AuthLoginRequested('bob'),
                      );
                    },
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _AccountSignInButton extends StatelessWidget {
  const _AccountSignInButton({
    required this.userId,
    required this.label,
    required this.isLoading,
    required this.disabled,
    required this.onPressed,
  });

  final String userId;
  final String label;
  final bool isLoading;
  final bool disabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: SizedBox(
        height: 52,
        child: FilledButton(
          key: Key('login_$userId'),
          onPressed: disabled ? null : onPressed,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: isLoading
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(label),
          ),
        ),
      ),
    );
  }
}
