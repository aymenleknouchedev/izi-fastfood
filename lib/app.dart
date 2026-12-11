import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/i18n.dart';
import 'core/theme.dart';
import 'state/activation.dart';
import 'state/pos.dart';
import 'ui/activation.dart';
import 'ui/sale_screen.dart';
import 'update/updater.dart';

class PosApp extends StatefulWidget {
  const PosApp(this.pos, {super.key, this.updater, this.activation});
  final Pos pos;

  /// Null where no key is asked for (development, tests, macOS).
  final Activation? activation;

  /// Null where updates do not apply (development, tests, macOS).
  final Updater? updater;

  /// Smallest logical screen the layout is drawn for.
  static const design = Size(1366, 768);

  @override
  State<PosApp> createState() => _PosAppState();
}

class _PosAppState extends State<PosApp> {
  Pos get pos => widget.pos;
  Updater? get updater => widget.updater;
  Activation? get activation => widget.activation;

  @override
  void initState() {
    super.initState();
    language.addListener(_relabel);
  }

  @override
  void dispose() {
    language.removeListener(_relabel);
    super.dispose();
  }

  /// Every text is chosen while building: build everything again, open pages included.
  void _relabel() => setState(() {
    void dirty(Element e) {
      e.markNeedsBuild();
      e.visitChildren(dirty);
    }

    (context as Element).visitChildren(dirty);
  });

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'IZI Food',
    debugShowCheckedModeBanner: false,
    locale: Locale(lang),
    supportedLocales: const [Locale('ar'), Locale('fr')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: ThemeData(
      fontFamily: 'Cairo',
      colorScheme: ColorScheme.fromSeed(seedColor: C.brand),
      splashFactory: NoSplash.splashFactory,
    ),
    // Draw at the design size and scale to whatever the touch screen is.
    builder: (context, child) {
      final media = MediaQuery.of(context);
      final screen = media.size;
      if (screen.isEmpty) return const SizedBox();
      final scale = min(screen.width / PosApp.design.width, screen.height / PosApp.design.height);
      final size = screen / scale;
      return FittedBox(
        fit: BoxFit.fill,
        child: SizedBox.fromSize(
          size: size,
          child: MediaQuery(
            data: media.copyWith(size: size, textScaler: TextScaler.noScaling),
            child: child!,
          ),
        ),
      );
    },
    home: activation == null
        ? SaleScreen(pos, updater: updater)
        : ListenableBuilder(
            listenable: activation!,
            builder: (context, _) => activation!.active
                ? Stack(
                    textDirection: TextDirection.ltr,
                    children: [
                      SaleScreen(pos, updater: updater),
                      if (activation!.trialEnd != null) TrialBadge(activation!),
                    ],
                  )
                : ActivationScreen(activation!, updater: updater),
          ),
  );
}
