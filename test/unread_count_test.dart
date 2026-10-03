import 'package:flutter_test/flutter_test.dart';
import 'package:domus_mobile/services/header_service.dart';

Map<String, dynamic> row(String type, [List<Map<String, dynamic>> reads = const []]) =>
    {'id': type, 'type': type, 'notification_reads': reads};

void main() {
  const uid = 'u1';

  test('conta só não lidas e não dispensadas', () {
    final rows = [
      row('budget_warning'),
      row('invoice_due', [{'user_id': uid, 'read_at': 'x', 'dismissed_at': null}]),
      row('account_low_balance', [{'user_id': uid, 'read_at': null, 'dismissed_at': 'x'}]),
    ];
    expect(HeaderService.countUnread(rows, uid, {}), 1);
  });

  test('leitura de outro usuário não conta como minha', () {
    final rows = [
      row('budget_warning', [{'user_id': 'outro', 'read_at': 'x', 'dismissed_at': null}]),
    ];
    expect(HeaderService.countUnread(rows, uid, {}), 1);
  });

  test('tipo desligado nas configurações fica fora do badge', () {
    final rows = [row('budget_warning'), row('invoice_due')];
    expect(HeaderService.countUnread(rows, uid, {'budget_warning': false}), 1);
  });

  test('goal_deadline vem desligado por padrão, ligado se houver override', () {
    final rows = [row('goal_deadline')];
    expect(HeaderService.countUnread(rows, uid, {}), 0);
    expect(HeaderService.countUnread(rows, uid, {'goal_deadline': true}), 1);
  });

  test('lista vazia ou sem reads dá zero/uma', () {
    expect(HeaderService.countUnread([], uid, {}), 0);
    expect(HeaderService.countUnread([{'type': 'x', 'notification_reads': null}], uid, {}), 1);
  });
}
