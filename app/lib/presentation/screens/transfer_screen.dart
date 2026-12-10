import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../domain/models/transfer_intent.dart';
import '../../domain/validators/transfer_validator.dart';
import '../blocs/transfer/transfer_bloc.dart';

/// Screen 3: Prepare & Confirm Transfer with explicit pre-confirmation review
/// and clear pending / unknown / succeeded / insufficient-funds / failure states.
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
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Prepare & Confirm Transfer'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: BlocBuilder<TransferBloc, TransferState>(
            builder: (context, state) {
              final active = state.activeIntent;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    key: const Key('recipient_field'),
                    controller: _recipientController,
                    decoration: InputDecoration(
                      labelText: 'Recipient EVM Address',
                      hintText: '0x1111111111111111111111111111111111111111',
                      errorText: state.recipientError,
                      border: const OutlineInputBorder(),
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
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Amount (TEST, max 6 decimals)',
                      hintText: '1.5',
                      errorText: state.amountError,
                      border: const OutlineInputBorder(),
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
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'Chain ID (required: 31337)',
                      errorText: state.chainError,
                      border: const OutlineInputBorder(),
                    ),
                    onChanged: (val) {
                      final parsed = int.tryParse(val.trim()) ?? -1;
                      context.read<TransferBloc>().add(
                        TransferDraftUpdated(chainId: parsed),
                      );
                    },
                  ),
                  const SizedBox(height: 20),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Review Before Confirmation',
                            style: theme.textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Amount: ${state.parsedAmountUnits != null ? '${TransferValidator.formatUnits(state.parsedAmountUnits!)} TEST (${state.parsedAmountUnits} units)' : '--'}',
                          ),
                          Text(
                            'Recipient: ${state.draftRecipient.isEmpty ? '--' : state.draftRecipient.toLowerCase()}',
                          ),
                          Text('Chain ID: ${state.draftChainId}'),
                          const Text('Fee: 0 TEST'),
                          Text(
                            'Idempotency Key: ${state.draftIdempotencyKey}',
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 52,
                    child: FilledButton(
                      key: const Key('confirm_transfer_button'),
                      onPressed: state.isConfirming || !state.isDraftValid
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
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Confirm & Send'),
                    ),
                  ),
                  if (active != null) ...[
                    const SizedBox(height: 20),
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

class _ActiveIntentStatusCard extends StatelessWidget {
  const _ActiveIntentStatusCard({
    required this.intent,
    required this.onNewDraft,
  });

  final TransferIntent intent;
  final VoidCallback onNewDraft;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (title, color) = switch (intent.status) {
      IntentStatus.draft => ('Draft', theme.colorScheme.surfaceContainerHighest),
      IntentStatus.queued ||
      IntentStatus.submitting => ('Pending (Queued / Submitting)', theme.colorScheme.secondaryContainer),
      IntentStatus.unknown => (
        'Unknown / Reconciling (server may have committed)',
        theme.colorScheme.tertiaryContainer,
      ),
      IntentStatus.succeeded => ('Succeeded', theme.colorScheme.primaryContainer),
      IntentStatus.rejected => (
        intent.lastErrorCode == 'INSUFFICIENT_FUNDS'
            ? 'Insufficient Funds'
            : 'Failure (${intent.lastErrorCode ?? 'REJECTED'})',
        theme.colorScheme.errorContainer,
      ),
    };

    return Semantics(
      liveRegion: true,
      child: Card(
        key: const Key('active_intent_card'),
        color: color,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                key: const Key('active_intent_status_text'),
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              Text('Key: ${intent.idempotencyKey}'),
              Text('Attempts: ${intent.attemptCount}'),
              if (intent.lastErrorMessage != null)
                Text('Detail: ${intent.lastErrorMessage}'),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  if (intent.status.needsReconciliation)
                    OutlinedButton(
                      key: const Key('retry_intent_button'),
                      onPressed: () {
                        context.read<TransferBloc>().add(
                          TransferRetryRequested(intent),
                        );
                      },
                      child: const Text('Reconcile / Retry Now'),
                    ),
                  OutlinedButton(
                    key: const Key('new_draft_button'),
                    onPressed: onNewDraft,
                    child: const Text('New Transfer'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
