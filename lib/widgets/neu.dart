import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Soft neumorphism: the same grey as the ground, lifted by a white light above-left and a grey shadow below-right
/// ([NeuDepth.raised]), or sunk into it ([NeuDepth.pressed]). Text and main actions keep full contrast; only the
/// surfaces are soft.
enum NeuDepth { raised, pressed, flat }

List<BoxShadow> neuShadows(double distance) => [
      BoxShadow(color: AppColors.shadowDark, offset: Offset(distance, distance), blurRadius: distance * 2),
      BoxShadow(color: AppColors.shadowLight, offset: Offset(-distance, -distance), blurRadius: distance * 2),
    ];

/// A rounded surface, raised or pressed. With [onTap] it is a button: pressing sinks it while the finger is down.
class NeuBox extends StatefulWidget {
  const NeuBox({
    super.key,
    required this.child,
    this.depth = NeuDepth.raised,
    this.radius = 20,
    this.padding = const EdgeInsets.all(16),
    this.distance = 6,
    this.color,
    this.onTap,
    this.semanticLabel,
  });

  final Widget child;
  final NeuDepth depth;
  final double radius;
  final EdgeInsetsGeometry padding;

  /// How far the light falls: larger for big cards, smaller for chips.
  final double distance;

  /// The ground by default.
  final Color? color;
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  State<NeuBox> createState() => _NeuBoxState();
}

class _NeuBoxState extends State<NeuBox> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final depth = _down ? NeuDepth.pressed : widget.depth;
    final radius = BorderRadius.circular(widget.radius);
    Widget box = AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      padding: widget.padding,
      decoration: BoxDecoration(
        color: widget.color ?? AppColors.surface,
        borderRadius: radius,
        boxShadow: depth == NeuDepth.raised ? neuShadows(widget.distance) : null,
      ),
      foregroundDecoration: depth == NeuDepth.pressed ? _InsetDecoration(radius: radius, distance: widget.distance * 0.7) : null,
      child: widget.child,
    );
    if (widget.onTap == null) return box;
    return Semantics(
      button: true,
      label: widget.semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _down = true),
        onTapUp: (_) => setState(() => _down = false),
        onTapCancel: () => setState(() => _down = false),
        onTap: widget.onTap,
        child: box,
      ),
    );
  }
}

/// Inner shadows, which BoxDecoration cannot draw: a dark edge top-left and a light edge bottom-right inside the shape.
class _InsetDecoration extends Decoration {
  const _InsetDecoration({required this.radius, required this.distance});

  final BorderRadius radius;
  final double distance;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _InsetPainter(radius, distance);
}

class _InsetPainter extends BoxPainter {
  _InsetPainter(this.radius, this.distance);

  final BorderRadius radius;
  final double distance;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final size = configuration.size;
    if (size == null) return;
    final rect = offset & size;
    final rrect = radius.toRRect(rect);
    canvas.save();
    canvas.clipRRect(rrect);
    void edge(Color color, Offset shift) {
      // A thick ring outside the shape, shifted and blurred, shows as a soft shadow just inside the edge.
      final outer = Path()..addRect(rect.inflate(distance * 4));
      final inner = Path()..addRRect(rrect.shift(shift));
      final ring = Path.combine(PathOperation.difference, outer, inner);
      canvas.drawPath(ring, Paint()
        ..color = color
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, distance));
    }

    edge(AppColors.shadowDark, Offset(distance, distance));
    edge(AppColors.shadowLight, Offset(-distance, -distance));
    canvas.restore();
  }
}

/// A pill button. [primary] is filled orange for the one main action on a screen; the rest are raised grey.
class NeuButton extends StatelessWidget {
  const NeuButton({super.key, required this.label, required this.onPressed, this.icon, this.primary = false, this.danger = false, this.busy = false});

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool primary;
  final bool danger;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !busy;
    final fill = danger ? AppColors.error : primary ? AppColors.primary : AppColors.surface;
    final ink = primary || danger ? Colors.white : AppColors.onSurface;
    return Opacity(
      opacity: enabled ? 1 : 0.5,
      child: NeuBox(
        radius: 26,
        distance: 5,
        color: fill,
        depth: enabled ? NeuDepth.raised : NeuDepth.flat,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        onTap: enabled ? onPressed : null,
        semanticLabel: label,
        child: SizedBox(
          height: 50,
          // Inside a Row with no width limit the label takes its natural width; with a limit it shortens with "...".
          child: LayoutBuilder(builder: (context, box) {
            final text = Text(label,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: ink, fontSize: 15, fontWeight: FontWeight.w500));
            return Row(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
              if (busy)
                SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: ink))
              else ...[
                if (icon != null) ...[Icon(icon, size: 20, color: ink), const SizedBox(width: 8)],
                box.hasBoundedWidth ? Flexible(child: text) : text,
              ],
            ]);
          }),
        ),
      ),
    );
  }
}

/// A round icon button, raised.
class NeuIconButton extends StatelessWidget {
  const NeuIconButton({super.key, required this.icon, required this.onPressed, required this.tooltip, this.size = 48, this.badge = false});

  final IconData icon;
  final VoidCallback? onPressed;
  final String tooltip;
  final double size;

  /// A small red dot, for unread notifications.
  final bool badge;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: NeuBox(
        radius: size / 2,
        distance: 4,
        padding: EdgeInsets.zero,
        onTap: onPressed,
        semanticLabel: tooltip,
        child: SizedBox(
          width: size,
          height: size,
          child: Stack(alignment: Alignment.center, children: [
            Icon(icon, size: 22, color: AppColors.onSurface),
            if (badge)
              Positioned(
                top: size * 0.24,
                right: size * 0.26,
                child: Container(width: 8, height: 8, decoration: BoxDecoration(color: AppColors.error, shape: BoxShape.circle)),
              ),
          ]),
        ),
      ),
    );
  }
}

/// A progress bar sunk into the ground, filled orange.
class NeuProgress extends StatelessWidget {
  const NeuProgress({super.key, required this.value, this.height = 10});

  /// 0 to 1.
  final double value;
  final double height;

  @override
  Widget build(BuildContext context) {
    return NeuBox(
      depth: NeuDepth.pressed,
      radius: height / 2,
      distance: 2.5,
      padding: const EdgeInsets.all(2),
      child: Align(
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: value.clamp(0, 1).toDouble(),
          child: Container(
            height: height - 4,
            decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(height)),
          ),
        ),
      ),
    );
  }
}

/// A small heading above a group: "CONTINUE LEARNING".
class NeuLabel extends StatelessWidget {
  const NeuLabel(this.text, {super.key, this.color});

  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) =>
      Text(text.toUpperCase(), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, letterSpacing: 0.5, color: color ?? AppColors.onSurfaceVariant));
}

/// A pressed track with one raised segment for the selected choice, used as tabs.
class NeuSegmented extends StatelessWidget {
  const NeuSegmented({super.key, required this.labels, required this.selected, required this.onChanged});

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return NeuBox(
      depth: NeuDepth.pressed,
      radius: 24,
      padding: const EdgeInsets.all(4),
      child: Row(children: [
        for (var i = 0; i < labels.length; i++)
          Expanded(
            child: NeuBox(
              depth: selected == i ? NeuDepth.raised : NeuDepth.flat,
              radius: 20,
              distance: 3,
              padding: const EdgeInsets.symmetric(vertical: 10),
              semanticLabel: labels[i],
              onTap: () => onChanged(i),
              child: Center(
                child: Text(labels[i],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: selected == i ? AppColors.primaryText : AppColors.onSurfaceVariant,
                    )),
              ),
            ),
          ),
      ]),
    );
  }
}
