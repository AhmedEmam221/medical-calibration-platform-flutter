import 'package:flutter_test/flutter_test.dart';
import 'package:medcalibrate_mobile/api.dart';
import 'package:medcalibrate_mobile/demo.dart';
import 'package:medcalibrate_mobile/model.dart';
import 'package:medcalibrate_mobile/repository.dart';
import 'package:material_ui/material_ui.dart';
import 'package:medcalibrate_mobile/common.dart';
import 'package:medcalibrate_mobile/editor.dart';
import 'package:medcalibrate_mobile/planner.dart';

void main() {
  testWidgets('narrow planner, empty search and navigation', (t) async {
    t.view.physicalSize = const Size(360, 760);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final repo = Repository(
      Api('demo'),
      1,
      {'offline': true},
      (_) async {},
      simulate: true,
    );
    repo.visits['100'] = seed(1)['visits'][0];
    await t.pumpWidget(
      MaterialApp(theme: theme(), home: Planner(repo, 'Maya', (_) {})),
    );
    await t.pumpAndSettle();
    expect(find.textContaining('Patient monitor'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'none');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();
    expect(find.text('No matching visits'), findsOneWidget);
    await t.tap(find.text('Drafts'));
    await t.pumpAndSettle();
    expect(find.textContaining('No drafts'), findsOneWidget);
  });
  testWidgets('200 rows, large text, keyboard and resize preserve draft', (
    t,
  ) async {
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final d = Draft.open(100, 1001);
    d.form['measurements'] = List.generate(200, (_) => <String, dynamic>{});
    final repo = Repository(Api('demo'), 1, {}, (_) async {}, simulate: true);
    await t.pumpWidget(
      MaterialApp(
        theme: theme(),
        builder: (c, w) => MediaQuery(
          data: MediaQuery.of(c)
              .copyWith(textScaler: const TextScaler.linear(1.4)),
          child: w!,
        ),
        home: Editor(repo, d),
      ),
    );
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.text('Measurement 1'),
      350,
      scrollable: find.byType(Scrollable).first,
    );
    final field = find.widgetWithText(TextFormField, 'Measured').first;
    await t.enterText(field, '-0.');
    await t.pumpAndSettle();
    t.view.viewInsets = const FakeViewPadding(bottom: 300);
    t.view.physicalSize = const Size(380, 800);
    await t.pumpAndSettle();
    expect(find.text('-0.'), findsOneWidget);
    expect(t.getBottomLeft(find.text('Save draft')).dy, lessThan(500));
    expect(
      repo.drafts[d.key]['form']['measurements'][0]['measured_value'],
      '-0.',
    );
  });
}
