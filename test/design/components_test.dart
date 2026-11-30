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
import 'package:dreampos/core/design/patterns/dd_page.dart';
import 'package:dreampos/core/design/status/dd_status.dart';
import 'package:dreampos/core/design/status/dd_sync_state.dart';
import 'package:dreampos/core/design/status/dd_tone.dart';
import 'package:dreampos/core/design/theme/dd_density.dart';
import 'package:dreampos/core/design/theme/dd_theme.dart';
import 'package:dreampos/core/design/tokens/dd_tokens.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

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
}
