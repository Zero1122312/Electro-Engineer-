import "package:flutter/material.dart";

import "../../../core/l10n/app_strings.dart";
import "../../../core/lighting/luminaire_models.dart";
import "../../../core/visuals/device_illustrations.dart";
import "../../calculators/widgets/number_field.dart";
import "../luminaire_picker_screen.dart";

/// Controllers for the shared room inputs of the lighting screens.
class RoomControllers {
  final length = TextEditingController(text: "6");
  final width = TextEditingController(text: "4");
  final ceiling = TextEditingController(text: "3.2");
  final workplane = TextEditingController(text: "0.8");
  final mf = TextEditingController(text: "0.8");
  final wallMargin = TextEditingController(text: "0.5");
  String reflectance = "70/50/20";

  void dispose() {
    for (final c in [length, width, ceiling, workplane, mf, wallMargin]) {
      c.dispose();
    }
  }
}

String? numValidator(String? v, AppStrings s) {
  if (v == null || v.trim().isEmpty) return s.t("err_required");
  if (double.tryParse(v.trim()) == null) return s.t("err_number");
  return null;
}

List<Widget> buildRoomFields(
  AppStrings s,
  RoomControllers c, {
  required void Function(String) onReflectanceChanged,
  bool showWallMargin = true,
}) {
  return [
    NumberField(
        label: s.t("room_length"),
        unit: "m",
        controller: c.length,
        validator: (v) => numValidator(v, s)),
    NumberField(
        label: s.t("room_width"),
        unit: "m",
        controller: c.width,
        validator: (v) => numValidator(v, s)),
    NumberField(
        label: s.t("ceiling_h"),
        unit: "m",
        controller: c.ceiling,
        validator: (v) => numValidator(v, s)),
    NumberField(
        label: s.t("workplane_h"),
        unit: "m",
        controller: c.workplane,
        validator: (v) => numValidator(v, s)),
    NumberField(
        label: s.t("mf"),
        unit: "",
        controller: c.mf,
        validator: (v) => numValidator(v, s)),
    Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: DropdownButtonFormField<String>(
        value: c.reflectance,
        decoration: InputDecoration(
            labelText: s.t("reflectance"),
            border: const OutlineInputBorder()),
        items: const [
          DropdownMenuItem(value: "70/50/20", child: Text("70/50/20")),
          DropdownMenuItem(value: "50/30/20", child: Text("50/30/20")),
          DropdownMenuItem(value: "30/10/10", child: Text("30/10/10")),
        ],
        onChanged: (v) => onReflectanceChanged(v ?? "70/50/20"),
      ),
    ),
    if (showWallMargin)
      NumberField(
          label: s.t("wall_margin"),
          unit: "m",
          controller: c.wallMargin,
          validator: (v) => numValidator(v, s)),
  ];
}

/// Button-like field that opens the luminaire picker.
class LuminaireField extends StatelessWidget {
  final AppStrings strings;
  final Luminaire? luminaire;
  final ValueChanged<Luminaire> onChanged;

  const LuminaireField({
    super.key,
    required this.strings,
    required this.luminaire,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final s = strings;
    final isArabic = s.t("app_title").contains("المهندس");
    final lum = luminaire;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: InkWell(
        onTap: () async {
          final chosen = await Navigator.of(context).push<Luminaire>(
            MaterialPageRoute(
              builder: (_) => LuminairePickerScreen(selectedId: lum?.id),
            ),
          );
          if (chosen != null) onChanged(chosen);
        },
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: s.t("luminaire"),
            border: const OutlineInputBorder(),
            suffixIcon: const Icon(Icons.arrow_drop_down),
          ),
          child: Row(
            children: [
              if (lum != null) ...[
                LuminaireIllustration.fromLuminaire(
                  lum,
                  size: 38,
                  semanticsLabel: s.t("type_${lum.luminaireType}"),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Text(
                  lum == null
                      ? s.t("luminaire_picker_title")
                      : "${isArabic ? lum.nameAr : lum.nameEn} — ${lum.lumens.toStringAsFixed(0)} lm, ${lum.watts.toStringAsFixed(0)} W",
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
