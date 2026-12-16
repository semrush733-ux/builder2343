import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme.dart';
import '../app/ricons.dart';

/// Text input in the royal style, with a gold icon and an error line.
class RoyalField extends StatefulWidget {
  const RoyalField({
    super.key,
    required this.label,
    required this.icon,
    this.controller,
    this.error,
    this.hint,
    this.password = false,
    this.keyboardType,
    this.textInputAction = TextInputAction.next,
    this.autofillHints,
    this.maxLines = 1,
    this.inputFormatters,
    this.onSubmitted,
    this.onChanged,
  });

  final String label;
  final String icon;
  final TextEditingController? controller;
  final String? error;
  final String? hint;
  final bool password;
  final TextInputType? keyboardType;
  final TextInputAction textInputAction;
  final Iterable<String>? autofillHints;
  final int maxLines;
  final List<TextInputFormatter>? inputFormatters;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;

  @override
  State<RoyalField> createState() => _RoyalFieldState();
}

class _RoyalFieldState extends State<RoyalField> {
  bool _hidden = true;

  @override
  Widget build(BuildContext context) {
    OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: c, width: w),
        );
    return TextField(
      controller: widget.controller,
      obscureText: widget.password && _hidden,
      keyboardType: widget.keyboardType,
      textInputAction: widget.textInputAction,
      autofillHints: widget.autofillHints,
      maxLines: widget.password ? 1 : widget.maxLines,
      minLines: 1,
      inputFormatters: widget.inputFormatters,
      onSubmitted: widget.onSubmitted,
      onChanged: widget.onChanged,
      cursorColor: RoyalColors.gold,
      style: const TextStyle(color: RoyalColors.ink, fontSize: 16, fontWeight: FontWeight.w500),
      decoration: InputDecoration(
        labelText: widget.label,
        hintText: widget.hint,
        errorText: widget.error,
        errorMaxLines: 3,
        filled: true,
        fillColor: RoyalColors.night.withValues(alpha: 0.55),
        labelStyle: const TextStyle(color: RoyalColors.muted),
        floatingLabelStyle: const TextStyle(color: RoyalColors.gold, fontWeight: FontWeight.w600),
        hintStyle: TextStyle(color: RoyalColors.muted.withValues(alpha: 0.6)),
        errorStyle: const TextStyle(color: RoyalColors.danger),
        prefixIcon: RIcon(widget.icon, color: RoyalColors.gold),
        suffixIcon: widget.password
            ? IconButton(
                tooltip: _hidden ? 'Show password' : 'Hide password',
                icon: RIcon(_hidden ? RI.visibility : RI.visibilityOff, color: RoyalColors.muted),
                onPressed: () => setState(() => _hidden = !_hidden),
              )
            : null,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        enabledBorder: border(Colors.white.withValues(alpha: 0.12)),
        focusedBorder: border(RoyalColors.gold, 1.6),
        errorBorder: border(RoyalColors.danger.withValues(alpha: 0.8)),
        focusedErrorBorder: border(RoyalColors.danger, 1.6),
      ),
    );
  }
}
