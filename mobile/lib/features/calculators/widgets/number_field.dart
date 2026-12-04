import "package:material_ui/material_ui.dart";
import "package:flutter/services.dart";

class NumberField extends StatelessWidget {
  final String label;
  final String unit;
  final TextEditingController controller;
  final String? Function(String?)? validator;
  final bool allowDecimal;

  const NumberField({
    super.key,
    required this.label,
    required this.unit,
    required this.controller,
    this.validator,
    this.allowDecimal = true,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: TextFormField(
        controller: controller,
        keyboardType:
            TextInputType.numberWithOptions(decimal: allowDecimal, signed: true),
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(r"[0-9.\-]")),
        ],
        decoration: InputDecoration(
          labelText: label,
          suffixText: unit,
          border: const OutlineInputBorder(),
        ),
        validator: validator,
        textDirection: TextDirection.ltr,
      ),
    );
  }
}

double? parseNum(TextEditingController c) {
  final v = double.tryParse(c.text.trim());
  return v;
}
