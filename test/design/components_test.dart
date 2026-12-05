import 'package:dreampos/core/design/components/dd_badge.dart';
import 'package:dreampos/core/design/components/dd_banner.dart';
import 'package:dreampos/core/design/components/dd_button.dart';
import 'package:dreampos/core/design/components/dd_card.dart';
import 'package:dreampos/core/design/components/dd_confirm.dart';
import 'package:dreampos/core/design/components/dd_data_table.dart';
import 'package:dreampos/core/design/components/dd_dialog.dart';
import 'package:dreampos/core/design/components/dd_empty_state.dart';
import 'package:dreampos/core/design/components/dd_icon_button.dart';
import 'package:dreampos/core/design/components/dd_num_pad.dart';
import 'package:dreampos/core/design/components/dd_skeleton.dart';
import 'package:dreampos/core/design/components/dd_stat_card.dart';
import 'package:dreampos/core/design/components/dd_status_pill.dart';
import 'package:dreampos/core/design/components/dd_sync_chip.dart';
import 'package:dreampos/core/design/components/dd_text_field.dart';
import 'package:dreampos/core/design/components/dd_toast.dart';
import 'package:dreampos/core/design/icons/dd_icon.dart';
import 'package:dreampos/core/design/patterns/dd_page.dart';
import 'package:dreampos/core/design/status/dd_status.dart';
import 'package:dreampos/core/design/status/dd_sync_state.dart';
import 'package:dreampos/core/design/status/dd_tone.dart';
import 'package:dreampos/core/design/theme/dd_density.dart';
import 'package:dreampos/core/design/theme/dd_theme.dart';
import 'package:dreampos/core/design/tokens/dd_tokens.g.dart';
import 'package:dreampos/core/design/theme/dd_shadow.dart';
import 'package:dreampos/core/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/dd_finders.dart';

// Test strings are plain ASCII stand-ins: lib/ texts come in as parameters.

Future<void> _setSize(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Widget _app(
  Widget child, {
  Brightness brightness = Brightness.light,
  DdDensity density = DdDensity.desktop,
  bool host = false,
}) => MaterialApp(
  theme: ddTheme(brightness: brightness, density: density),
  builder: host ? (context, c) => DdToastHost(child: c!) : null,
  home: Scaffold(body: child),
);

class _Row {
  const _Row(this.name, this.qty, this.price);

  final String name;
  final String? qty;
  final String? price;
}

Widget _sheet() => SingleChildScrollView(
  padding: const EdgeInsets.all(16),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      const DdPageHeader(
        title: 'Receipts and returns of the main warehouse',
        subtitle: 'All branches',
        actions: <Widget>[
          DdButton(label: 'New receipt', onPressed: _noop, hotkey: 'Ctrl+N'),
          DdButton(
            label: 'Export',
            onPressed: _noop,
            variant: DdButtonVariant.secondary,
          ),
        ],
      ),
      const DdSectionHeader(title: 'Section', subtitle: 'Sub'),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: <Widget>[
          for (final DdButtonVariant v in DdButtonVariant.values)
            DdButton(
              label: v.name,
              onPressed: _noop,
              variant: v,
              icon: Icons.add,
            ),
          const DdButton(label: 'Disabled', onPressed: null),
          const DdButton(label: 'Saving', onPressed: _noop, loading: true),
          const DdIconButton(
            icon: Icons.notifications_none,
            tooltip: 'Notifications',
            onPressed: _noop,
            dot: true,
          ),
          const DdIconButton(
            icon: Icons.more_horiz,
            tooltip: 'More',
            onPressed: _noop,
            outline: true,
          ),
          const DdBadge(label: 'New', tone: DdTone.primary),
          DdBadge.count(120),
          DdStatusPill.status(DdStatus.posted, label: 'Posted'),
          DdStatusPill.status(DdStatus.draft, label: 'Draft', dense: true),
          DdSyncChip.state(DdSyncState.sending, label: 'Sending 3'),
          DdSyncChip.state(DdSyncState.synced, label: 'Synced'),
        ],
      ),
      const SizedBox(height: 12),
      const DdButton(
        label: 'Pay',
        onPressed: _noop,
        size: DdButtonSize.posXl,
        block: true,
        hotkey: 'F12',
      ),
      const SizedBox(height: 12),
      const DdCard(
        title: 'Card title',
        subtitle: 'Card subtitle',
        trailing: Icon(Icons.more_horiz),
        child: Text('Body'),
      ),
      const SizedBox(height: 12),
      const DdStatCard(
        label: 'Revenue',
        value: '1 250 000 000 000',
        unit: 'sum',
        delta: '+12.4 %',
        deltaDirection: DdDeltaDirection.up,
        comparison: 'vs last Friday',
        icon: Icons.payments_outlined,
      ),
      const SizedBox(height: 12),
      const DdStatCard(label: 'Loading', value: '0', loading: true),
      const SizedBox(height: 12),
      const DdBanner(
        title: 'Warning',
        message: 'Subscription payment is overdue; pay before day 7.',
        variant: DdBannerVariant.warning,
        actions: <DdBannerAction>[
          DdBannerAction(label: 'Pay', onPressed: _noop),
        ],
        onDismiss: _noop,
        dismissTooltip: 'Close',
      ),
      const SizedBox(height: 12),
      const DdBanner(
        message: 'No connection since 13:42 - 14 in queue - Details',
        variant: DdBannerVariant.offline,
        strip: true,
        actions: <DdBannerAction>[
          DdBannerAction(label: 'Details', onPressed: _noop),
        ],
      ),
      const SizedBox(height: 12),
      const DdTextField(
        label: 'Name',
        required: true,
        hint: 'Example',
        errorText: 'Enter a name',
      ),
      const SizedBox(height: 12),
      const DdTextField(label: 'Code', mono: true, helper: 'Barcode'),
      const SizedBox(height: 12),
      DdDataTable<_Row>(
        semanticLabel: 'Products',
        columns: <DdColumn<_Row>>[
          DdColumn<_Row>(label: 'Name', text: (r) => r.name, flex: 3),
          DdColumn<_Row>(label: 'Qty', text: (r) => r.qty, numeric: true),
          DdColumn<_Row>(
            label: 'Price, sum',
            text: (r) => r.price,
            numeric: true,
            flex: 2,
          ),
        ],
        rows: const <_Row>[
          _Row('Coffee beans 1 kg', '12', '625 000'),
          _Row('Tea', null, '−349 000'),
        ],
        onRowTap: (_) {},
      ),
      const SizedBox(height: 12),
      const SizedBox(width: 120, child: DdSkeleton.title()),
      const DdEmptyState(
        kind: DdEmptyKind.error,
        title: 'Could not load sales',
        message: 'No connection to the cloud. Changes are saved locally.',
        actionLabel: 'Retry',
        onAction: _noop,
        code: 'Code ERR-M19-202 - license_suspended',
      ),
    ],
  ),
);

