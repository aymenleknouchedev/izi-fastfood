import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../core/art.dart';
import '../core/theme.dart';
import '../core/i18n.dart';

/// Touch target that sinks a little while pressed. Never takes keyboard focus,
/// so a scanner's Enter cannot "press" it.
class Tap extends StatefulWidget {
  const Tap({super.key, required this.onTap, required this.child, this.onLongPress});
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Widget child;

  @override
  State<Tap> createState() => _TapState();
}

class _TapState extends State<Tap> {
  bool _down = false;

  void _set(bool v) {
    if (mounted && _down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: widget.onTap,
    onLongPress: widget.onLongPress,
    onTapDown: widget.onTap == null ? null : (_) => _set(true),
    onTapUp: (_) => _set(false),
    onTapCancel: () => _set(false),
    child: Transform.translate(offset: Offset(0, _down ? 3 : 0), child: widget.child),
  );
}

class Btn extends StatelessWidget {
  const Btn({
    super.key,
    this.label,
    this.icon,
    required this.onTap,
    this.color = C.card,
    this.fg = C.ink,
    this.border = C.line,
    this.height = 64,
    this.width,
    this.size = 18,
    this.radius = 18,
  });

  final String? label;
  final IconData? icon;
  final VoidCallback? onTap;
  final Color color;
  final Color fg;
  final Color border;
  final double height;
  final double? width;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final on = onTap != null;
    final text = on ? fg : C.muted;
    return Tap(
      onTap: onTap,
      child: Container(
        height: height,
        width: width,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: on ? color : C.line,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: on ? border : C.line, width: 1.5),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) Icon(icon, size: size + 8, color: text),
            if (icon != null && label != null) const SizedBox(width: 8),
            if (label != null)
              Flexible(
                child: Text(
                  label!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ts(size, color: text),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

BoxDecoration cardBox({Color color = C.card, double radius = 20, bool raised = false}) => BoxDecoration(
  color: color,
  borderRadius: BorderRadius.circular(radius),
  border: Border.all(color: C.line),
  boxShadow: raised ? const [BoxShadow(color: C.line, offset: Offset(0, 4))] : null,
);

class ProductArt extends StatelessWidget {
  const ProductArt(this.art, {super.key, this.size = 58});
  final String art;
  final double size;

  @override
  Widget build(BuildContext context) =>
      SvgPicture.string(productArt[art] ?? productArt['box']!, width: size, height: size);
}

class ArtBox extends StatelessWidget {
  const ArtBox(this.art, {super.key, this.size = 72});
  final String art;
  final double size;

  @override
  Widget build(BuildContext context) => art.isEmpty
      ? const SizedBox.shrink()
      : Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: tintOf(art), borderRadius: BorderRadius.circular(size * .24)),
          child: ProductArt(art, size: size * .78),
        );
}

/// A number or short text that opens a pad or keyboard when touched.
class ValueBox extends StatelessWidget {
  const ValueBox(this.label, this.value, {super.key, required this.onTap, this.on = false});
  final String label;
  final String value;
  final VoidCallback onTap;
  final bool on;

  @override
  Widget build(BuildContext context) => Tap(
    onTap: onTap,
    child: Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: C.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: on ? C.brand : C.line, width: on ? 2.5 : 1.5),
      ),
      child: Row(
        children: [
          Text(label, style: ts(15, color: C.muted)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              value.isEmpty ? '—' : value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: ts(21, w: FontWeight.w800),
            ),
          ),
        ],
      ),
    ),
  );
}

class CheckRow extends StatelessWidget {
  const CheckRow(this.label, this.value, {super.key, required this.onTap, this.height = 60});
  final String label;
  final bool value;
  final VoidCallback onTap;
  final double height;

  @override
  Widget build(BuildContext context) => Btn(
    label: label,
    icon: value ? Icons.check_box : Icons.check_box_outline_blank,
    color: value ? C.tag : C.card,
    height: height,
    size: 17,
    onTap: onTap,
  );
}

