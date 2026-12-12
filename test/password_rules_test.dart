import 'package:dawadiya_core/dawadiya_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('كلمة مرور العميل: 4 أرقام تكفي، بس مو السهلة', () {
    expect(clientPasswordProblem('4826'), isNull);
    expect(clientPasswordProblem('482'), isNotNull);
    expect(clientPasswordProblem('1111'), isNotNull);
    expect(clientPasswordProblem('1234'), isNotNull);
    expect(clientPasswordProblem('4321'), isNotNull);
    // رقم العداد أو آخره
    expect(clientPasswordProblem('0015', meterNumber: '90015'), isNotNull);
    expect(clientPasswordProblem('90015', meterNumber: '90015'), isNotNull);
    // آخر 4 من الجوال
    expect(clientPasswordProblem('3456', phone: '777123456'), isNotNull);
    expect(clientPasswordProblem('7391', meterNumber: '90015', phone: '777123456'), isNull);
  });
}
