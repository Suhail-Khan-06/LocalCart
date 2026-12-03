import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/osm_map.dart';
import '../../../core/widgets/states.dart';
import '../../auth/application/session.dart';
import '../application/address_providers.dart';
import '../domain/address.dart';

/// Validation mirrors the backend's zod schema so users see errors before submitting.
abstract final class AddressValidators {
  static String? required(String? v, String field, {int min = 2}) =>
      (v == null || v.trim().length < min) ? 'Enter $field' : null;
  static String? phone(String? v) => RegExp(r'^\+?[0-9]{10,13}$').hasMatch(v?.trim() ?? '') ? null : 'Enter a valid phone number';
  static String? pincode(String? v) => RegExp(r'^[1-9][0-9]{5}$').hasMatch(v?.trim() ?? '') ? null : 'Enter a valid 6-digit PIN code';
}

class AddressFormScreen extends ConsumerStatefulWidget {
  const AddressFormScreen({super.key, this.initial});
  final Address? initial;

  @override
  ConsumerState<AddressFormScreen> createState() => _AddressFormScreenState();
}

class _AddressFormScreenState extends ConsumerState<AddressFormScreen> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.initial?.recipientName ?? ref.read(currentUserProvider).displayName ?? '');
  late final _phone = TextEditingController(text: widget.initial?.phone ?? ref.read(currentUserProvider).phone ?? '');
  late final _line1 = TextEditingController(text: widget.initial?.line1);
  late final _line2 = TextEditingController(text: widget.initial?.line2);
  late final _landmark = TextEditingController(text: widget.initial?.landmark);
  late final _city = TextEditingController(text: widget.initial?.city ?? 'Bengaluru');
  late final _pincode = TextEditingController(text: widget.initial?.pincode);
  late String _label = widget.initial?.label ?? 'Home';
  late bool _makeDefault = widget.initial?.isDefault ?? false;
  bool _saving = false;
  // Validate on submit first, then live, so a fixed field clears its error as the user types.
  bool _submitted = false;
  // Map pin for distance and delivery-radius checks; kept when editing.
  late LatLng? _point = widget.initial?.latitude == null || widget.initial?.longitude == null
      ? null
      : LatLng(widget.initial!.latitude!, widget.initial!.longitude!);
  Map<String, String> _serverErrors = const {};

  bool get _editing => widget.initial != null;

  @override
  void dispose() {
    for (final c in [_name, _phone, _line1, _line2, _landmark, _city, _pincode]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _nullIfBlank(String s) => s.trim().isEmpty ? null : s.trim();

  Future<void> _save() async {
    setState(() {
      _serverErrors = const {};
      _submitted = true;
    });
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    final address = Address(
      id: widget.initial?.id,
      label: _label,
      recipientName: _name.text.trim(),
      phone: _phone.text.trim(),
      line1: _line1.text.trim(),
      line2: _nullIfBlank(_line2.text),
      landmark: _nullIfBlank(_landmark.text),
      city: _city.text.trim(),
      pincode: _pincode.text.trim(),
      latitude: _point?.latitude,
      longitude: _point?.longitude,
      isDefault: _makeDefault,
    );
    try {
      await ref.read(addressesProvider.notifier).save(address);
      if (mounted) context.pop();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _serverErrors = e.fieldErrors);
      showAppSnack(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _field(TextEditingController c, String label, String apiField,
      {String? Function(String?)? validator, TextInputType? keyboard, List<TextInputFormatter>? formatters, TextCapitalization caps = TextCapitalization.words}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.sm),
      child: TextFormField(
        controller: c,
        decoration: InputDecoration(labelText: label, errorText: _serverErrors[apiField]),
        validator: validator,
        keyboardType: keyboard,
        inputFormatters: formatters,
        textCapitalization: caps,
        textInputAction: TextInputAction.next,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_editing ? 'Edit address' : 'New address')),
      body: Form(
        key: _form,
        autovalidateMode: _submitted ? AutovalidateMode.onUserInteraction : AutovalidateMode.disabled,
        child: ListView(
          padding: const EdgeInsets.all(Space.md),
          children: [
            Text('SAVE AS', style: AppText.overline),
            const SizedBox(height: Space.xs),
            Wrap(
              spacing: Space.xs,
              children: [
                for (final l in const ['Home', 'Work', 'Other'])
                  ChoiceChip(
                    label: Text(l),
                    selected: _label == l,
                    onSelected: (_) => setState(() => _label = l),
                    labelStyle: AppText.label.copyWith(color: _label == l ? Colors.white : AppColors.ink),
                  ),
              ],
            ),
            const SizedBox(height: Space.md),
            _field(_line1, 'Flat / house no., building, street', 'line1', validator: (v) => AddressValidators.required(v, 'the address', min: 3)),
            _field(_line2, 'Area / locality (optional)', 'line2'),
            _field(_landmark, 'Landmark (optional)', 'landmark'),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _field(_city, 'City', 'city', validator: (v) => AddressValidators.required(v, 'a city'))),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: _field(_pincode, 'PIN code', 'pincode',
                      validator: AddressValidators.pincode,
                      keyboard: TextInputType.number,
                      formatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)]),
                ),
              ],
            ),
            const SizedBox(height: Space.xs),
            Text('PIN ON MAP', style: AppText.overline),
            const SizedBox(height: Space.xs),
            LocationPicker(initial: _point, onChanged: (p) => _point = p),
            const SizedBox(height: Space.md),
            Text('CONTACT', style: AppText.overline),
            const SizedBox(height: Space.xs),
            _field(_name, 'Recipient name', 'recipient_name', validator: (v) => AddressValidators.required(v, 'a name')),
            _field(_phone, 'Phone number', 'phone',
                validator: AddressValidators.phone,
                keyboard: TextInputType.phone,
                formatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+]')), LengthLimitingTextInputFormatter(14)],
                caps: TextCapitalization.none),
            if (!(widget.initial?.isDefault ?? false))
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Make this my default address'),
                value: _makeDefault,
                onChanged: (v) => setState(() => _makeDefault = v),
              ),
            const SizedBox(height: Space.md),
            PrimaryButton(label: _editing ? 'Save changes' : 'Save address', loading: _saving, onPressed: _save),
          ],
        ),
      ),
    );
  }
}
