import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../data/repositories/transfer_repository.dart';
import '../../../data/workers/history_worker.dart';

abstract class AuthEvent extends Equatable {
  const AuthEvent();
  @override
  List<Object?> get props => [];
}

class AuthRestoreRequested extends AuthEvent {
  const AuthRestoreRequested();
}

class AuthLoginRequested extends AuthEvent {
  const AuthLoginRequested(this.userId);
  final String userId;
  @override
  List<Object?> get props => [userId];
}

class AuthLogoutRequested extends AuthEvent {
  const AuthLogoutRequested();
}

class AuthSessionExpired extends AuthEvent {
  const AuthSessionExpired(this.userId);
  final String userId;
  @override
  List<Object?> get props => [userId];
}

abstract class AuthState extends Equatable {
  const AuthState();
  @override
  List<Object?> get props => [];
}

class AuthInitial extends AuthState {
  const AuthInitial();
}

class AuthAuthenticating extends AuthState {
  const AuthAuthenticating(this.userId);
  final String userId;
  @override
  List<Object?> get props => [userId];
}

/// Authenticated session state. Deliberately contains NO access/refresh tokens.
class AuthAuthenticated extends AuthState {
  const AuthAuthenticated({required this.userId, required this.generation});
  final String userId;
  final int generation;
  @override
  List<Object?> get props => [userId, generation];
}

class AuthUnauthenticated extends AuthState {
  const AuthUnauthenticated({this.message});
  final String? message;
  @override
  List<Object?> get props => [message];
}

class AuthBloc extends Bloc<AuthEvent, AuthState> {
  AuthBloc({
    required this.repository,
    required this.workerManager,
  }) : super(const AuthInitial()) {
    on<AuthRestoreRequested>(_onRestore, transformer: droppable());
    on<AuthLoginRequested>(_onLogin, transformer: restartable());
    on<AuthLogoutRequested>(_onLogout, transformer: droppable());
    on<AuthSessionExpired>(_onExpired, transformer: droppable());
  }

  final TransferRepository repository;
  final HistoryWorkerManager workerManager;

  int _generation = 0;

  int get currentGeneration => _generation;
  String? get currentUserId {
    final s = state;
    return s is AuthAuthenticated ? s.userId : null;
  }

  bool isCurrentSession(String accountId, int generation) {
    final s = state;
    return s is AuthAuthenticated &&
        s.userId == accountId &&
        s.generation == generation;
  }

  Future<void> _onRestore(
    AuthRestoreRequested event,
    Emitter<AuthState> emit,
  ) async {
    final userId = await repository.restoreActiveUserId();
    if (userId == null) {
      emit(const AuthUnauthenticated());
      return;
    }
    _generation++;
    emit(AuthAuthenticated(userId: userId, generation: _generation));
    await repository.startRecoveryForAccount(userId);
  }

  Future<void> _onLogin(
    AuthLoginRequested event,
    Emitter<AuthState> emit,
  ) async {
    final previousUser = currentUserId;
    _generation++;
    final loginGen = _generation;

    await workerManager.cancelActive();
    if (previousUser != null) {
      await repository.logout(previousUser);
    }

    emit(AuthAuthenticating(event.userId));
    try {
      final userId = await repository.login(event.userId);
      if (loginGen != _generation) return;
      emit(AuthAuthenticated(userId: userId, generation: loginGen));
    } catch (e) {
      if (loginGen != _generation) return;
      emit(AuthUnauthenticated(message: 'Sign in failed: $e'));
    }
  }

  Future<void> _onLogout(
    AuthLogoutRequested event,
    Emitter<AuthState> emit,
  ) async {
    final user = currentUserId;
    _generation++;
    await workerManager.cancelActive();
    if (user != null) {
      await repository.logout(user);
    }
    emit(const AuthUnauthenticated());
  }

  Future<void> _onExpired(
    AuthSessionExpired event,
    Emitter<AuthState> emit,
  ) async {
    if (currentUserId != event.userId) return;
    _generation++;
    await workerManager.cancelActive();
    await repository.logout(event.userId);
    emit(
      const AuthUnauthenticated(
        message: 'Session expired. Please sign in again to reconcile.',
      ),
    );
  }

  @override
  Future<void> close() async {
    await workerManager.dispose();
    return super.close();
  }
}
