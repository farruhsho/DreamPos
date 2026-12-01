import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../core/db/database.dart';
import '../../../core/design/design.dart';
import '../../../core/hardware/pdf_fonts.dart';
import '../../../core/providers.dart';
import '../../../core/widgets/widgets.dart';
import '../../../l10n/l10n.dart';
import '../../../modules/m01_tenancy/domain/settings_logic.dart';
import '../settings_providers.dart';
import '../settings_widgets.dart';
import '../../../core/registries/audit_codes.g.dart';

/// «Кассы и устройства».
class DevicesSection extends ConsumerWidget {
  const DevicesSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SectionView(
      title: context.l10n.settingsSecDevices,
      description: context.l10n.settingsDevicesDesc,
      children: const [_RegistersCard(), _ThisDeviceCard(), _PrinterCard(), _ScannerTipsCard()],
    );
  }
}

class _RegistersCard extends ConsumerWidget {
  const _RegistersCard();

  Future<void> _edit(BuildContext context, WidgetRef ref, List<Register> all, [Register? r]) async {
    final result = await showDialog<(String, bool)>(
      context: context,
      builder: (_) => _RegisterDialog(existing: all, register: r),
    );
    if (result == null || !context.mounted) return;
    await runGuarded(
      context,
      () => upsertRegister(
        ref.read(databaseProvider),
        id: r?.id,
        name: result.$1,
        isActive: result.$2,
        userId: currentUserId(ref),
      ),
      success: r == null ? context.l10n.settingsRegisterAdded(result.$1) : context.l10n.settingsRegisterSaved,
    );
  }

