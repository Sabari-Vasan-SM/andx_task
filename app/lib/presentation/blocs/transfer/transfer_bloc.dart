import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';

import '../../../data/repositories/transfer_repository.dart';
import '../../../domain/models/transfer_intent.dart';
import '../../../domain/validators/transfer_validator.dart';

abstract class TransferEvent extends Equatable {
  const TransferEvent();
  @override
  List<Object?> get props => [];
}

class TransferSessionChanged extends TransferEvent {
  const TransferSessionChanged({required this.userId, required this.generation});
  final String? userId;
  final int generation;
  @override
  List<Object?> get props => [userId, generation];
}

class TransferDraftUpdated extends TransferEvent {
  const TransferDraftUpdated({
    this.recipient,
    this.amountText,
    this.chainId,
  });
  final String? recipient;
  final String? amountText;
  final int? chainId;
  @override
  List<Object?> get props => [recipient, amountText, chainId];
}

class TransferConfirmed extends TransferEvent {
  const TransferConfirmed();
}

class TransferNewDraftRequested extends TransferEvent {
  const TransferNewDraftRequested();
}

class TransferIntentUpdated extends TransferEvent {
  const TransferIntentUpdated(this.intent);
  final TransferIntent intent;
  @override
  List<Object?> get props => [intent];
}

class TransferRetryRequested extends TransferEvent {
  const TransferRetryRequested(this.intent);
  final TransferIntent intent;
  @override
  List<Object?> get props => [intent];
}

class TransferState extends Equatable {
  const TransferState({
    this.accountId,
    this.generation = 0,
    this.draftRecipient = '',
    this.draftAmountText = '',
    this.draftChainId = TransferValidator.requiredChainId,
    required this.draftIdempotencyKey,
    this.recipientError,
    this.amountError,
    this.chainError,
    this.parsedAmountUnits,
    this.isConfirming = false,
    this.intents = const [],
    this.activeIntent,
  });

  final String? accountId;
  final int generation;
  final String draftRecipient;
  final String draftAmountText;
  final int draftChainId;
  final String draftIdempotencyKey;
  final String? recipientError;
  final String? amountError;
  final String? chainError;
  final BigInt? parsedAmountUnits;
  final bool isConfirming;
  final List<TransferIntent> intents;
  final TransferIntent? activeIntent;

  bool get isDraftValid =>
      recipientError == null &&
      amountError == null &&
      chainError == null &&
      parsedAmountUnits != null &&
      draftRecipient.trim().isNotEmpty;

  TransferState copyWith({
    String? accountId,
    bool clearAccountId = false,
    int? generation,
    String? draftRecipient,
    String? draftAmountText,
    int? draftChainId,
    String? draftIdempotencyKey,
    String? recipientError,
    bool clearRecipientError = false,
    String? amountError,
    bool clearAmountError = false,
    String? chainError,
    bool clearChainError = false,
    BigInt? parsedAmountUnits,
    bool clearParsedAmount = false,
    bool? isConfirming,
    List<TransferIntent>? intents,
    TransferIntent? activeIntent,
    bool clearActiveIntent = false,
  }) {
    return TransferState(
      accountId: clearAccountId ? null : (accountId ?? this.accountId),
      generation: generation ?? this.generation,
      draftRecipient: draftRecipient ?? this.draftRecipient,
      draftAmountText: draftAmountText ?? this.draftAmountText,
      draftChainId: draftChainId ?? this.draftChainId,
      draftIdempotencyKey: draftIdempotencyKey ?? this.draftIdempotencyKey,
      recipientError:
          clearRecipientError ? null : (recipientError ?? this.recipientError),
      amountError: clearAmountError ? null : (amountError ?? this.amountError),
      chainError: clearChainError ? null : (chainError ?? this.chainError),
      parsedAmountUnits:
          clearParsedAmount ? null : (parsedAmountUnits ?? this.parsedAmountUnits),
      isConfirming: isConfirming ?? this.isConfirming,
      intents: intents ?? this.intents,
      activeIntent:
          clearActiveIntent ? null : (activeIntent ?? this.activeIntent),
    );
  }

  @override
  List<Object?> get props => [
    accountId,
    generation,
    draftRecipient,
    draftAmountText,
    draftChainId,
    draftIdempotencyKey,
    recipientError,
    amountError,
    chainError,
    parsedAmountUnits,
    isConfirming,
    intents,
    activeIntent,
  ];
}

class TransferBloc extends Bloc<TransferEvent, TransferState> {
  TransferBloc({
    required this.repository,
    String Function()? generateKey,
  }) : _generateKey = generateKey ?? (() => const Uuid().v4()),
       super(TransferState(draftIdempotencyKey: (generateKey ?? (() => const Uuid().v4()))())) {
    on<TransferSessionChanged>(_onSessionChanged, transformer: restartable());
    on<TransferDraftUpdated>(_onDraftUpdated);
    on<TransferConfirmed>(_onConfirmed, transformer: droppable());
    on<TransferNewDraftRequested>(_onNewDraft);
    on<TransferIntentUpdated>(_onIntentUpdated);
    on<TransferRetryRequested>(_onRetryRequested, transformer: droppable());
  }

