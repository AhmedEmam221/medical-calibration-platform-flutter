import 'package:integration_test/integration_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medcalibrate_mobile/api.dart';
import 'package:medcalibrate_mobile/model.dart';
import 'package:medcalibrate_mobile/repository.dart';
import 'package:medcalibrate_mobile/vault.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'SQLite, device keys, isolation and pending intent survive reopen',
    (tester) async {
      final vault = await Vault.open();
      final namespace = 'test-$now';
      final scope = '$namespace/demo|1';
      Future<Repository> reopen() async {
        final reopened = await Vault.open();
        return Repository(
          Api('demo'),
          1,
          await reopened.read(scope),
          (s) => reopened.write(scope, s),
          simulate: true,
        );
      }

      final first = await reopen();
      await first.load();
      final d = Draft.open(100, 1000, Report(await first.read('reports/1000')));
      first.state['offline'] = true;
      rows(d.form['measurements']).first.addAll({
        'measured_value': '-0.',
        'tolerance_min': '-2.00',
        'reference_value': '0',
      });
      await first.local(d);
      await vault.db.close();
      final second = await reopen();
      final resumed = Draft(second.drafts[d.key]);
      expect(resumed.j, d.j);
      final check = await Vault.open();
      expect(await check.read('$namespace/demo|2'), isEmpty);
      expect(await check.read('$namespace/live|1'), isEmpty);
      rows(resumed.form['measurements']).first['measured_value'] = '-0.75';
      await expectLater(
        second.sync(resumed, submit: true),
        throwsA(isA<Fault>()),
      );
      await check.db.close();
      final third = await reopen();
      final pending = Draft(third.drafts[d.key]);
      expect(pending.j['intent'], true);
      third.state['offline'] = false;
      await third.sync(pending);
      expect(third.visit(100).report(1000)!['status'], 'SUBMITTED');
      expect(third.drafts, isEmpty);
      await (await Vault.open()).write(scope, {});
    },
  );
}
