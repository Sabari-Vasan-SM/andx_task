import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../domain/models/activity_item.dart';
import '../../domain/models/transfer_intent.dart';
import '../../domain/validators/transfer_validator.dart';
import '../blocs/auth/auth_bloc.dart';
import '../blocs/history/history_bloc.dart';
import '../blocs/transfer/transfer_bloc.dart';
import '../theme/andx_theme.dart';
import '../widgets/skeleton_widgets.dart';
import 'transfer_screen.dart';

/// Screen 3: Account & History (`account_alice`).
class AccountHistoryScreen extends StatelessWidget {
  const AccountHistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 68,
        titleSpacing: 20,
        title: BlocSelector<AuthBloc, AuthState, String>(
          selector: (s) => s is AuthAuthenticated ? s.userId : '',
          builder: (context, userId) {
            final avatarAsset = userId == 'bob'
                ? 'assets/illustrations/avatar_bob.png'
                : 'assets/illustrations/avatar_alice.png';
            return Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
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
                const SizedBox(width: 12),
                Flexible(
                  child: Text(
                    'Account: $userId',
                    style: textTheme.titleLarge,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            );
          },
        ),
        actions: [
          _CircleIconButton(
            buttonKey: const Key('refresh_button'),
            tooltip: 'Refresh account and history',
            icon: Icons.refresh,
            onPressed: () {
              context.read<HistoryBloc>().add(const HistoryRefreshRequested());
            },
          ),
          _CircleIconButton(
            buttonKey: const Key('logout_button'),
            tooltip: 'Switch account',
            icon: Icons.logout,
            onPressed: () {
              context.read<AuthBloc>().add(const AuthLogoutRequested());
            },
          ),
          const SizedBox(width: 12),
        ],
      ),
      floatingActionButton: Semantics(
        button: true,
        label: 'New Transfer',
        child: FloatingActionButton.extended(
          key: const Key('new_transfer_fab'),
          backgroundColor: AndxColors.primary,
          foregroundColor: AndxColors.onPrimary,
          shape: const StadiumBorder(),
          elevation: 3,
          onPressed: () {
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const TransferScreen(),
              ),
            );
          },
          icon: const Icon(Icons.send, size: 18),
          label: const Text('Transfer'),
        ),
      ),
      body: SafeArea(
        child: BlocBuilder<HistoryBloc, HistoryState>(
          builder: (context, historyState) {
            final showBalanceSkeleton =
                historyState.isLoading && historyState.account == null;
            final showHistorySkeleton =
                historyState.isLoading && historyState.items.isEmpty;

            return RefreshIndicator(
              color: AndxColors.primary,
              onRefresh: () async {
                context.read<HistoryBloc>().add(const HistoryRefreshRequested());
              },
              child: CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (showBalanceSkeleton)
                            const AccountBalanceSkeleton()
                          else
                            _AccountSummaryCard(state: historyState),
                          if (historyState.isOffline || historyState.isStale)
                            Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: _StatusBanner(
                                key: const Key('offline_stale_banner'),
                                color: AndxColors.surfaceContainerLow,
                                borderColor: AndxColors.outline,
                                textColor: AndxColors.onSurface,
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
                                color: AndxColors.errorContainer,
                                borderColor: AndxColors.error,
                                textColor: AndxColors.onErrorContainer,
                                text: historyState.errorMessage!,
                              ),
                            ),
                          const SizedBox(height: 16),
                          _WorkerControlsCard(state: historyState),
                          const SizedBox(height: 16),
                          const _PendingIntentsSection(),
                          Padding(
                            padding: const EdgeInsets.only(top: 4, bottom: 8),
                            child: Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 8,
                              children: [
                                Text(
                                  'Recent Activity',
                                  style: textTheme.titleMedium,
                                ),
                                Text(
                                  '${historyState.items.length} cached',
                                  style: textTheme.labelMedium
                                      ?.copyWith(color: AndxColors.onSurfaceVariant)
                                      .merge(AndxTheme.tabularStyle),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (showHistorySkeleton)
                    const SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 20),
                        child: HistoryListSkeleton(),
                      ),
                    )
                  else if (historyState.items.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            'No activity yet.',
                            key: const Key('history_empty'),
                            style: textTheme.bodyMedium?.copyWith(
                              color: AndxColors.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 96),
                      sliver: SliverList(
                        delegate: SliverChildBuilderDelegate(
                          (context, index) {
                            if (index == historyState.items.length) {
                              return _PaginationFooter(state: historyState);
                            }
                            final item = historyState.items[index];
                            final isFirst = index == 0;
                            final isLast =
                                index == historyState.items.length - 1;
                            return _ActivityTile(
                              key: ValueKey('activity_${item.id}'),
                              item: item,
                              isFirst: isFirst,
                              isLast: isLast,
                            );
                          },
                          childCount: historyState.items.length + 1,
                        ),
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

class _CircleIconButton extends StatelessWidget {
  const _CircleIconButton({
    required this.buttonKey,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final Key buttonKey;
  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      key: buttonKey,
      tooltip: tooltip,
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      onPressed: onPressed,
      icon: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: AndxColors.surfaceContainerLow,
          border: Border.all(color: AndxColors.outlineVariant),
        ),
        child: Icon(icon, size: 20, color: AndxColors.onSurface),
      ),
    );
  }
}

class _AccountSummaryCard extends StatelessWidget {
  const _AccountSummaryCard({required this.state});
  final HistoryState state;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final account = state.account;
    final formattedBalance = account != null
        ? '${TransferValidator.formatUnitsString(account.balanceUnits)} ${account.asset}'
        : 'Loading balance...';

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: AndxColors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AndxColors.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Available Balance',
                  style: textTheme.labelMedium?.copyWith(
                    color: AndxColors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  formattedBalance,
                  key: const Key('account_balance_text'),
                  style: textTheme.displaySmall?.merge(AndxTheme.tabularStyle),
                ),
                const SizedBox(height: 6),
                Text(
                  'Chain ID: ${account?.chainId ?? 31337} • Cached rows: ${state.items.length}',
                  style: textTheme.bodySmall?.merge(AndxTheme.tabularStyle),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Container(
            width: 80,
            height: 80,
            decoration: BoxDecoration(
              color: AndxColors.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AndxColors.outlineVariant),
            ),
            clipBehavior: Clip.antiAlias,
            child: Image.asset(
              'assets/illustrations/ledger_card.png',
              fit: BoxFit.contain,
              semanticLabel: 'Ledger illustration',
            ),
          ),
        ],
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
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AndxColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AndxColors.outlineVariant),
      ),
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
                  icon: const Icon(Icons.memory, size: 18),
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
            const SizedBox(height: 10),
            Text(
              state.workerMessage!,
              key: const Key('worker_status_text'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

class _PendingIntentsSection extends StatelessWidget {
  const _PendingIntentsSection();

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return BlocSelector<TransferBloc, TransferState, List<TransferIntent>>(
      selector: (s) => s.intents,
      builder: (context, intents) {
        if (intents.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Local Transfer Intents', style: textTheme.titleMedium),
              const SizedBox(height: 8),
              for (final intent in intents.take(5))
                Container(
                  key: ValueKey('intent_${intent.idempotencyKey}'),
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AndxColors.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AndxColors.outlineVariant),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${TransferValidator.formatUnitsString(intent.amountUnits)} TEST → ${intent.recipient}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.titleMedium?.merge(
                                AndxTheme.tabularStyle,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${_statusLabel(intent)} (attempts: ${intent.attemptCount})'
                              '${intent.lastErrorMessage != null ? '\n${intent.lastErrorMessage}' : ''}',
                              style: textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      if (intent.status.needsReconciliation) ...[
                        const SizedBox(width: 8),
                        OutlinedButton(
                          onPressed: () {
                            context.read<TransferBloc>().add(
                              TransferRetryRequested(intent),
                            );
                          },
                          child: const Text('Retry'),
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ),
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

class _ActivityTile extends StatefulWidget {
  const _ActivityTile({
    super.key,
    required this.item,
    required this.isFirst,
    required this.isLast,
  });

  final ActivityItem item;
  final bool isFirst;
  final bool isLast;

  @override
  State<_ActivityTile> createState() => _ActivityTileState();
}

class _ActivityTileState extends State<_ActivityTile> {
  bool _expanded = false;

  static String _shortenAddress(String address) {
    if (address.length <= 14) return address;
    return '${address.substring(0, 6)}...${address.substring(address.length - 4)}';
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final item = widget.item;
    final amount = TransferValidator.formatUnitsString(item.amountUnits);
    final radius = BorderRadius.vertical(
      top: widget.isFirst ? const Radius.circular(16) : Radius.zero,
      bottom: widget.isLast ? const Radius.circular(16) : Radius.zero,
    );

    return Semantics(
      button: true,
      expanded: _expanded,
      label:
          'Activity ${item.id}, $amount ${item.asset}, status ${item.status}',
      child: Material(
        color: _expanded
            ? AndxColors.surfaceContainerLow
            : AndxColors.surface,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          onTap: () => setState(() => _expanded = !_expanded),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: radius,
              border: Border(
                top: BorderSide(
                  color: widget.isFirst
                      ? AndxColors.outlineVariant
                      : Colors.transparent,
                ),
                left: const BorderSide(color: AndxColors.outlineVariant),
                right: const BorderSide(color: AndxColors.outlineVariant),
                bottom: const BorderSide(color: AndxColors.outlineVariant),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: AndxColors.surfaceContainerLow,
                        border: Border.all(color: AndxColors.outlineVariant),
                      ),
                      child: const Icon(
                        Icons.north_east,
                        size: 18,
                        color: AndxColors.onSurface,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '$amount ${item.asset}',
                            style: textTheme.titleMedium?.merge(
                              AndxTheme.tabularStyle,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'To ${_shortenAddress(item.recipient)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.bodySmall?.merge(
                              AndxTheme.tabularStyle,
                            ),
                          ),
                          Text(
                            'seq #${item.sequence} • v${item.version}',
                            style: textTheme.labelSmall?.merge(
                              AndxTheme.tabularStyle,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    _ActivityStatusBadge(status: item.status),
                    const SizedBox(width: 4),
                    SizedBox(
                      width: 32,
                      height: 48,
                      child: Icon(
                        _expanded ? Icons.expand_less : Icons.expand_more,
                        size: 20,
                        color: AndxColors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                AnimatedSize(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOut,
                  child: _expanded
                      ? Padding(
                          key: ValueKey('activity_details_${item.id}'),
                          padding: const EdgeInsets.only(top: 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Divider(
                                height: 1,
                                thickness: 1,
                                color: AndxColors.outlineVariant,
                              ),
                              const SizedBox(height: 12),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: _ActivityDetailRow(
                                      label: 'Recipient',
                                      value: item.recipient,
                                    ),
                                  ),
                                  IconButton(
                                    key: Key('copy_recipient_${item.id}'),
                                    tooltip: 'Copy recipient address',
                                    constraints: const BoxConstraints(
                                      minWidth: 48,
                                      minHeight: 48,
                                    ),
                                    onPressed: () {
                                      Clipboard.setData(
                                        ClipboardData(text: item.recipient),
                                      );
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                            'Recipient address copied',
                                          ),
                                        ),
                                      );
                                    },
                                    icon: const Icon(
                                      Icons.copy,
                                      size: 16,
                                      color: AndxColors.onSurface,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              _ActivityDetailRow(
                                label: 'Activity ID',
                                value: item.id,
                              ),
                              if (item.idempotencyKey != null) ...[
                                const SizedBox(height: 6),
                                _ActivityDetailRow(
                                  label: 'Idempotency Key',
                                  value: item.idempotencyKey!,
                                ),
                              ],
                              const SizedBox(height: 6),
                              _ActivityDetailRow(
                                label: 'Amount',
                                value:
                                    '$amount ${item.asset} (${item.amountUnits} units)',
                              ),
                              const SizedBox(height: 6),
                              _ActivityDetailRow(
                                label: 'Chain ID',
                                value: '${item.chainId}',
                              ),
                              const SizedBox(height: 6),
                              _ActivityDetailRow(
                                label: 'Sequence & Version',
                                value:
                                    'seq #${item.sequence} (v${item.version})',
                              ),
                              const SizedBox(height: 6),
                              _ActivityDetailRow(
                                label: 'Status',
                                value: item.status,
                              ),
                            ],
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ActivityDetailRow extends StatelessWidget {
  const _ActivityDetailRow({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: textTheme.labelSmall?.copyWith(
            color: AndxColors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: textTheme.bodySmall
              ?.copyWith(color: AndxColors.onSurface)
              .merge(AndxTheme.tabularStyle),
        ),
      ],
    );
  }
}

class _ActivityStatusBadge extends StatelessWidget {
  const _ActivityStatusBadge({required this.status});
  final String status;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final lower = status.toLowerCase();
    final isSucceeded = lower == 'succeeded';
    final isFailed = lower == 'rejected' || lower == 'failed';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: isFailed
            ? AndxColors.errorContainer
            : isSucceeded
            ? AndxColors.primary.withValues(alpha: 0.08)
            : AndxColors.surface,
        borderRadius: BorderRadius.circular(9999),
        border: isSucceeded || isFailed
            ? null
            : Border.all(color: AndxColors.outline),
      ),
      child: Text(
        status,
        style: textTheme.labelMedium?.copyWith(
          color: isFailed ? AndxColors.onErrorContainer : AndxColors.onSurface,
        ),
      ),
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
        child: HistoryListSkeleton(rowCount: 2),
      );
    }
    if (state.nextCursor == null) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: Text(
            'End of loaded history',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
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
    required this.borderColor,
    required this.textColor,
    required this.text,
  });

  final Color color;
  final Color borderColor;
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
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: borderColor),
        ),
        child: Text(
          text,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: textColor,
          ),
        ),
      ),
    );
  }
}