void _noop() {}

void main() {
  group('render matrix (no overflow)', () {
    for (final Brightness b in Brightness.values) {
      for (final DdDensity d in <DdDensity>[DdDensity.desktop, DdDensity.pos]) {
        for (final double w in <double>[390, 1024]) {
          testWidgets('${b.name} ${d.name} $w', (tester) async {
            await _setSize(tester, Size(w, 2400));
            await tester.pumpWidget(_app(_sheet(), brightness: b, density: d));
            await tester.pump(const Duration(milliseconds: 100));
            expect(tester.takeException(), isNull);
            expect(find.text('Revenue'), findsOneWidget);
            expect(find.text('99+'), findsOneWidget);
            expect(find.byType(FittedBox), findsNothing);
          });
        }
      }
    }
  });

  testWidgets('semantics roles validate (table, dialog)', (tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await _setSize(tester, const Size(1024, 2400));
    await tester.pumpWidget(_app(_sheet()));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    expect(find.bySemanticsLabel('Products'), findsOneWidget);
    handle.dispose();
  });

  group('DdButton', () {
    testWidgets('built on Material buttons, density heights', (tester) async {
      await tester.pumpWidget(
        _app(
          const Column(
            children: <Widget>[
              DdButton(label: 'P', onPressed: _noop),
              DdButton(
                label: 'S',
                onPressed: _noop,
                variant: DdButtonVariant.secondary,
              ),
              DdButton(
                label: 'G',
                onPressed: _noop,
                variant: DdButtonVariant.ghost,
              ),
              DdButton(label: 'X', onPressed: _noop, size: DdButtonSize.posXl),
            ],
          ),
        ),
      );
      expect(find.byType(FilledButton), findsNWidgets(2));
      expect(find.byType(OutlinedButton), findsOneWidget);
      expect(find.byType(TextButton), findsOneWidget);
      expect(tester.getSize(find.byType(FilledButton).first).height, 36);
      expect(tester.getSize(find.byType(FilledButton).last).height, 72);

      await tester.pumpWidget(
        _app(
          const DdButton(label: 'P', onPressed: _noop),
          density: DdDensity.pos,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(FilledButton)).height, 56);
    });

    testWidgets('loading ignores presses and keeps the label', (tester) async {
      int taps = 0;
      await tester.pumpWidget(
        _app(DdButton(label: 'Save', onPressed: () => taps++, loading: true)),
      );
      await tester.tap(find.text('Save'));
      await tester.pump();
      expect(taps, 0);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });
  });

  group('ddConfirm', () {
    Future<bool?> run(
      WidgetTester tester,
      Future<bool> Function(BuildContext) open,
      Future<void> Function() act,
    ) async {
      bool? result;
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await open(context),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await act();
      await tester.pumpAndSettle();
      return result;
    }

    Future<bool> normal(BuildContext c) => ddConfirm(
      c,
      title: 'Void receipt A-482?',
      message: 'The receipt will be voided.',
      confirmLabel: 'Void',
      cancelLabel: 'Keep',
      level: DdConfirmLevel.danger,
    );

    testWidgets('confirm returns true', (tester) async {
      final bool? r = await run(tester, normal, () async {
        expect(find.byType(AlertDialog), findsOneWidget);
        await tester.tap(find.text('Void'));
      });
      expect(r, isTrue);
    });

    testWidgets('cancel returns false and has initial focus', (tester) async {
      final bool? r = await run(tester, normal, () async {
        final BuildContext? focused =
            FocusManager.instance.primaryFocus?.context;
        expect(focused, isNotNull);
        expect(
          find.descendant(
            of: find.byWidget(focused!.widget),
            matching: find.text('Keep'),
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('Keep'));
      });
      expect(r, isFalse);
    });

    testWidgets('critical needs the exact typed name', (tester) async {
      final bool? r = await run(
        tester,
        (c) => ddConfirm(
          c,
          title: 'Delete branch Registan?',
          confirmLabel: 'Delete',
          cancelLabel: 'Keep',
          level: DdConfirmLevel.critical,
          requireText: 'Registan',
          requireTextLabel: 'Type Registan to confirm',
        ),
        () async {
          FilledButton btn() => tester.widget<FilledButton>(
            find.ancestor(
              of: find.text('Delete'),
              matching: find.byType(FilledButton),
            ),
          );
          expect(btn().onPressed, isNull);
          await tester.enterText(find.byType(TextFormField), 'Regis');
          await tester.pump();
          expect(btn().onPressed, isNull);
          await tester.enterText(find.byType(TextFormField), 'Registan');
          await tester.pump();
          expect(btn().onPressed, isNotNull);
          await tester.tap(find.text('Delete'));
        },
      );
      expect(r, isTrue);
    });

    testWidgets('withReason returns the reason', (tester) async {
      String? reason = 'unset';
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () async => reason = await ddConfirmReason(
                context,
                title: 'Write off?',
                confirmLabel: 'Write off',
                cancelLabel: 'Keep',
                reasonLabel: 'Reason',
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '  damaged ');
      await tester.pump();
      await tester.tap(find.text('Write off'));
      await tester.pumpAndSettle();
      expect(reason, 'damaged');
    });
  });

  group('DdNumPad', () {
    int dots(WidgetTester t, bool f) => t
        .widgetList<DdPinDot>(find.byType(DdPinDot))
        .where((d) => d.filled == f)
        .length;
    int filled(WidgetTester t) => dots(t, true);
    int empty(WidgetTester t) => dots(t, false);

    testWidgets('approver: min 6, dots grow, max 8', (tester) async {
      String? submitted;
      await _setSize(tester, const Size(390, 900));
      await tester.pumpWidget(
        _app(
          DdNumPad.approver(
            doneLabel: 'Done',
            eraseTooltip: 'Erase',
            onSubmitted: (v) => submitted = v,
          ),
          density: DdDensity.pos,
        ),
      );
      expect(filled(tester), 0);
      expect(empty(tester), 6);
      FilledButton done() => tester.widget<FilledButton>(
        find.ancestor(
          of: find.text('Done'),
          matching: find.byType(FilledButton),
        ),
      );
      for (final String d in <String>['1', '2', '3']) {
        await tester.tap(find.text(d));
      }
      await tester.pump();
      expect(filled(tester), 3);
      expect(empty(tester), 3);
      expect(done().onPressed, isNull);
      for (final String d in <String>['4', '5', '6', '7']) {
        await tester.tap(find.text(d));
      }
      await tester.pump();
      expect(filled(tester), 7);
      expect(empty(tester), 0);
      expect(done().onPressed, isNotNull);
      await tester.tap(find.text('8'));
      await tester.tap(find.text('9'));
      await tester.pump();
      expect(filled(tester), 8, reason: 'max length 8');
      await tester.tap(find.byTooltip('Erase'));
      await tester.pump();
      expect(filled(tester), 7);
      await tester.tap(find.text('Done'));
      expect(submitted, '1234567');
      expect(tester.takeException(), isNull);
    });

    testWidgets('pin: default min 4', (tester) async {
      await _setSize(tester, const Size(390, 900));
      await tester.pumpWidget(
        _app(
          DdNumPad(
            doneLabel: 'Done',
            eraseTooltip: 'Erase',
            onSubmitted: (_) {},
          ),
        ),
      );
      expect(empty(tester), 4);
    });
  });

  group('toasts', () {
    testWidgets('stack at most 3, merge identical, auto-dismiss', (
      tester,
    ) async {
      late BuildContext ctx;
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) {
              ctx = context;
              return const SizedBox.expand();
            },
          ),
          host: true,
        ),
      );
      for (int i = 0; i < 5; i++) {
        ddShowToast(ctx, message: 'Toast $i', tone: DdTone.success);
      }
      await tester.pump();
      expect(find.byType(DdToast), findsNWidgets(3));
      expect(find.text('Toast 0'), findsNothing);
      expect(find.text('Toast 4'), findsOneWidget);

      ddShowToast(ctx, message: 'Toast 4', tone: DdTone.success);
      await tester.pump();
      expect(find.text('Toast 4'), findsOneWidget);

      await tester.pump(const Duration(seconds: 5));
      expect(find.byType(DdToast), findsNothing);
    });

    testWidgets('undo action: 8 s and callback', (tester) async {
      late BuildContext ctx;
      int undone = 0;
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) {
              ctx = context;
              return const SizedBox.expand();
            },
          ),
          host: true,
        ),
      );
      ddShowToast(
        ctx,
        message: 'Removed from receipt',
        actionLabel: 'Undo',
        onAction: () => undone++,
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));
      expect(find.text('Undo'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.pump();
      expect(undone, 1);
      expect(find.byType(DdToast), findsNothing);
    });

    testWidgets('without a host uses the root overlay', (tester) async {
      late BuildContext ctx;
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) {
              ctx = context;
              return const SizedBox.expand();
            },
          ),
        ),
      );
      ddShowToast(ctx, message: 'Saved');
      await tester.pump();
      await tester.pump();
      expect(find.text('Saved'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      expect(find.text('Saved'), findsNothing);
    });
  });

  group('showDdDialog', () {
    Future<void> open(WidgetTester tester, double width) async {
      await _setSize(tester, Size(width, 900));
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showDdDialog<void>(
                context: context,
                builder: (_) => const DdDialog(
                  title: 'Edit',
                  closeTooltip: 'Close',
                  actions: <Widget>[
                    DdButton(
                      label: 'Cancel',
                      onPressed: _noop,
                      variant: DdButtonVariant.ghost,
                    ),
                    DdButton(label: 'Save', onPressed: _noop),
                  ],
                  child: DdTextField(label: 'Name'),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('desktop: dialog', (tester) async {
      await open(tester, 1024);
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
      final Finder surface = find
          .descendant(of: find.byType(Dialog), matching: find.byType(Material))
          .first;
      expect(tester.getSize(surface).width, lessThanOrEqualTo(560));
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.text('Edit'), findsNothing);
    });

    testWidgets('phone: bottom sheet', (tester) async {
      await open(tester, 390);
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('Save'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('skeleton is static under reduced motion', (tester) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: _app(const DdSkeleton.block(width: 100, height: 40)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(DdSkeleton), findsOneWidget);
  });

  testWidgets('banner dismiss calls back', (tester) async {
    int dismissed = 0;
    await tester.pumpWidget(
      _app(
        DdBanner(
          message: 'Update available',
          onDismiss: () => dismissed++,
          dismissTooltip: 'Close',
        ),
      ),
    );
    await tester.tap(find.byTooltip('Close'));
    expect(dismissed, 1);
  });

  testWidgets('data table: empty mark and empty state', (tester) async {
    await tester.pumpWidget(
      _app(
        DdDataTable<_Row>(
          columns: <DdColumn<_Row>>[
            DdColumn<_Row>(label: 'Name', text: (r) => r.name),
            DdColumn<_Row>(label: 'Qty', text: (r) => r.qty, numeric: true),
          ],
          rows: const <_Row>[_Row('Tea', null, null)],
        ),
      ),
    );
    expect(find.text('—'), findsOneWidget);

    await tester.pumpWidget(
      _app(
        DdDataTable<_Row>(
          columns: <DdColumn<_Row>>[
            DdColumn<_Row>(label: 'Name', text: (r) => r.name),
          ],
          rows: const <_Row>[],
          empty: const DdEmptyState(
            kind: DdEmptyKind.noResults,
            title: 'Nothing found',
          ),
        ),
      ),
    );
    expect(find.text('Nothing found'), findsOneWidget);
  });

  group('review fixes', () {
    testWidgets('numpad number mode: min 1, long amounts, no leading zeros', (
      tester,
    ) async {
      String? submitted;
      final GlobalKey<DdNumPadState> key = GlobalKey<DdNumPadState>();
      await _setSize(tester, const Size(390, 900));
      await tester.pumpWidget(
        _app(
          DdNumPad(
            key: key,
            mode: DdNumPadMode.number,
            allowDecimal: true,
            doneLabel: 'Done',
            eraseTooltip: 'Erase',
            onSubmitted: (v) => submitted = v,
          ),
          density: DdDensity.pos,
        ),
      );
      await tester.tap(find.text(','));
      await tester.pump();
      expect(key.currentState!.value, '0,');
      key.currentState!.clear();
      await tester.tap(find.text('0'));
      await tester.tap(find.text('0'));
      await tester.tap(find.text('2'));
      await tester.pump();
      expect(key.currentState!.value, '2');
      await tester.tap(find.text('Done'));
      expect(submitted, '2', reason: 'a 1-digit quantity can be submitted');
      key.currentState!.clear();
      for (final String d in '125000000'.split('')) {
        await tester.tap(find.text(d).last);
      }
      await tester.pump();
      expect(key.currentState!.value, '125000000');
    });

    testWidgets('toast close tooltip works under a builder host', (
      tester,
    ) async {
      late BuildContext ctx;
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) {
              ctx = context;
              return const SizedBox.expand();
            },
          ),
          host: true,
        ),
      );
      ddShowToast(ctx, message: 'Saved', closeTooltip: 'Close');
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Close'));
      await tester.pump();
      expect(find.text('Saved'), findsNothing);
    });

    testWidgets('two toasts in one frame without a host share one host', (
      tester,
    ) async {
      late BuildContext ctx;
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) {
              ctx = context;
              return const SizedBox.expand();
            },
          ),
        ),
      );
      ddShowToast(ctx, message: 'A');
      ddShowToast(ctx, message: 'B');
      await tester.pump();
      await tester.pump();
      expect(find.byType(DdToastHost), findsOneWidget);
      expect(find.byType(DdToast), findsNWidgets(2));
      ddShowToast(ctx, message: 'C');
      ddShowToast(ctx, message: 'D');
      await tester.pump();
      expect(find.byType(DdToast), findsNWidgets(3), reason: 'max 3');
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('phone sheet that must not close has no drag handle', (
      tester,
    ) async {
      await _setSize(tester, const Size(390, 900));
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showDdDialog<void>(
                context: context,
                builder: (_) => const DdDialog(
                  title: 'Edit',
                  child: DdTextField(label: 'Name'),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final BottomSheet sheet = tester.widget<BottomSheet>(
        find.byType(BottomSheet),
      );
      expect(sheet.showDragHandle, isFalse);
      expect(sheet.enableDrag, isFalse);
    });

    testWidgets('table colour follows the column, not the sign', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          DdDataTable<_Row>(
            columns: <DdColumn<_Row>>[
              DdColumn<_Row>(
                label: 'Discount',
                text: (r) => r.price,
                numeric: true,
              ),
              DdColumn<_Row>(
                label: 'Refund',
                text: (r) => r.qty,
                numeric: true,
                color: (c, _) => c.moneyNegative,
              ),
            ],
            rows: const <_Row>[_Row('x', '-5', '\u2212250 000')],
          ),
        ),
      );
      final DdColors c = DdColors.light;
      Color? colorOf(String t) => tester.widget<Text>(find.text(t)).style?.color;
      expect(colorOf('\u2212250 000'), c.textPrimary);
      expect(colorOf('-5'), c.moneyNegative);
    });

    testWidgets('page gutter is 40 from 1440', (tester) async {
      late double gutter;
      await _setSize(tester, const Size(1500, 900));
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) {
              gutter = ddPageGutter(context);
              return const SizedBox();
            },
          ),
        ),
      );
      expect(gutter, 40);
    });
  });

  group('DdField / DdTextField frame', () {
    testWidgets('a label ending in " *" draws a danger star once', (tester) async {
      await tester.pumpWidget(
        _app(const Column(children: <Widget>[DdTextField(label: 'Name *', required: true)])),
      );
      final RichText label = tester.widget<RichText>(find.text('Name *', findRichText: true));
      final TextSpan root = label.text as TextSpan;
      final List<InlineSpan> star = (root.children!.first as TextSpan).children!;
      expect(star, hasLength(1));
      final BuildContext ctx = tester.element(find.byType(DdTextField));
      expect((star.single as TextSpan).style!.color, ctx.dd.colors.dangerText);
    });

    testWidgets('counter shares the help row; helperColor; label tap focuses', (tester) async {
      final TextEditingController ctl = TextEditingController(text: 'abc');
      addTearDown(ctl.dispose);
      await tester.pumpWidget(
        _app(
          Column(
            children: <Widget>[
              DdTextField(
                label: 'Code',
                controller: ctl,
                maxLength: 8,
                counterText: null,
                helper: 'Help',
                helperColor: const Color(0xFF123456),
              ),
            ],
          ),
        ),
      );
      expect(find.text('3/8'), findsOneWidget);
      expect(tester.getCenter(find.text('3/8')).dy, tester.getCenter(find.text('Help')).dy);
      expect(tester.widget<Text>(find.text('Help')).style!.color, const Color(0xFF123456));
      ctl.text = 'abcd';
      await tester.pump();
      expect(find.text('4/8'), findsOneWidget);
      await tester.tap(find.text('Code'));
      await tester.pump();
      expect(tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus, isTrue);
    });

    testWidgets('validator error replaces errorText and the help text', (tester) async {
      final GlobalKey<FormState> form = GlobalKey<FormState>();
      await tester.pumpWidget(
        _app(
          Form(
            key: form,
            child: DdTextField(
              label: 'Gift code',
              helper: 'Help',
              errorText: 'Server error',
              validator: (v) => (v ?? '').isEmpty ? 'Required' : null,
            ),
          ),
        ),
      );
      expect(find.text('Server error'), findsOneWidget);
      expect(find.text('Help'), findsNothing);
      form.currentState!.validate();
      await tester.pump();
      expect(find.text('Required'), findsOneWidget);
      expect(find.text('Server error'), findsNothing, reason: 'one error at a time');
      expect(find.text('Help'), findsNothing);
    });

    testWidgets('DdField labels a non-text control for screen readers', (tester) async {
      final SemanticsHandle semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        _app(
          DdField(
            label: 'Category',
            child: DropdownButtonFormField<int>(
              items: const <DropdownMenuItem<int>>[DropdownMenuItem<int>(value: 1, child: Text('One'))],
              onChanged: (_) {},
            ),
          ),
        ),
      );
      expect(find.bySemanticsLabel(RegExp('Category')), findsWidgets);
      semantics.dispose();
    });
  });

  group('DdTextField migration params', () {
    testWidgets('fieldKey, label semantics and the ddField finder', (
      tester,
    ) async {
      final SemanticsHandle semantics = tester.ensureSemantics();
      const Key k = ValueKey<String>('name-field');
      await tester.pumpWidget(
        _app(const DdTextField(fieldKey: k, label: 'Name', required: true)),
      );
      expect(tester.widget(find.byKey(k)), isA<TextFormField>());
      expect(ddField('Name'), findsOneWidget);
      expect(
        find.descendant(of: find.byKey(k), matching: find.byType(TextField)),
        findsOneWidget,
      );
      expect(ddFormField('Name'), findsOneWidget);
      // The label is announced once, on the field, without the asterisk.
      expect(find.bySemanticsLabel('Name'), findsOneWidget);
      final node = tester.getSemantics(find.byType(EditableText));
      expect(node.label, 'Name');
      expect(node.flagsCollection.isTextField, isTrue);
      final TextField inner = tester.widget<TextField>(ddField('Name'));
      expect(inner.decoration!.semanticCounterText, '');
      expect(inner.decoration!.labelText, isNull);
      await tester.enterText(ddField('Name'), 'Coffee');
      expect(find.text('Coffee'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('passes widget params through to the TextField', (
      tester,
    ) async {
      int taps = 0;
      int completes = 0;
      String? submitted;
      final FocusNode node = FocusNode();
      addTearDown(node.dispose);
      await tester.pumpWidget(
        _app(
          DdTextField(
            label: 'Note',
            focusNode: node,
            onTap: () => taps++,
            onEditingComplete: () => completes++,
            onSubmitted: (v) => submitted = v,
            maxLength: 10,
            textCapitalization: TextCapitalization.sentences,
            autofillHints: const <String>[AutofillHints.email],
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.done,
            textAlignVertical: TextAlignVertical.top,
            scrollPadding: const EdgeInsets.all(40),
            style: const TextStyle(fontWeight: FontWeight.w600),
            prefix: const Text('pre'),
            suffix: const Text('suf'),
          ),
        ),
      );
      final TextField f = tester.widget<TextField>(ddField('Note'));
      expect(f.maxLength, 10);
      expect(f.textCapitalization, TextCapitalization.sentences);
      expect(f.autofillHints, <String>[AutofillHints.email]);
      expect(f.autocorrect, isFalse);
      expect(f.enableSuggestions, isFalse);
      expect(f.textAlignVertical, TextAlignVertical.top);
      expect(f.scrollPadding, const EdgeInsets.all(40));
      expect(f.style!.fontWeight, FontWeight.w600);
      expect(f.decoration!.counterText, '');
      expect(f.decoration!.prefix, isNotNull);
      expect(f.decoration!.suffix, isNotNull);
      await tester.tap(ddField('Note'));
      await tester.pump();
      expect(taps, 1);
      expect(node.hasFocus, isTrue);
      await tester.enterText(ddField('Note'), 'abc');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(completes, 1);
      expect(submitted, 'abc');
    });

    testWidgets('minLines / maxLines; counterText null shows the counter', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          const Column(
            children: <Widget>[
              DdTextField(label: 'Comment', minLines: 2, maxLines: 4),
              DdTextField(label: 'Code', maxLength: 8, counterText: null),
            ],
          ),
        ),
      );
      final TextField f = tester.widget<TextField>(ddField('Comment'));
      // minLines is raised to fill the `.dd-textarea` minimum (88 px: three
      // 20 px lines plus padding on desktop); maxLines passes through.
      expect(f.minLines, 3);
      expect(f.maxLines, 4);
      expect(
        tester.getSize(ddField('Comment')).height,
        moreOrLessEquals(DdSizesTokens.controlMd * 2 + DdSpace.s16, epsilon: 0.01),
      );
      expect(find.text('0/8'), findsOneWidget);
    });

    testWidgets('autovalidateMode and validator, onSaved', (tester) async {
      final GlobalKey<FormState> form = GlobalKey<FormState>();
      String? saved;
      await tester.pumpWidget(
        _app(
          Form(
            key: form,
            child: DdTextField(
              label: 'Phone',
              autovalidateMode: AutovalidateMode.onUserInteraction,
              validator: (v) => (v ?? '').length < 3 ? 'Too short' : null,
              onSaved: (v) => saved = v,
            ),
          ),
        ),
      );
      expect(find.text('Too short'), findsNothing);
      await tester.enterText(ddField('Phone'), 'ab');
      await tester.pump();
      expect(find.text('Too short'), findsOneWidget);
      await tester.enterText(ddField('Phone'), 'abcd');
      await tester.pump();
      expect(form.currentState!.validate(), isTrue);
      form.currentState!.save();
      expect(saved, 'abcd');
    });

    testWidgets('dense uses the small control height; expands fills', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          const Column(
            children: <Widget>[
              DdTextField(label: 'Qty', dense: true),
              DdTextField(label: 'Price'),
              SizedBox(height: 120, child: DdTextField(expands: true)),
            ],
          ),
        ),
      );
      expect(tester.getSize(ddField('Qty')).height, DdSizesTokens.controlSm);
      expect(tester.getSize(ddField('Price')).height, DdSizesTokens.controlMd);
      final TextField expanding = tester.widget<TextField>(
        find.byType(TextField).last,
      );
      expect(expanding.expands, isTrue);
      expect(expanding.maxLines, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('helper and error max lines; disabled label', (tester) async {
      await tester.pumpWidget(
        _app(
          const Column(
            children: <Widget>[
              DdTextField(label: 'A', helper: 'help', helperMaxLines: 1),
              DdTextField(label: 'B', errorText: 'bad', errorMaxLines: 2),
              DdTextField(label: 'C', enabled: false),
            ],
          ),
        ),
      );
      expect(tester.widget<Text>(find.text('help')).maxLines, 1);
      expect(tester.widget<Text>(find.text('bad')).maxLines, 2);
      final Text label = tester.widget<Text>(
        find.byWidgetPredicate(
          (w) => w is Text && w.textSpan?.toPlainText() == 'C',
        ),
      );
      expect(label.style!.color, DdColors.light.textDisabled);
    });

    testWidgets('DdField frames another control', (tester) async {
      await tester.pumpWidget(
        _app(
          const DdField(
            label: 'Unit',
            required: true,
            helper: 'Pieces or kg',
            child: SizedBox(height: 36, child: Placeholder()),
          ),
        ),
      );
      expect(find.text('Unit *', findRichText: true), findsOneWidget);
      expect(find.text('Pieces or kg'), findsOneWidget);
    });
  });

  group('review polish', () {
    testWidgets('SearchField heights follow the canvas (32 dense, 36)', (
      tester,
    ) async {
      final TextEditingController text = TextEditingController(text: 'x');
      addTearDown(text.dispose);
      await tester.pumpWidget(
        _app(
          Column(
            children: <Widget>[
              SearchField(onChanged: (_) {}, dense: true, controller: text),
              SearchField(onChanged: (_) {}, hint: 'Find'),
            ],
          ),
        ),
      );
      await tester.pump();
      final Finder fields = find.byType(TextField);
      expect(tester.getSize(fields.at(0)).height, DdSizesTokens.controlSm);
      expect(tester.getSize(fields.at(1)).height, DdSizesTokens.controlMd);
      // The outline is the whole slot, empty or not: the search icon sits
      // in its middle (an empty field once drew a squashed pill at the top
      // of the slot and grew when the clear button came).
      for (var i = 0; i < 2; i++) {
        final Finder icon = find.descendant(of: fields.at(i), matching: find.byType(DdIcon)).first;
        expect(tester.getCenter(icon).dy, closeTo(tester.getCenter(fields.at(i)).dy, 0.5), reason: 'field $i');
        final Finder deco = find.descendant(of: fields.at(i), matching: find.byType(InputDecorator));
        final RenderBox box = tester.renderObject(deco);
        expect(box.size.height, tester.getSize(fields.at(i)).height, reason: 'field $i');
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('DdStatCard phone padding is 12 x 16', (tester) async {
      await _setSize(tester, const Size(390, 800));
      await tester.pumpWidget(
        _app(const DdStatCard(label: 'Revenue', value: '1 000')),
      );
      final Iterable<Padding> paddings = tester.widgetList<Padding>(
        find.descendant(of: find.byType(DdCard), matching: find.byType(Padding)),
      );
      expect(
        paddings.map((p) => p.padding),
        contains(const EdgeInsets.symmetric(vertical: 12, horizontal: 16)),
      );
    });

    test('overlay shadows drop blurred layers under debugDisableShadows', () {
      final bool was = debugDisableShadows;
      debugDisableShadows = true;
      try {
        expect(ddOverlayShadows(DdShadows.light.overlay), isEmpty);
        // The dark theme's 1 px ring has no blur and stays.
        expect(ddOverlayShadows(DdShadows.dark.overlay), hasLength(1));
      } finally {
        debugDisableShadows = was;
      }
      if (!was) {
        expect(
          ddOverlayShadows(DdShadows.light.overlay),
          DdShadows.light.overlay,
        );
      }
    });

    test('input theme: .dd-input borders, no hover fill', () {
      final ThemeData theme = ddTheme(
        brightness: Brightness.light,
        density: DdDensity.desktop,
      );
      final InputDecorationThemeData idt = theme.inputDecorationTheme;
      final DdColors c = DdColors.light;
      expect(idt.enabledBorder, isNull);
      expect(idt.focusedBorder, isNull);
      expect(idt.hoverColor, const Color(0x00000000));
      InputBorder at(Set<WidgetState> s) =>
          WidgetStateProperty.resolveAs<InputBorder?>(idt.border, s)!;
      expect(at(<WidgetState>{}).borderSide.color, c.borderStrong);
      expect(
        at(<WidgetState>{WidgetState.hovered}).borderSide.color,
        c.textTertiary,
      );
      final InputBorder focused = at(<WidgetState>{WidgetState.focused});
      expect(focused.borderSide.color, c.focusRing);
      expect(focused.borderSide.width, 2);
      expect(
        at(<WidgetState>{WidgetState.error}).borderSide.color,
        c.dangerText,
      );
      expect(
        at(<WidgetState>{WidgetState.disabled}).borderSide.color,
        c.borderDefault,
      );
      expect(
        (at(<WidgetState>{}) as OutlineInputBorder).borderRadius,
        DdRadius.borderMd,
      );
    });
  });
}
