import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api.dart';
import '../screens/auth_layout.dart';
import '../widgets/royal_button.dart';
import '../widgets/royal_field.dart';
import 'json.dart';
import 'ui.dart';

enum FieldKind { text, multiline, number, date, toggle, picker, password, phone, email }

/// One field of an [ActionForm].
class FieldSpec {
  const FieldSpec(
    this.key,
    this.label, {
    this.kind = FieldKind.text,
    this.icon = Icons.edit_rounded,
    this.initial = '',
    this.options = const [],
    this.help,
    this.showIf,
  });

  final String key;
  final String label;
  final FieldKind kind;
  final IconData icon;

  /// Starting value ('1' / '' for toggles).
  final String initial;

  /// Choices for pickers: (value, label).
  final List<(String, String)> options;
  final String? help;

  /// Show only when another field has this value: (key, value).
  final (String, String)? showIf;
}

/// A form built from [FieldSpec]s. It sends the values with [onSubmit] and
/// shows field errors from the website. On success it pops with the answer.
class ActionForm extends StatefulWidget {
  const ActionForm({
    super.key,
    required this.fields,
    required this.submitLabel,
    required this.onSubmit,
    this.submitIcon = Icons.check_rounded,
    this.intro,
    this.popOnDone = true,
    this.onDone,
  });

  final List<FieldSpec> fields;
  final String submitLabel;
  final IconData submitIcon;
  final String? intro;
  final Future<Json> Function(Map<String, dynamic> values) onSubmit;
  final bool popOnDone;
  final void Function(Json result)? onDone;

  @override
  State<ActionForm> createState() => _ActionFormState();
}

class _ActionFormState extends State<ActionForm> {
  final Map<String, TextEditingController> _text = {};
  final Map<String, String> _values = {};
  Map<String, String> _errors = {};
  String? _formError;
  bool _busy = false;

  static bool _isText(FieldKind k) =>
      k == FieldKind.text ||
      k == FieldKind.multiline ||
      k == FieldKind.number ||
      k == FieldKind.password ||
      k == FieldKind.phone ||
      k == FieldKind.email;

  @override
  void initState() {
    super.initState();
    for (final f in widget.fields) {
      if (_isText(f.kind)) {
        _text[f.key] = TextEditingController(text: f.initial);
      } else {
        _values[f.key] = f.initial;
      }
    }
  }

  @override
  void dispose() {
    for (final c in _text.values) {
      c.dispose();
    }
    super.dispose();
  }

  String _value(String key) => _text[key]?.text ?? _values[key] ?? '';

  bool _visible(FieldSpec f) => f.showIf == null || _value(f.showIf!.$1) == f.showIf!.$2;

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final out = <String, dynamic>{};
    for (final f in widget.fields) {
      if (!_visible(f)) continue;
      final v = _value(f.key);
      out[f.key] = f.kind == FieldKind.toggle ? (v == '1' ? 1 : 0) : (f.kind == FieldKind.password ? v : v.trim());
    }
    setState(() {
      _busy = true;
      _errors = {};
      _formError = null;
    });
    try {
      final r = await widget.onSubmit(out);
      if (!mounted) return;
      final m = r.s('message');
      if (m.isNotEmpty) toast(context, m);
      widget.onDone?.call(r);
      if (widget.popOnDone && mounted) Navigator.of(context).pop(r);
    } on RoyalApiException catch (e) {
      if (mounted) {
        setState(() {
          _errors = e.errors;
          _formError = e.message;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(FieldSpec f) {
    final error = _errors[f.key];
    switch (f.kind) {
      case FieldKind.toggle:
        return RoyalSwitch(
          label: f.label,
          help: f.help,
          value: _values[f.key] == '1',
          onChanged: (v) => setState(() => _values[f.key] = v ? '1' : ''),
        );
      case FieldKind.date:
        return RoyalDateField(
          label: f.label,
          value: _values[f.key] ?? '',
          error: error,
          onChanged: (v) => setState(() => _values[f.key] = v),
        );
      case FieldKind.picker:
        return RoyalPicker(
          label: f.label,
          icon: f.icon,
          options: f.options,
          value: (_values[f.key] ?? '').isEmpty ? null : _values[f.key],
          error: error,
          onChanged: (v) => setState(() => _values[f.key] = v),
        );
      default:
        final multi = f.kind == FieldKind.multiline;
        return RoyalField(
          controller: _text[f.key],
          label: f.label,
          icon: f.icon,
          hint: f.help,
          error: error,
          password: f.kind == FieldKind.password,
          maxLines: multi ? 4 : 1,
          keyboardType: switch (f.kind) {
            FieldKind.number => TextInputType.number,
            FieldKind.phone => TextInputType.phone,
            FieldKind.email => TextInputType.emailAddress,
            FieldKind.multiline => TextInputType.multiline,
            _ => TextInputType.text,
          },
          textInputAction: multi ? TextInputAction.newline : TextInputAction.next,
          inputFormatters: f.kind == FieldKind.number ? [FilteringTextInputFormatter.digitsOnly] : null,
          onChanged: f.showIf == null ? null : (_) => setState(() {}),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.intro != null) ...[
          Text(widget.intro!, style: const TextStyle(color: Color(0xFFB4BEE6), height: 1.4)),
          const SizedBox(height: 14),
        ],
        if (_formError != null) ...[FormAlert(_formError!), const SizedBox(height: 12)],
        for (final f in widget.fields)
          if (_visible(f)) Padding(padding: const EdgeInsets.only(bottom: 12), child: _field(f)),
        const SizedBox(height: 4),
        RoyalButton(label: widget.submitLabel, icon: widget.submitIcon, loading: _busy, onPressed: _submit),
      ],
    );
  }
}
