import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../domain/models/activity_item.dart';
import '../../domain/models/transfer_intent.dart';
import '../../domain/validators/transfer_validator.dart';
import '../blocs/auth/auth_bloc.dart';
import '../blocs/history/history_bloc.dart';
import '../blocs/transfer/transfer_bloc.dart';
import 'transfer_screen.dart';

/// Screen 2: Account balance, pending/reconciling intents, virtualized activity list,
/// and 10k background worker trigger.
class AccountHistoryScreen extends StatelessWidget {
  const AccountHistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: BlocSelector<AuthBloc, AuthState, String>(
          selector: (s) => s is AuthAuthenticated ? s.userId : '',
          builder: (context, userId) => Text('Account: $userId'),
        ),
        actions: [
          IconButton(
            key: const Key('refresh_button'),
            tooltip: 'Refresh account and history',
            onPressed: () {
              context.read<HistoryBloc>().add(const HistoryRefreshRequested());
            },
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            key: const Key('logout_button'),
            tooltip: 'Sign out',
            onPressed: () {
              context.read<AuthBloc>().add(const AuthLogoutRequested());
            },
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      floatingActionButton: Semantics(
        button: true,
        label: 'New Transfer',
        child: FloatingActionButton.extended(
          key: const Key('new_transfer_fab'),
          onPressed: () {
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const TransferScreen(),
              ),
            );
          },
          icon: const Icon(Icons.send),
          label: const Text('Transfer'),
        ),
      ),
      body: SafeArea(
        child: BlocBuilder<HistoryBloc, HistoryState>(
          builder: (context, historyState) {
            return RefreshIndicator(
              onRefresh: () async {
                context.read<HistoryBloc>().add(const HistoryRefreshRequested());
              },
              child: CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _AccountSummaryCard(state: historyState),
                          if (historyState.isOffline || historyState.isStale)
                            Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: _StatusBanner(
                                key: const Key('offline_stale_banner'),
                                color: theme.colorScheme.tertiaryContainer,
                                textColor: theme.colorScheme.onTertiaryContainer,
                                text: historyState.isOffline
                                    ? 'Offline / unreachable — showing cached data'
                                    : 'Showing cached snapshot while refreshing...',
                              ),
                            ),
                          if (historyState.errorMessage != null &&
                              !historyState.isOffline)
                            Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: _StatusBanner(
                                key: const Key('history_error_banner'),
                                color: theme.colorScheme.errorContainer,
                                textColor: theme.colorScheme.onErrorContainer,
                                text: historyState.errorMessage!,
                              ),
                            ),
                          const SizedBox(height: 12),
                          _WorkerControlsCard(state: historyState),
                          const SizedBox(height: 12),
                          const _PendingIntentsSection(),
                        ],
                      ),
                    ),
                  ),
                  if (historyState.isLoading && historyState.items.isEmpty)
                    const SliverFillRemaining(
                      child: Center(
                        child: CircularProgressIndicator(
                          key: Key('history_loading'),
                        ),
                      ),
                    )
                  else if (historyState.items.isEmpty)
                    const SliverFillRemaining(
                      child: Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'No activity yet.',
                            key: Key('history_empty'),
                          ),
                        ),
                      ),
                    )
                  else
                    SliverList(
                      delegate: SliverChildBuilderDelegate(
                        (context, index) {
                          if (index == historyState.items.length) {
                            return _PaginationFooter(state: historyState);
                          }
                          final item = historyState.items[index];
                          return _ActivityTile(
                            key: ValueKey('activity_${item.id}'),
                            item: item,
                          );
                        },
                        childCount: historyState.items.length + 1,
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _AccountSummaryCard extends StatelessWidget {
  const _AccountSummaryCard({required this.state});
  final HistoryState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final account = state.account;
    final formattedBalance = account != null
        ? '${TransferValidator.formatUnitsString(account.balanceUnits)} ${account.asset}'
        : 'Loading balance...';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Available Balance', style: theme.textTheme.labelLarge),
            const SizedBox(height: 4),
            Text(
              formattedBalance,
              key: const Key('account_balance_text'),
              style: theme.textTheme.headlineSmall,
            ),
            const SizedBox(height: 4),
            Text(
              'Chain ID: ${account?.chainId ?? 31337} • Cached rows: ${state.items.length}',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _WorkerControlsCard extends StatelessWidget {
  const _WorkerControlsCard({required this.state});
  final HistoryState state;

  @override
  Widget build(BuildContext context) {
    final isRunning = state.workerStatus == WorkerUiStatus.running;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  height: 48,
                  child: OutlinedButton.icon(
                    key: const Key('run_10k_worker_button'),
                    onPressed: () {
                      context.read<HistoryBloc>().add(
                        const HistoryWorkerNormalizeRequested(),
                      );
                    },
                    icon: const Icon(Icons.memory),
                    label: const Text('Normalize 10k Fixture'),
                  ),
                ),
                if (isRunning)
                  SizedBox(
                    height: 48,
                    child: OutlinedButton(
                      key: const Key('cancel_worker_button'),
                      onPressed: () {
                        context.read<HistoryBloc>().add(
                          const HistoryWorkerCancelRequested(),
                        );
                      },
                      child: const Text('Cancel Worker'),
                    ),
                  ),
              ],
            ),
            if (state.workerMessage != null) ...[
              const SizedBox(height: 8),
              Text(
                state.workerMessage!,
                key: const Key('worker_status_text'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PendingIntentsSection extends StatelessWidget {
  const _PendingIntentsSection();

  @override
  Widget build(BuildContext context) {
    return BlocSelector<TransferBloc, TransferState, List<TransferIntent>>(
      selector: (s) => s.intents,
      builder: (context, intents) {
        if (intents.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Local Transfer Intents',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            for (final intent in intents.take(5))
              Card(
                key: ValueKey('intent_${intent.idempotencyKey}'),
                child: ListTile(
                  title: Text(
                    '${TransferValidator.formatUnitsString(intent.amountUnits)} TEST → ${intent.recipient}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '${_statusLabel(intent)} (attempts: ${intent.attemptCount})'
                    '${intent.lastErrorMessage != null ? '\n${intent.lastErrorMessage}' : ''}',
                  ),
                  trailing: intent.status.needsReconciliation
                      ? TextButton(
                          onPressed: () {
                            context.read<TransferBloc>().add(
                              TransferRetryRequested(intent),
                            );
                          },
                          child: const Text('Retry'),
                        )
                      : null,
                ),
              ),
          ],
        );
      },
    );
  }

  String _statusLabel(TransferIntent intent) {
    switch (intent.status) {
      case IntentStatus.draft:
        return 'Draft';
      case IntentStatus.queued:
      case IntentStatus.submitting:
        return 'Pending';
      case IntentStatus.unknown:
        return 'Unknown / Reconciling';
      case IntentStatus.succeeded:
        return 'Succeeded';
      case IntentStatus.rejected:
        return intent.lastErrorCode == 'INSUFFICIENT_FUNDS'
            ? 'Insufficient Funds'
            : 'Rejected (${intent.lastErrorCode ?? 'FAILED'})';
    }
  }
}

class _ActivityTile extends StatelessWidget {
  const _ActivityTile({super.key, required this.item});
  final ActivityItem item;

  @override
  Widget build(BuildContext context) {
    final amount = TransferValidator.formatUnitsString(item.amountUnits);
    return ListTile(
      title: Text('$amount ${item.asset}'),
      subtitle: Text(
        'To ${item.recipient} • seq #${item.sequence} (v${item.version})',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Text(item.status),
    );
  }
}

class _PaginationFooter extends StatelessWidget {
  const _PaginationFooter({required this.state});
  final HistoryState state;

  @override
  Widget build(BuildContext context) {
    if (state.isLoadingMore) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (state.nextCursor == null) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: Text('End of loaded history')),
      );
    }
    return Padding(
      padding: const EdgeInsets.all(16),
      child: SizedBox(
        height: 48,
        child: OutlinedButton(
          key: const Key('load_more_button'),
          onPressed: () {
            context.read<HistoryBloc>().add(const HistoryLoadMoreRequested());
          },
          child: const Text('Load Older Activity'),
        ),
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({
    super.key,
    required this.color,
    required this.textColor,
    required this.text,
  });

  final Color color;
  final Color textColor;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(text, style: TextStyle(color: textColor)),
      ),
    );
  }
}
