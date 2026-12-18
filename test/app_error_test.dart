import 'dart:async';

import 'package:control_client/core/feedback.dart';
import 'package:control_client/shared/data/app_errors.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketbase/pocketbase.dart';

ClientException status(int code, [Object? data]) => ClientException(
  statusCode: code,
  response: {'message': 'server text', 'data': ?data},
);

void main() {
  test('toAppError maps every status class and keeps the cause', () {
    final cases = <Object, Matcher>{
      status(0): isA<UnconfirmedError>(),
      status(401): isA<ForbiddenError>(),
      status(403): isA<ForbiddenError>(),
      status(404): isA<StaleError>(),
      status(408): isA<UnconfirmedError>(),
      status(409): isA<StaleError>(),
      status(429): isA<UnconfirmedError>(),
      status(500): isA<UnconfirmedError>(),
      TimeoutException('slow'): isA<UnconfirmedError>(),
    };
    for (final MapEntry(key: input, value: matcher) in cases.entries) {
      final error = toAppError(input);
      expect(error, matcher, reason: '$input');
      expect(error.cause, same(input));
    }
    Object? typeError;
    try {
      (null as dynamic).length;
    } catch (e) {
      typeError = e;
    }
    expect(toAppError(typeError!), isA<UnconfirmedError>());
  });

  test('a 400 carries field codes, never the server message', () {
    final error = toAppError(
      status(400, {
        'nombre_usuario': {'code': 'validation_not_unique', 'message': 'x'},
        'ignored': 'not a map',
      }),
    );
    expect(error, isA<ValidationError>());
    error as ValidationError;
    expect(error.fields, {'nombre_usuario': 'validation_not_unique'});
    expect(error.message, isNull);
    expect(error.toString(), 'AppError(validation)');
    expect(appErrorReason(error), isNot(contains('server text')));
  });

  test('an AppError passes through unchanged', () {
    const error = StaleError();
    expect(identical(toAppError(error), error), isTrue);
  });

  test('definite and code per class', () {
    expect(const ForbiddenError().definite, isTrue);
    expect(const StaleError().definite, isTrue);
    expect(const ValidationError('x').definite, isTrue);
    expect(const UnconfirmedError().definite, isFalse);
    expect(
      [
        const ForbiddenError(),
        const StaleError(),
        const ValidationError('x'),
        const UnconfirmedError(),
      ].map((e) => e.code),
      ['forbidden', 'stale', 'validation', 'unconfirmed'],
    );
  });

  test('failure: definite is "not applied" with its reason, else uncertain', () {
    expect(
      AppFeedback.failure(
        const ValidationError('Revisa el CI.'),
        notApplied: 'No se creó la cuenta.',
      ),
      const AppFeedback.error('No se creó la cuenta. Revisa el CI.'),
    );
    expect(
      AppFeedback.failure(
        const ForbiddenError(),
        notApplied: 'No se guardó.',
        uncertain: 'Comprueba.',
      ),
      const AppFeedback.error(
        'No se guardó. Tu acceso no está verificado o no tienes permiso.',
      ),
    );
    expect(
      AppFeedback.failure(
        const UnconfirmedError(),
        notApplied: 'No se guardó.',
        uncertain: 'Comprueba.',
      ),
      const AppFeedback.uncertain('Comprueba.'),
    );
    expect(
      AppFeedback.failure(StateError('x'), notApplied: 'No se guardó.'),
      const AppFeedback.uncertain(AppFeedback.defaultUncertain),
    );
  });
}
