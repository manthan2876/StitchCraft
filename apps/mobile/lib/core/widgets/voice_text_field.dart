import 'package:material_ui/material_ui.dart';

/// Standard text field matching the StitchCraft flat paper-and-ticket design.
/// Voice input is deferred to a later release per the build document.
class VoiceTextField extends StatefulWidget {
  final String label;
  final String? hint;
  final TextEditingController controller;
  final TextInputType keyboardType;
  final VoidCallback? onMicTap;
  final bool readOnly;
  final String? Function(String?)? validator;
  final int? maxLines;
  final bool isPassword;
  final ValueChanged<String>? onChanged;

  const VoiceTextField({
    super.key,
    required this.label,
    required this.controller,
    this.hint,
    this.keyboardType = TextInputType.text,
    this.onMicTap,
    this.readOnly = false,
    this.validator,
    this.maxLines = 1,
    this.isPassword = false,
    this.onChanged,
  });

  @override
  State<VoiceTextField> createState() => _VoiceTextFieldState();
}

class _VoiceTextFieldState extends State<VoiceTextField> {
  late bool _obscureText;

  @override
  void initState() {
    super.initState();
    _obscureText = widget.isPassword;
  }

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: widget.controller,
      keyboardType: widget.keyboardType,
      readOnly: widget.readOnly,
      validator: widget.validator,
      maxLines: widget.isPassword ? 1 : widget.maxLines,
      obscureText: _obscureText,
      onChanged: widget.onChanged,
      decoration: InputDecoration(
        labelText: widget.label,
        hintText: widget.hint,
        suffixIcon: widget.isPassword
            ? IconButton(
                icon: Icon(
                  _obscureText ? Icons.visibility_off : Icons.visibility,
                ),
                onPressed: () {
                  setState(() => _obscureText = !_obscureText);
                },
              )
            : null,
      ),
    );
  }
}