  Future<void> _delete(BuildContext context, WidgetRef ref, Register r) async {
    final l = context.l10n;
    final ok = await confirm(
      context,
      title: l.settingsRegisterDeleteTitle(r.name),
      message: l.settingsRegisterDeleteMessage,
      ok: l.commonDelete,
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    final bound = ref.read(deviceRegisterProvider).value == r.id;
    await runGuarded(context, () async {
      await deleteRegister(ref.read(databaseProvider), r, userId: currentUserId(ref));
      if (bound) await ref.read(deviceRegisterProvider.notifier).set(null);
    }, success: context.l10n.settingsRegisterDeleted);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final regs = ref.watch(registersProvider);
    final all = regs.value ?? const <Register>[];
    final deviceId = ref.watch(deviceRegisterProvider).value;
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    return SettingsGroup(
      title: l.settingsRegisters,
      trailing: OutlinedButton.icon(
        onPressed: regs.hasValue ? () => _edit(context, ref, all) : null,
        icon: const DdIcon(DdIcons.plus, size: DdSizesTokens.iconSm),
        label: Text(l.commonAdd),
      ),
      child: SettingsCard(
        child: AsyncView(
          value: regs,
          onRetry: () => ref.invalidate(registersProvider),
          data: (list) => list.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(DdSpace.s20),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SettingsIcon(DdIcons.monitor),
                      const SizedBox(width: DdSpace.s12),
                      Expanded(
                        child: Text(l.settingsNoRegisters, style: dd.type.bodySm.copyWith(color: c.textSecondary)),
                      ),
                    ],
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, r) in list.indexed) ...[
                      if (i > 0) Divider(height: 1, thickness: 1, color: c.borderSubtle),
                      ListTile(
                        contentPadding: const EdgeInsets.fromLTRB(DdSpace.s20, DdSpace.s4, DdSpace.s8, DdSpace.s4),
                        leading: _RegisterCode(r.name, active: r.isActive),
                        title: Text(
                          r.name,
                          style: dd.type.bodyStrong.copyWith(color: r.isActive ? c.textPrimary : c.textTertiary),
                        ),
                        subtitle: r.isActive && r.id != deviceId
                            ? null
                            : Padding(
                                padding: const EdgeInsets.only(top: DdSpace.s4),
                                child: Wrap(
                                  spacing: DdSpace.s8,
                                  runSpacing: DdSpace.s4,
                                  children: [
                                    if (!r.isActive)
                                      DdStatusPill(label: l.settingsRegisterDisabled, tone: DdTone.warning),
                                    if (r.id == deviceId)
                                      DdStatusPill(label: l.settingsThisDevice, tone: DdTone.success),
                                  ],
                                ),
                              ),
                        onTap: () => _edit(context, ref, list, r),
                        trailing: PopupMenuButton<String>(
                          tooltip: l.commonActions,
                          icon: const DdIcon(DdIcons.moreHorizontal),
                          onSelected: (v) => switch (v) {
                            'edit' => _edit(context, ref, list, r),
                            _ => _delete(context, ref, r),
                          },
                          itemBuilder: (_) => [
                            PopupMenuItem(value: 'edit', child: SettingsMenuRow(DdIcons.pencil, l.commonEdit)),
                            const PopupMenuDivider(),
                            PopupMenuItem(
                              value: 'delete',
                              child: SettingsMenuRow(DdIcons.trash, l.commonDelete, danger: true),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
        ),
      ),
    );
  }
}

/// `set-badge-code`: first letter of the register on surface-2.
class _RegisterCode extends StatelessWidget {
  const _RegisterCode(this.name, {required this.active});
  final String name;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final letter = name.trim().isEmpty ? '#' : name.trim().characters.first.toUpperCase();
    return Container(
      width: DdSizesTokens.avatarMd,
      height: DdSizesTokens.avatarMd,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: dd.colors.surface2,
        borderRadius: DdRadius.borderSm,
        border: Border.all(color: dd.colors.borderDefault),
      ),
      child: Text(
        letter,
        style: dd.type.mono.copyWith(
          color: active ? dd.colors.textPrimary : dd.colors.textTertiary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _RegisterDialog extends StatefulWidget {
  const _RegisterDialog({required this.existing, this.register});
  final List<Register> existing;
  final Register? register;

  @override
  State<_RegisterDialog> createState() => _RegisterDialogState();
}

class _RegisterDialogState extends State<_RegisterDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(
    text: widget.register?.name ?? L.current.settingsRegisterDefaultName('${widget.existing.length + 1}'),
  );
  late bool _active = widget.register?.isActive ?? true;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_form.currentState!.validate()) return;
    Navigator.pop(context, (_name.text.trim(), _active));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Row(
      children: [
        const SettingsIcon(DdIcons.monitor, tone: DdTone.primary, size: DdSizesTokens.avatarMd),
        const SizedBox(width: DdSpace.s12),
        Expanded(
          child: Text(widget.register == null ? context.l10n.settingsNewRegister : context.l10n.settingsRegister),
        ),
      ],
    ),
    content: SizedBox(
      width: 380,
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DdTextField(
              controller: _name,
              autofocus: true,
              label: context.l10n.commonName,
              hint: context.l10n.settingsRegisterNameHint,
              validator: (v) => validateRegisterName(v, widget.existing, selfId: widget.register?.id),
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: DdSpace.s12),
            SettingsSwitchTile(
              padding: EdgeInsets.zero,
              title: context.l10n.settingsRegisterActive,
              subtitle: context.l10n.settingsRegisterActiveHint,
              value: _active,
              onChanged: (v) => setState(() => _active = v),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: Text(context.l10n.commonCancel)),
      FilledButton(onPressed: _submit, child: Text(context.l10n.commonSave)),
    ],
  );
}

class _ThisDeviceCard extends ConsumerWidget {
  const _ThisDeviceCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final regs = ref.watch(registersProvider).value ?? const <Register>[];
    final device = ref.watch(deviceRegisterProvider);
    final active = regs.where((r) => r.isActive).toList();
    final current = device.value;
    final valid = active.any((r) => r.id == current);
    final l = context.l10n;
    return SettingsGroup(
      title: l.settingsThisDevice,
      description: l.settingsThisDeviceHint,
      child: SettingsCard(
        padding: const EdgeInsets.all(DdSpace.s20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (device.isLoading)
              const LinearProgressIndicator()
            else if (active.isEmpty)
              InfoBanner(text: l.settingsAddRegisterFirst)
            else
              NarrowField(
                maxWidth: 480,
                child: DdField(
                  label: l.settingsDeviceRegister,
                  child: DropdownButtonFormField<String>(
                    key: ValueKey('device-$current-${active.length}'),
                    initialValue: valid ? current : null,
                    hint: Text(l.settingsNotSelected),
                    items: [for (final r in active) DropdownMenuItem(value: r.id, child: Text(r.name))],
                    onChanged: (id) => runGuarded(context, () async {
                      await ref.read(deviceRegisterProvider.notifier).set(id);
                      await ref
                          .read(databaseProvider)
                          .audit(AuditCodes.registerBindDevice, userId: currentUserId(ref), entity: 'registers', entityId: id);
                    }, success: l.settingsDeviceRegisterSet),
                  ),
                ),
              ),
            if (current != null && !valid && active.isNotEmpty) ...[
              const SizedBox(height: DdSpace.s8),
              InfoBanner(tone: DdTone.warning, lucide: DdIcons.alertTriangle, text: l.settingsDeviceRegisterGone),
            ],
          ],
        ),
      ),
    );
  }
}

/// Point size of the «not fiscal» line in the test receipt PDF.
const double _pdfSmallPt = 7;

/// Builds a short test receipt PDF (also used by tests).
Future<Uint8List> buildTestReceiptPdf(Map<String, String> settings, {DateTime? now}) async {
  final widthMm = settings[SettingKeys.receiptWidthMm] == '58' ? 58.0 : 80.0;
  final font = await PdfFonts.mono();
  final rl = L.forReceipt(settings);
  final text = sampleReceiptText(
    settings,
    width: receiptCharsForWidth(settings[SettingKeys.receiptWidthMm]),
    now: now,
    title: L.printable(rl.settingsTestPrintTitle),
  );
  final doc = pw.Document();
  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat(widthMm * PdfPageFormat.mm, double.infinity, marginAll: 3 * PdfPageFormat.mm),
      build: (_) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            text,
            style: pw.TextStyle(font: font, fontSize: widthMm >= 80 ? 8 : 7),
          ),
          pw.Text(
            L.printable(rl.settingsNotFiscal),
            style: pw.TextStyle(font: font, fontSize: _pdfSmallPt),
          ),
        ],
      ),
    ),
  );
  return doc.save();
}

