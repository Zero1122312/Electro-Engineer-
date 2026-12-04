import "package:material_ui/material_ui.dart";

/// Shared responsive breakpoints for phone / tablet / desktop.
///
/// - narrow: width < [mediumBreakpoint] (phones)
/// - medium: [mediumBreakpoint] <= width < [wideBreakpoint]
///   (tablets, small windows)
/// - wide: width >= [wideBreakpoint] (desktop windows)
/// - extended: width >= [extendedBreakpoint] (large desktop
///   windows; roomy side navigation with labels)
class Responsive {
  Responsive._();

  static const double mediumBreakpoint = 600;
  static const double wideBreakpoint = 1024;
  static const double extendedBreakpoint = 1280;

  static bool isWideWidth(double width) => width >= wideBreakpoint;
  static bool isMediumWidth(double width) =>
      width >= mediumBreakpoint && width < wideBreakpoint;
  static bool isNarrowWidth(double width) => width < mediumBreakpoint;
  static bool isExtendedWidth(double width) => width >= extendedBreakpoint;

  static double widthOf(BuildContext context) =>
      MediaQuery.sizeOf(context).width;

  static bool isWide(BuildContext context) => isWideWidth(widthOf(context));
  static bool isMedium(BuildContext context) => isMediumWidth(widthOf(context));
  static bool isNarrow(BuildContext context) => isNarrowWidth(widthOf(context));
  static bool isExtended(BuildContext context) =>
      isExtendedWidth(widthOf(context));
}