/// Full page header with a way back to selling.
class PageHeader extends StatelessWidget {
  const PageHeader(this.title, {super.key, this.actions = const []});
  final String title;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => BarcodeListener(
    onPress: (k) {
      if (k == PhysicalKeyboardKey.escape) Navigator.maybePop(context);
    },
    child: Row(
      children: [
        Btn(label: tr('رجوع للبيع', 'Retour'), icon: Icons.arrow_back, width: 200, onTap: () => Navigator.pop(context)),
        const SizedBox(width: 14),
        Expanded(
          child: Text(title, maxLines: 1, style: ts(26, w: FontWeight.w800)),
        ),
        for (final a in actions) ...[const SizedBox(width: 10), a],
      ],
    ),
  );
}

void toast(BuildContext context, String message, {bool error = false}) => ScaffoldMessenger.of(context)
  ..clearSnackBars()
  ..showSnackBar(
    SnackBar(
      content: Text(
        message,
        textAlign: TextAlign.center,
        style: ts(18, color: Colors.white),
      ),
      backgroundColor: error ? C.red : C.ink,
      behavior: SnackBarBehavior.floating,
      margin: const EdgeInsetsDirectional.fromSTEB(120, 0, 460, 140),
      duration: const Duration(seconds: 3),
    ),
  );

/// 3 x 4 number pad. Keys are 0-9, "00" and "⌫".
class NumPad extends StatelessWidget {
  const NumPad({super.key, required this.onKey, this.doubleZero = true, this.decimal = false});

  /// Whether the keyboard's decimal point means anything here.
  final bool decimal;
  final ValueChanged<String> onKey;
  final bool doubleZero;

