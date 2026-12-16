import 'package:flutter_pecha/core/error/failures.dart';
import 'package:flutter_pecha/features/auth/domain/entities/auth_credentials.dart';
import 'package:flutter_pecha/features/auth/domain/repositories/auth_repository.dart';
import 'package:flutter_pecha/shared/domain/base_classes/usecase.dart';
import 'package:fpdart/fpdart.dart';

/// Signs in with an email and password.
class LoginWithEmailUseCase
    extends UseCase<AuthCredentials, LoginWithEmailParams> {
  LoginWithEmailUseCase(this._repository);

  final AuthRepository _repository;

  @override
  Future<Either<Failure, AuthCredentials>> call(LoginWithEmailParams params) {
    return _repository.loginWithEmail(
      email: params.email,
      password: params.password,
    );
  }
}

class LoginWithEmailParams {
  const LoginWithEmailParams({required this.email, required this.password});

  final String email;
  final String password;
}

/// Makes an account that signs in with an email and password, and signs in.
class RegisterWithEmailUseCase
    extends UseCase<AuthCredentials, RegisterWithEmailParams> {
  RegisterWithEmailUseCase(this._repository);

  final AuthRepository _repository;

  @override
  Future<Either<Failure, AuthCredentials>> call(
    RegisterWithEmailParams params,
  ) {
    return _repository.registerWithEmail(
      firstName: params.firstName,
      lastName: params.lastName,
      email: params.email,
      password: params.password,
    );
  }
}

class RegisterWithEmailParams {
  const RegisterWithEmailParams({
    required this.firstName,
    this.lastName,
    required this.email,
    required this.password,
  });

  final String firstName;
  final String? lastName;
  final String email;
  final String password;
}

/// Emails a link to set a new password.
class RequestPasswordResetUseCase extends UseCase<void, String> {
  RequestPasswordResetUseCase(this._repository);

  final AuthRepository _repository;

  @override
  Future<Either<Failure, void>> call(String email) {
    return _repository.requestPasswordReset(email);
  }
}
