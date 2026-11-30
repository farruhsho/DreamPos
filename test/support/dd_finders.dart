// Finders for Dream UI components whose label is not inside the Material
// widget it names.
//
//   import '../../support/dd_finders.dart';
//   await tester.enterText(ddField('Name'), 'Coffee');
//   expect(tester.widget<TextField>(ddField('Name')).enabled, isFalse);
//   await tester.tap(ddField('Barcode', of: find.byType(Dialog)));
//
// `DdTextField` draws its label above the field, so the old
// `find.widgetWithText(TextFormField, label)` no longer matches.
import 'package:dreampos/core/design/components/dd_text_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The [DdTextField] whose `label` equals [label] (optionally below [of]).
Finder ddTextField(String label, {Finder? of}) {
  final Finder f = find.byWidgetPredicate(
    (w) => w is DdTextField && w.label == label,
    description: 'DdTextField labelled "$label"',
  );
  return of == null ? f : find.descendant(of: of, matching: f);
}

/// The [TextField] inside the [DdTextField] labelled [label]: use it with
/// `enterText`, `tap`, `tester.widget<TextField>` and `showKeyboard`.
Finder ddField(String label, {Finder? of}) => find.descendant(
  of: ddTextField(label, of: of),
  matching: find.byType(TextField),
);

/// The [TextFormField] inside the [DdTextField] labelled [label] (for
/// `tester.state<FormFieldState<String>>` and validator checks).
Finder ddFormField(String label, {Finder? of}) => find.descendant(
  of: ddTextField(label, of: of),
  matching: find.byType(TextFormField),
);
