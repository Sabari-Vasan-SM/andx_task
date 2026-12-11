import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../domain/models/transfer_intent.dart';
import '../../domain/validators/transfer_validator.dart';
import '../blocs/transfer/transfer_bloc.dart';
import '../theme/andx_theme.dart';
import '../widgets/skeleton_widgets.dart';

/// Screen 4: Prepare & Confirm Transfer (`prepare_confirm_transfer`).
class TransferScreen extends StatefulWidget {
  const TransferScreen({super.key});

  @override
  State<TransferScreen> createState() => _TransferScreenState();
}

class _TransferScreenState extends State<TransferScreen> {
  late final TextEditingController _recipientController;
  late final TextEditingController _amountController;
  late final TextEditingController _chainController;

  @override
  void initState() {
    super.initState();
    final state = context.read<TransferBloc>().state;
    _recipientController = TextEditingController(text: state.draftRecipient);
    _amountController = TextEditingController(text: state.draftAmountText);
    _chainController = TextEditingController(
      text: state.draftChainId.toString(),
    );
  }

  @override
  void dispose() {
    _recipientController.dispose();
    _amountController.dispose();
    _chainController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 64,
        leadingWidth: 64,
        leading: Center(
          child: IconButton(
            tooltip: 'Back to account',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: () => Navigator.of(context).pop(),
            icon: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AndxColors.surfaceContainerLow,
                border: Border.all(color: AndxColors.outlineVariant),
              ),
              child: const Icon(
                Icons.arrow_back,
                size: 20,
                color: AndxColors.onSurface,
              ),
            ),
          ),
        ),
        title: Text(
          'Prepare & Confirm Transfer',
          style: textTheme.titleLarge,
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: BlocBuilder<TransferBloc, TransferState>(
            builder: (context, state) {
              final active = state.activeIntent;
              final isReconcilingOrSubmitting =
                  state.isConfirming ||
                  active?.status == IntentStatus.submitting;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Monochrome Transfer Illustration Banner
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AndxColors.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AndxColors.outlineVariant),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 96,
                          height: 72,
                          decoration: BoxDecoration(
                            color: AndxColors.surface,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AndxColors.outlineVariant),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Image.asset(
                            'assets/illustrations/transfer_banner.png',
                            fit: BoxFit.contain,
                            semanticLabel: 'Transfer illustration',
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'EVM Fixture Transfer',
                                style: textTheme.labelMedium,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Verify recipient address, amount, and idempotency key before sending.',
                                style: textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    key: const Key('recipient_field'),
                    controller: _recipientController,
                    style: textTheme.bodyLarge?.merge(AndxTheme.tabularStyle),
                    decoration: InputDecoration(
                      labelText: 'Recipient EVM Address',
                      hintText: '0x1111111111111111111111111111111111111111',
                      errorText: state.recipientError,
                    ),
                    onChanged: (val) {
                      context.read<TransferBloc>().add(
                        TransferDraftUpdated(recipient: val),
                      );
                    },
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    key: const Key('amount_field'),
                    controller: _amountController,
                    style: textTheme.bodyLarge?.merge(AndxTheme.tabularStyle),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Amount (TEST, max 6 decimals)',
                      hintText: '1.5',
                      errorText: state.amountError,
                    ),
                    onChanged: (val) {
                      context.read<TransferBloc>().add(
                        TransferDraftUpdated(amountText: val),
                      );
                    },
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    key: const Key('chain_field'),
                    controller: _chainController,
                    style: textTheme.bodyLarge?.merge(AndxTheme.tabularStyle),
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'Chain ID (required: 31337)',
                      errorText: state.chainError,
                    ),
                    onChanged: (val) {
                      final parsed = int.tryParse(val.trim()) ?? -1;
                      context.read<TransferBloc>().add(
                        TransferDraftUpdated(chainId: parsed),
                      );
                    },
                  ),
                  const SizedBox(height: 20),
                  // Review Before Confirmation Card
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: AndxColors.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AndxColors.outlineVariant),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Review Before Confirmation',
                          style: textTheme.titleMedium,
                        ),
                        const SizedBox(height: 12),
                        const Divider(
                          height: 1,
                          thickness: 1,
                          color: AndxColors.outlineVariant,
                        ),
                        const SizedBox(height: 12),
                        _ReviewRow(
                          label: 'Amount',
                          value: state.parsedAmountUnits != null
                              ? '${TransferValidator.formatUnits(state.parsedAmountUnits!)} TEST (${state.parsedAmountUnits} units)'
                              : '--',
                        ),
                        const SizedBox(height: 8),
                        _ReviewRow(
                          label: 'Recipient',
                          value: state.draftRecipient.isEmpty
                              ? '--'
                              : state.draftRecipient.toLowerCase(),
                        ),
                        const SizedBox(height: 8),
                        _ReviewRow(
                          label: 'Chain ID',
                          value: '${state.draftChainId}',
                        ),
                        const SizedBox(height: 8),
                        const _ReviewRow(label: 'Fee', value: '0 TEST'),
                        const SizedBox(height: 12),
                        const Divider(
                          height: 1,
                          thickness: 1,
                          color: AndxColors.outlineVariant,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Idempotency Key',
                          style: textTheme.labelMedium?.copyWith(
                            color: AndxColors.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          state.draftIdempotencyKey,
                          style: textTheme.bodySmall?.merge(
                            AndxTheme.tabularStyle,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 52,
                    child: FilledButton(
                      key: const Key('confirm_transfer_button'),
                      onPressed: state.isConfirming ||
                              !state.isDraftValid ||
                              state.activeIntent != null
                          ? null
                          : () {
                              context.read<TransferBloc>().add(
                                const TransferConfirmed(),
                              );
                            },
                      child: state.isConfirming
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AndxColors.onPrimary,
                              ),
                            )
                          : const Text('Confirm & Send'),
                    ),
                  ),
                  if (isReconcilingOrSubmitting) ...[
                    const SizedBox(height: 16),
                    TransferSubmittingSkeleton(
                      label: active?.status == IntentStatus.submitting
                          ? 'Submitting…'
                          : 'Queueing…',
                    ),
                  ],
                  if (active != null) ...[
                    const SizedBox(height: 16),
                    _ActiveIntentStatusCard(
                      intent: active,
                      onNewDraft: () {
                        _recipientController.clear();
                        _amountController.clear();
                        _chainController.text =
                            TransferValidator.requiredChainId.toString();
                        context.read<TransferBloc>().add(
                          const TransferNewDraftRequested(),
                        );
                      },
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _ReviewRow extends StatelessWidget {
  const _ReviewRow({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: 8,
      runSpacing: 2,
      children: [
        Text(
          label,
          style: textTheme.bodySmall?.copyWith(
            color: AndxColors.onSurfaceVariant,
          ),
        ),
        Text(
          value,
          style: textTheme.bodyMedium?.merge(AndxTheme.tabularStyle),
        ),
      ],
    );
  }
}

class _ActiveIntentStatusCard extends StatelessWidget {
  const _ActiveIntentStatusCard({
    required this.intent,
    required this.onNewDraft,
  });

  final TransferIntent intent;
  final VoidCallback onNewDraft;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final (title, bgColor, borderColor, fgColor) = switch (intent.status) {
      IntentStatus.draft => (
        'Draft',
        AndxColors.surfaceContainerLow,
        AndxColors.outlineVariant,
        AndxColors.onSurface,
      ),
      IntentStatus.queued || IntentStatus.submitting => (
        'Pending (Queued / Submitting)',
        AndxColors.surfaceContainerLow,
        AndxColors.outline,
        AndxColors.onSurface,
      ),
      IntentStatus.unknown => (
        'Unknown / Reconciling (server may have committed)',
        AndxColors.surface,
        AndxColors.primary,
        AndxColors.onSurface,
      ),
      IntentStatus.succeeded => (
        'Succeeded',
        AndxColors.primary,
        AndxColors.primary,
        AndxColors.onPrimary,
      ),
      IntentStatus.rejected => (
        intent.lastErrorCode == 'INSUFFICIENT_FUNDS'
            ? 'Insufficient Funds'
            : 'Failure (${intent.lastErrorCode ?? 'REJECTED'})',
        AndxColors.errorContainer,
        AndxColors.error,
        AndxColors.onErrorContainer,
      ),
    };

    return Semantics(
      liveRegion: true,
      child: Container(
        key: const Key('active_intent_card'),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: borderColor),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              key: const Key('active_intent_status_text'),
              style: textTheme.titleMedium?.copyWith(color: fgColor),
            ),
            const SizedBox(height: 6),
            Text(
              'Key: ${intent.idempotencyKey}',
              style: textTheme.bodySmall
                  ?.copyWith(color: fgColor.withValues(alpha: 0.85))
                  .merge(AndxTheme.tabularStyle),
            ),
            Text(
              'Attempts: ${intent.attemptCount}',
              style: textTheme.bodySmall?.copyWith(
                color: fgColor.withValues(alpha: 0.85),
              ),
            ),
            if (intent.lastErrorMessage != null)
              Text(
                'Detail: ${intent.lastErrorMessage}',
                style: textTheme.bodySmall?.copyWith(color: fgColor),
              ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (intent.status.needsReconciliation)
                  OutlinedButton(
                    key: const Key('retry_intent_button'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: fgColor,
                      side: BorderSide(color: fgColor),
                    ),
                    onPressed: () {
                      context.read<TransferBloc>().add(
                        TransferRetryRequested(intent),
                      );
                    },
                    child: const Text('Reconcile / Retry Now'),
                  ),
                OutlinedButton(
                  key: const Key('new_draft_button'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: fgColor,
                    side: BorderSide(color: fgColor),
                  ),
                  onPressed: onNewDraft,
                  child: const Text('New Transfer'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