  @override
  Widget build(BuildContext context) {
    final rows = [
      ['7', '8', '9'],
      ['4', '5', '6'],
      ['1', '2', '3'],
      [doubleZero ? '00' : 'C', '0', '⌫'],
    ];
    return BarcodeListener(
      onChar: (c) {
        if (int.tryParse(c) != null) onKey(c);
      },
      onPress: (k) {
        if (k == PhysicalKeyboardKey.backspace) onKey('⌫');
        if (k == PhysicalKeyboardKey.delete) onKey('C');
        if (decimal && (k == PhysicalKeyboardKey.numpadDecimal || k == PhysicalKeyboardKey.period)) onKey('.');
      },
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          children: [
            for (final (i, row) in rows.indexed) ...[
              if (i > 0) const SizedBox(height: 10),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (j, k) in row.indexed) ...[
                      if (j > 0) const SizedBox(width: 10),
                      Expanded(
                        child: Tap(
                          onTap: () => onKey(k),
                          child: Container(
                            key: ValueKey('key $k'),
                            alignment: Alignment.center,
                            decoration: cardBox(radius: 18, raised: true),
                            child: k == '⌫'
                                ? const Icon(Icons.backspace_outlined, size: 30, color: C.ink)
                                : Text(k, style: ts(30, w: FontWeight.w800, height: 1.1)),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Applies a number pad key to a string of digits.
String typeDigit(String value, String key, {int max = 7}) {
  if (key == 'C') return '';
  if (key == '⌫') return value.isEmpty ? '' : value.substring(0, value.length - 1);
  final next = value + key;
  if (next.length > max) return value;
  return value.isEmpty && next.startsWith('0') ? '' : next;
}

/// On-screen keyboard: the shop computer is used by touch. Arabic or French
/// letters, starting with the app's language; one key switches.
class ArabicKeyboard extends StatefulWidget {
  const ArabicKeyboard({super.key, required this.controller, this.onChanged});
  final TextEditingController controller;
  final VoidCallback? onChanged;

  @override
  State<ArabicKeyboard> createState() => _ArabicKeyboardState();
}

class _ArabicKeyboardState extends State<ArabicKeyboard> {
  static const _arabic = ['1234567890', 'ضصثقفغعهخحجد', 'شسيبلاتنمكطذ', 'ئءؤرىةوزظأإآ'];
  static const _latin = ['1234567890', 'azertyuiop', 'qsdfghjklm', 'wxcvbnéèàç'];
  late bool latin = lang == 'fr';

  TextEditingController get controller => widget.controller;

  void _set(String v) {
    controller.value = TextEditingValue(
      text: v,
      selection: TextSelection.collapsed(offset: v.length),
    );
    widget.onChanged?.call();
  }

  /// A French name starts with a capital letter.
  void _type(String ch) => _set(controller.text.isEmpty ? ch.toUpperCase() : controller.text + ch);

  Widget _key(String label, VoidCallback onTap, {int flex = 1, Color color = C.card, IconData? icon}) => Expanded(
    flex: flex,
    child: Padding(
      padding: const EdgeInsets.all(3),
      child: Tap(
        onTap: onTap,
        child: Container(
          alignment: Alignment.center,
          decoration: cardBox(color: color, radius: 12),
          child: icon != null
              ? Icon(icon, size: 28)
              : Text(label, maxLines: 1, overflow: TextOverflow.fade, style: ts(24, height: 1.2)),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final row in latin ? _latin : _arabic)
        Expanded(
          child: Row(
            // Digits and French letters read from the left, like any keyboard.
            textDirection: latin || row.startsWith('1') ? TextDirection.ltr : TextDirection.rtl,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [for (final ch in row.split('')) _key(ch, () => _type(ch))],
          ),
        ),
      Expanded(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _key(tr('مسح الكل', 'Tout effacer'), () => _set(''), flex: 2, color: C.line),
            _key(latin ? 'عربي' : 'ABC', () => setState(() => latin = !latin), flex: 2, color: C.selected),
            _key(tr('مسافة', 'Espace'), () => _set('${controller.text} '), flex: 4),
            _key('.', () => _set('${controller.text}.')),
            _key(
              '',
              () {
                final t = controller.text;
                if (t.isNotEmpty) _set(t.substring(0, t.length - 1));
              },
              flex: 3,
              color: C.line,
              icon: Icons.backspace_outlined,
            ),
          ],
        ),
      ),
    ],
  );
}

class BarcodeListener extends StatefulWidget {
  const BarcodeListener({
    super.key,
    this.onCode,
    this.onChar,
    this.onEnter,
    this.onPress,
    this.home = false,
    required this.child,
  });

  /// Set on the sale screen. A scan made on a page or popup with no use for it
  /// (settings, analytics…) closes them and sells the product.
  final bool home;

  /// A code that arrived at scanner speed.
  final ValueChanged<String>? onCode;

  /// Every digit or letter, as it comes.
  final ValueChanged<String>? onChar;

  /// Enter pressed by a person, never the one ending a scan.
  final VoidCallback? onEnter;

  /// Any other key.
  final ValueChanged<PhysicalKeyboardKey>? onPress;
  final Widget child;

  @override
  State<BarcodeListener> createState() => _BarcodeListenerState();
}

class _BarcodeListenerState extends State<BarcodeListener> {
  /// Scanners type far faster than this; people do not.
  static const _burst = Duration(milliseconds: 80);

  /// Some scanners pause a little before their Enter.
  static const _enterWait = Duration(milliseconds: 400);
  static final Map<PhysicalKeyboardKey, String> _chars = _buildChars();

  static Map<PhysicalKeyboardKey, String> _buildChars() {
    const digits = [
      PhysicalKeyboardKey.digit0, PhysicalKeyboardKey.digit1, PhysicalKeyboardKey.digit2,
      PhysicalKeyboardKey.digit3, PhysicalKeyboardKey.digit4, PhysicalKeyboardKey.digit5,
      PhysicalKeyboardKey.digit6, PhysicalKeyboardKey.digit7, PhysicalKeyboardKey.digit8,
      PhysicalKeyboardKey.digit9, //
    ];
    const pad = [
      PhysicalKeyboardKey.numpad0, PhysicalKeyboardKey.numpad1, PhysicalKeyboardKey.numpad2,
      PhysicalKeyboardKey.numpad3, PhysicalKeyboardKey.numpad4, PhysicalKeyboardKey.numpad5,
      PhysicalKeyboardKey.numpad6, PhysicalKeyboardKey.numpad7, PhysicalKeyboardKey.numpad8,
      PhysicalKeyboardKey.numpad9, //
    ];
    return {
      for (var i = 0; i < 10; i++) ...{digits[i]: '$i', pad[i]: '$i'},
      // USB usage ids of A..Z are consecutive.
      for (var i = 0; i < 26; i++)
        PhysicalKeyboardKey.findKeyByCode(PhysicalKeyboardKey.keyA.usbHidUsage + i)!: String.fromCharCode(65 + i),
    };
  }

  /// Everything on screen or underneath that takes scans.
  static final _scanners = <_BarcodeListenerState>{};

  final _buffer = StringBuffer();
  Duration _last = Duration.zero;

  @override
  void initState() {
    super.initState();
    if (widget.onCode != null) _scanners.add(this);
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    _scanners.remove(this);
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  bool _onKey(KeyEvent e) {
    if (e is! KeyDownEvent || !mounted) return false;
    final front = ModalRoute.of(context)?.isCurrent ?? true;
    // Behind other pages, only the sale screen listens, and only if none of them wants scans.
    if (!front && !(widget.home && _scanners.length == 1)) return false;
    final key = e.physicalKey;
    if (key == PhysicalKeyboardKey.enter || key == PhysicalKeyboardKey.numpadEnter) {
      final code = _buffer.toString();
      _buffer.clear();
      if (code.length >= 3 && e.timeStamp - _last <= _enterWait) {
        if (!front) {
          // After this key has been handled, so nothing closes twice.
          scheduleMicrotask(() {
            if (!mounted) return;
            Navigator.of(context).popUntil((r) => r.isFirst);
            widget.onCode?.call(code);
          });
        } else {
          widget.onCode?.call(code);
        }
        return widget.onCode != null;
      }
      if (!front) return false;
      widget.onEnter?.call();
      return widget.onEnter != null;
    }
    final ch = _chars[key];
    if (ch == null) {
      if (front) widget.onPress?.call(key);
      return false;
    }
    if (e.timeStamp - _last > _burst) _buffer.clear();
    _last = e.timeStamp;
    _buffer.write(ch);
    if (front) widget.onChar?.call(ch);
    return false;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

Future<T?> showModal<T>(BuildContext context, {required double width, double? height, required Widget child}) =>
    showDialog<T>(
      context: context,
      barrierColor: C.dock.withValues(alpha: .78),
      builder: (_) => Dialog(
        backgroundColor: C.bg,
        insetPadding: const EdgeInsets.all(10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
        child: SizedBox(
          width: width,
          height: height,
          child: Padding(padding: const EdgeInsets.all(18), child: child),
        ),
      ),
    );

class ModalHeader extends StatelessWidget {
  const ModalHeader(this.title, {super.key, this.subtitle, this.leading});
  final String title;
  final String? subtitle;
  final Widget? leading;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      if (leading != null) ...[leading!, const SizedBox(width: 14)],
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ts(24, w: FontWeight.w800),
            ),
            if (subtitle != null)
              Text(
                subtitle!,
                style: ts(15, w: FontWeight.w500, color: C.muted),
              ),
          ],
        ),
      ),
      Btn(icon: Icons.close, width: 64, onTap: () => Navigator.pop(context)),
    ],
  );
}

Future<bool> confirm(BuildContext context, String title, String message, String yes) async =>
    await showModal<bool>(
      context,
      width: 520,
      child: Builder(
        builder: (context) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: ts(24, w: FontWeight.w800)),
            const SizedBox(height: 8),
            Text(
              message,
              style: ts(17, w: FontWeight.w500, color: C.muted),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: Btn(label: tr('رجوع', 'Retour'), height: 76, onTap: () => Navigator.pop(context, false)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Btn(
                    label: yes,
                    height: 76,
                    color: C.red,
                    border: C.red,
                    fg: Colors.white,
                    onTap: () => Navigator.pop(context, true),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ) ??
    false;
