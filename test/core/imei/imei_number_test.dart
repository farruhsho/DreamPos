// IMEI input check (DB §3.4.6, INVENTORY_LOGIC §4.2): 15 digits + Luhn,
// IMEISV refused, IMEI 2 ≠ IMEI 1, digits only.
import 'package:dreampos/core/registries/error_codes.g.dart';
import 'package:dreampos/domain/errors.dart';
import 'package:dreampos/modules/m04_catalog/domain/phone_specs.dart';
import 'package:dreampos/modules/m06_stock/domain/imei/imei_number.dart';
import 'package:dreampos/modules/m06_stock/domain/imei/imei_rules.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/imei_fixture.dart';

Matcher _refused(String code, [String? text]) => throwsA(isA<BusinessException>()
    .having((e) => e.code, 'code', code)
    .having((e) => e.message, 'message', text == null ? anything : contains(text)));

void main() {
  test('Luhn: known IMEIs pass, a changed digit fails', () {
    for (final s in ['490154203237518', '352099001761481', '356938035643809']) {
      expect(ImeiNumber.luhnValid(s), isTrue, reason: s);
      expect(ImeiNumber.isValid(s), isTrue, reason: s);
    }
    expect(ImeiNumber.isValid('490154203237519'), isFalse);
    expect(ImeiNumber.isValid('352099001761482'), isFalse);
    for (var i = 0; i < 50; i++) {
      expect(ImeiNumber.isValid(imeiOf(i * 7919)), isTrue, reason: imeiOf(i * 7919));
    }
  });

  test('separators are dropped; anything else, a wrong length or check digit is invalid', () {
    expect(ImeiNumber.parse(' 35-209900-176148-1 '), '352099001761481');
    expect(ImeiNumber.parse('35 2099 0017 6148 1'), '352099001761481');
    expect(ImeiNumber.parse('35.209900.176148/1'), '352099001761481');
    expect(ImeiNumber.problemOf(''), ImeiProblem.empty);
    expect(ImeiNumber.problemOf(' - '), ImeiProblem.empty);
    expect(ImeiNumber.problemOf('35209900176148'), ImeiProblem.invalid, reason: '14 digits');
    expect(ImeiNumber.problemOf('352099001761482'), ImeiProblem.invalid, reason: 'check digit');
    expect(ImeiNumber.problemOf('IMEI352099001761481'), ImeiProblem.invalid);
    expect(ImeiNumber.problemOf('35209900176148A'), ImeiProblem.invalid);
    expect(() => ImeiNumber.parse('352099001761482'), _refused(ErrorCodes.imeiInvalid, '352099001761482'));
  });

  test('a 16-digit IMEISV is refused with its own text', () {
    expect(ImeiNumber.problemOf('3520990017614801'), ImeiProblem.imeisv);
    expect(() => ImeiNumber.parse('35 209900 176148 01'), _refused(ErrorCodes.imeiInvalid, 'IMEISV'));
  });

  test('IMEI 2: optional, valid, never the same as IMEI 1; digits only are stored', () {
    expect(ImeiNumber.parsePair('352099001761481'), const ImeiPair('352099001761481'));
    expect(ImeiNumber.parsePair('352099001761481', '  '), const ImeiPair('352099001761481'));
    expect(ImeiNumber.parsePair('352099001761481', '35-693803-564380-9'),
        const ImeiPair('352099001761481', '356938035643809'));
    expect(() => ImeiNumber.parsePair('352099001761481', '35 2099 0017 6148 1'), _refused(ErrorCodes.imeiInvalid));
    expect(() => ImeiNumber.parsePair('352099001761481', '356938035643808'), _refused(ErrorCodes.imeiInvalid));
    expect(const ImeiPair('1', '2').keys, ['1', '2']);
    expect(const ImeiPair('1').keys, ['1']);
  });

  test('last digits for the search: 4..14 digits', () {
    expect(ImeiNumber.suffixQuery('1481'), '1481');
    expect(ImeiNumber.suffixQuery('61 481'), '61481');
    expect(ImeiNumber.suffixQuery('481'), isNull);
    expect(ImeiNumber.suffixQuery('352099001761481'), isNull, reason: 'a whole IMEI is an exact search');
    expect(ImeiNumber.suffixQuery('14a1'), isNull);
  });

  group('the till\'s decision (ImeiRules.atSale)', () {
    test('required: phone shop and the product has IMEI units', () {
      expect(ImeiRules.atSale(phoneShop: true, tracked: true, looksLikePhone: false), ImeiPrompt.required);
      expect(ImeiRules.atSale(phoneShop: true, tracked: true, looksLikePhone: true), ImeiPrompt.required);
    });
    test('offered with «Без IMEI»: phone shop, a phone name, no units yet', () {
      expect(ImeiRules.atSale(phoneShop: true, tracked: false, looksLikePhone: true), ImeiPrompt.offer);
    });
    test('nothing: not a phone shop, or neither tracked nor a phone name', () {
      expect(ImeiRules.atSale(phoneShop: false, tracked: true, looksLikePhone: true), ImeiPrompt.none);
      expect(ImeiRules.atSale(phoneShop: true, tracked: false, looksLikePhone: false), ImeiPrompt.none);
    });
    test('a phone name is one the phone chips wrote (memory / RAM)', () {
      final ru = PhoneSpecLabels(
          gb: (n) => '$n ГБ', tb: (n) => '$n ТБ', ram: (s) => 'ОЗУ $s', color: (c) => c == PhoneColor.black ? 'Чёрный' : c.name);
      expect(ImeiRules.looksLikePhone('iPhone 15, 128 ГБ, Чёрный', [ru]), isTrue);
      expect(ImeiRules.looksLikePhone('Чехол iPhone 15', [ru]), isFalse);
    });
    test('the receipt form only offers (phones may get IMEIs later)', () {
      expect(ImeiRules.atReceipt(phoneShop: true, tracked: true, looksLikePhone: false), ImeiPrompt.offer);
      expect(ImeiRules.atReceipt(phoneShop: true, tracked: false, looksLikePhone: true), ImeiPrompt.offer);
      expect(ImeiRules.atReceipt(phoneShop: true, tracked: false, looksLikePhone: false), ImeiPrompt.none);
      expect(ImeiRules.atReceipt(phoneShop: false, tracked: true, looksLikePhone: true), ImeiPrompt.none);
    });
  });
}