  final TransferRepository repository;
  final String Function() _generateKey;

  Future<void> _onSessionChanged(
    TransferSessionChanged event,
    Emitter<TransferState> emit,
  ) async {
    if (event.userId == null) {
      emit(
        TransferState(
          generation: event.generation,
          draftIdempotencyKey: _generateKey(),
        ),
      );
      return;
    }

    final userId = event.userId!;
    final intents = await repository.getAllIntents(userId);
    if (emit.isDone) return;

    emit(
      TransferState(
        accountId: userId,
        generation: event.generation,
        draftIdempotencyKey: _generateKey(),
        intents: intents,
      ),
    );
  }

  void _onDraftUpdated(
    TransferDraftUpdated event,
    Emitter<TransferState> emit,
  ) {
    final nextRecipient = event.recipient ?? state.draftRecipient;
    final nextAmount = event.amountText ?? state.draftAmountText;
    final nextChain = event.chainId ?? state.draftChainId;

    final addrRes = nextRecipient.trim().isEmpty
        ? const ValidationResult<String>.err('Recipient address is required')
        : TransferValidator.validateEvmAddress(nextRecipient);
    final amtRes = TransferValidator.validateAmount(nextAmount);
    final chainRes = TransferValidator.validateChainId(nextChain);

    emit(
      state.copyWith(
        draftRecipient: nextRecipient,
        draftAmountText: nextAmount,
        draftChainId: nextChain,
        recipientError: addrRes.error,
        clearRecipientError: addrRes.isValid,
        amountError: amtRes.error,
        clearAmountError: amtRes.isValid,
        chainError: chainRes.error,
        clearChainError: chainRes.isValid,
        parsedAmountUnits: amtRes.value,
        clearParsedAmount: !amtRes.isValid,
      ),
    );
  }

  Future<void> _onConfirmed(
    TransferConfirmed event,
    Emitter<TransferState> emit,
  ) async {
    final userId = state.accountId;
    final gen = state.generation;
    if (userId == null || state.isConfirming || state.activeIntent != null) {
      return;
    }

    final addrRes = TransferValidator.validateEvmAddress(state.draftRecipient);
    final amtRes = TransferValidator.validateAmount(state.draftAmountText);
    final chainRes = TransferValidator.validateChainId(state.draftChainId);

    if (!addrRes.isValid || !amtRes.isValid || !chainRes.isValid) {
      emit(
        state.copyWith(
          recipientError: addrRes.error,
          clearRecipientError: addrRes.isValid,
          amountError: amtRes.error,
          clearAmountError: amtRes.isValid,
          chainError: chainRes.error,
          clearChainError: chainRes.isValid,
        ),
      );
      return;
    }

    emit(state.copyWith(isConfirming: true));
    final intent = await repository.confirmAndQueueIntent(
      accountId: userId,
      recipient: addrRes.value!,
      chainId: chainRes.value!,
      amountUnits: amtRes.value!.toString(),
      idempotencyKey: state.draftIdempotencyKey,
    );

    if (emit.isDone || state.accountId != userId || state.generation != gen) {
      return;
    }

    final updatedList = _upsertInList(state.intents, intent);
    emit(
      state.copyWith(
        isConfirming: false,
        intents: updatedList,
        activeIntent: intent,
        // Rotate key only for the NEXT deliberate transfer draft, never on retry.
        draftIdempotencyKey: _generateKey(),
      ),
    );
  }

  void _onNewDraft(
    TransferNewDraftRequested event,
    Emitter<TransferState> emit,
  ) {
    emit(
      state.copyWith(
        draftRecipient: '',
        draftAmountText: '',
        draftChainId: TransferValidator.requiredChainId,
        draftIdempotencyKey: _generateKey(),
        clearRecipientError: true,
        clearAmountError: true,
        clearChainError: true,
        clearParsedAmount: true,
        clearActiveIntent: true,
      ),
    );
  }

  void _onIntentUpdated(
    TransferIntentUpdated event,
    Emitter<TransferState> emit,
  ) {
    if (event.intent.accountId != state.accountId) return;
    final updatedList = _upsertInList(state.intents, event.intent);
    final nextActive =
        state.activeIntent?.idempotencyKey == event.intent.idempotencyKey
            ? event.intent
            : state.activeIntent;
    emit(state.copyWith(intents: updatedList, activeIntent: nextActive));
  }

  Future<void> _onRetryRequested(
    TransferRetryRequested event,
    Emitter<TransferState> emit,
  ) async {
    if (event.intent.accountId != state.accountId) return;
    await repository.retryIntentManually(event.intent);
  }

  static List<TransferIntent> _upsertInList(
    List<TransferIntent> current,
    TransferIntent next,
  ) {
    final idx = current.indexWhere(
      (e) => e.idempotencyKey == next.idempotencyKey,
    );
    if (idx == -1) {
      return [next, ...current];
    }
    final copy = List<TransferIntent>.from(current);
    copy[idx] = next;
    return copy;
  }
}
