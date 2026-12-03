import 'package:flutter_test/flutter_test.dart';
import 'package:localcart/core/network/api_exception.dart';
import 'package:localcart/features/addresses/presentation/address_form_screen.dart';

void main() {
  // These mirror the backend's zod rules, so most bad input is caught before a request.
  group('AddressValidators', () {
    test('phone accepts 10–13 digits with an optional +', () {
      for (final ok in ['9876500001', '+919876500001', ' 9876500001 ']) {
        expect(AddressValidators.phone(ok), isNull, reason: ok);
      }
      for (final bad in ['', '12345', '98765-00001', '+91 98765 00001', '12345678901234', null]) {
        expect(AddressValidators.phone(bad), isNotNull, reason: '$bad');
      }
    });

    test('pincode is six digits not starting with 0', () {
      expect(AddressValidators.pincode('560034'), isNull);
      for (final bad in ['060034', '56003', '5600345', 'abcdef', '', null]) {
        expect(AddressValidators.pincode(bad), isNotNull, reason: '$bad');
      }
    });

    test('required trims whitespace and enforces a minimum length', () {
      expect(AddressValidators.required('Flat 304', 'the address'), isNull);
      expect(AddressValidators.required('   ', 'the address'), 'Enter the address');
      expect(AddressValidators.required('A', 'the address'), isNotNull);
      expect(AddressValidators.required('A', 'the address', min: 1), isNull);
    });
  });

  group('ApiException.fieldErrors', () {
    test('maps the server VALIDATION_ERROR details to field → message', () {
      const e = ApiException(
        code: 'VALIDATION_ERROR',
        message: 'Invalid request',
        statusCode: 400,
        details: {
          'fields': [
            {'path': 'pincode', 'message': 'Invalid pincode'},
            {'path': 'phone', 'message': 'Invalid phone'},
          ],
        },
      );
      expect(e.fieldErrors, {'pincode': 'Invalid pincode', 'phone': 'Invalid phone'});
    });

    test('is empty for other errors or malformed details', () {
      expect(const ApiException(code: 'NOT_FOUND', message: 'x').fieldErrors, isEmpty);
      expect(const ApiException(code: 'VALIDATION_ERROR', message: 'x', details: {'fields': 'oops'}).fieldErrors, isEmpty);
      expect(
        const ApiException(code: 'VALIDATION_ERROR', message: 'x', details: {
          'fields': [
            'junk',
            {'path': 1, 'message': 'no'},
            {'path': 'city', 'message': 'Required'},
          ],
        }).fieldErrors,
        {'city': 'Required'},
      );
    });
  });
}