class _PrinterCard extends ConsumerStatefulWidget {
  const _PrinterCard();

  @override
  ConsumerState<_PrinterCard> createState() => _PrinterCardState();
}

class _PrinterCardState extends ConsumerState<_PrinterCard> {
  bool _busy = false;

  Future<void> _print() async {
    final settings = ref.read(settingsProvider).value ?? const {};
    final widthMm = settings[SettingKeys.receiptWidthMm] == '58' ? 58.0 : 80.0;
    setState(() => _busy = true);
    await runGuarded(context, () async {
      await Printing.layoutPdf(
        name: context.l10n.settingsTestReceiptJob,
        format: PdfPageFormat(widthMm * PdfPageFormat.mm, double.infinity),
        onLayout: (_) => buildTestReceiptPdf(settings),
      );
    });
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final w = ref.watch(settingProvider(SettingKeys.receiptWidthMm)) == '58' ? '58' : '80';
    final l = context.l10n;
    return SettingsGroup(
      title: l.settingsPrinter,
      child: TileCard(
        children: [
          SettingRow(
            title: l.settingsTestReceiptJob,
            help: l.settingsPrinterHint(w),
            control: OutlinedButton.icon(
              onPressed: _busy ? null : _print,
              icon: _busy
                  ? const SizedBox.square(
                      dimension: DdSizesTokens.iconSm,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const DdIcon(DdIcons.printer, size: DdSizesTokens.iconSm),
              label: Text(l.settingsPrintTest),
            ),
          ),
          // Browser build: no direct printing, the print dialog of the
          // browser chooses the printer and the margins.
          if (kIsWeb) InfoBanner(lucide: DdIcons.info, tone: DdTone.info, text: l.webPrintHint),
        ],
      ),
    );
  }
}

class _ScannerTipsCard extends StatelessWidget {
  const _ScannerTipsCard();

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final tips = [
      l.settingsScannerTip1,
      l.settingsScannerTip2,
      l.settingsScannerTip3,
      l.settingsScannerTip4,
      l.settingsScannerTip5,
    ];
    return SettingsGroup(
      title: l.settingsScanner,
      child: SettingsCard(padding: const EdgeInsets.all(DdSpace.s20), child: SettingsSteps(tips)),
    );
  }
}
