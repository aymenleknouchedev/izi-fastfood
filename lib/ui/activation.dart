import 'dart:io';

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../core/i18n.dart';
import '../core/theme.dart';
import '../state/activation.dart';
import '../update/update_gate.dart';
import '../update/updater.dart';
import 'widgets.dart';

/// Shown instead of the till until the owner approves this computer online.
class ActivationScreen extends StatelessWidget {
  const ActivationScreen(this.activation, {super.key, this.updater});
  final Activation activation;

  /// A locked till still takes updates, so a fix can always reach it.
  final Updater? updater;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: C.bg,
    body: Stack(
      fit: StackFit.expand,
      children: [
        Center(
          child: Container(
            width: 760,
            padding: const EdgeInsets.all(34),
            decoration: cardBox(radius: 28),
            child: ListenableBuilder(listenable: activation, builder: (context, _) => _content(context)),
          ),
        ),
        if (updater != null) UpdateGate(activation.pos, updater!),
      ],
    ),
  );

  Widget _content(BuildContext context) {
    final (icon, color, title, text) = switch (activation.trialOver ? 'trial_ended' : activation.status) {
      'trial_ended' => (
        Icons.timer_off_outlined,
        C.red,
        tr('انتهت الفترة التجريبية', 'La période d’essai est terminée'),
        tr(
          'اتصل بصاحب البرنامج وأعطه رمز الجهاز لتفعيله.\nيفتح البرنامج وحده بعد موافقته، وتبقى كل بياناتك.',
          'Appelez l’éditeur et donnez-lui le code pour l’activer.\nLe programme s’ouvre tout seul après son accord ; vos données restent.',
        ),
      ),
      'pending' => (
        Icons.hourglass_top,
        C.accentShade,
        tr('طلب التفعيل ينتظر الموافقة', 'Demande en attente d’approbation'),
        tr(
          'وصل طلبك إلى صاحب البرنامج. اتصل به وأعطه رمز الجهاز.\nيفتح البرنامج وحده بعد موافقته.',
          'Votre demande est arrivée chez l’éditeur. Appelez-le et donnez-lui le code.\nLe programme s’ouvre tout seul après son accord.',
        ),
      ),
      'blocked' => (
        Icons.block,
        C.red,
        tr('هذا الجهاز موقوف', 'Cet ordinateur est bloqué'),
        tr('اتصل بصاحب البرنامج.', 'Contactez l’éditeur du programme.'),
      ),
      'offline' => (
        Icons.wifi_off,
        C.red,
        tr('لا يوجد اتصال بالإنترنت', 'Pas de connexion Internet'),
        tr(
          'التفعيل أول مرة يحتاج الإنترنت. نحاول من جديد كل 10 ثوانٍ.',
          'La première activation demande Internet. Nouvel essai toutes les 10 secondes.',
        ),
      ),
      'error' => (
        Icons.error_outline,
        C.red,
        tr('تعذّر التفعيل', 'Activation impossible'),
        tr('ردّ الخادم غير مفهوم. نحاول من جديد.', 'Réponse du serveur incomprise. Nouvel essai bientôt.'),
      ),
      _ => (
        Icons.cloud_sync_outlined,
        C.brand,
        tr('جاري الاتصال بالخادم…', 'Connexion au serveur…'),
        tr('ننتظر ردّ خادم التفعيل.', 'En attente du serveur d’activation.'),
      ),
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Image.asset('assets/brand/izi_icon.png', width: 84, height: 84),
            const SizedBox(width: 14),
            Icon(icon, size: 56, color: color),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          tr('تفعيل البرنامج', 'Activation du programme'),
          textAlign: TextAlign.center,
          style: ts(34, w: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        Text(
          tr('هذه النسخة تعمل على حاسوب واحد فقط.', 'Cette copie ne fonctionne que sur un seul ordinateur.'),
          textAlign: TextAlign.center,
          style: ts(17, w: FontWeight.w600, color: C.muted),
        ),
        const SizedBox(height: 20),
        Text(
          tr('رمز هذا الجهاز', 'Code de cet appareil'),
          textAlign: TextAlign.center,
          style: ts(17, color: C.muted),
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(color: C.selected, borderRadius: BorderRadius.circular(18)),
          child: Text(
            activation.machine,
            key: const ValueKey('machine code'),
            textAlign: TextAlign.center,
            textDirection: TextDirection.ltr,
            style: ts(38, w: FontWeight.w800).copyWith(letterSpacing: 2),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          title,
          key: ValueKey('status ${activation.status}'),
          textAlign: TextAlign.center,
          style: ts(24, w: FontWeight.w800, color: color),
        ),
        const SizedBox(height: 4),
        Text(
          text,
          textAlign: TextAlign.center,
          style: ts(17, w: FontWeight.w600, color: C.muted),
        ),
        const SizedBox(height: 24),
        Row(
          children: [
            Expanded(
              child: Btn(label: tr('حاول الآن', 'Réessayer'), icon: Icons.refresh, onTap: activation.check),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Btn(
                label: tr('إغلاق البرنامج', 'Fermer le programme'),
                icon: Icons.logout,
                onTap: () async {
                  if (await confirm(
                    context,
                    tr('إغلاق البرنامج؟', 'Fermer le programme ?'),
                    tr('ستعود إلى شاشة ويندوز.', 'Vous reviendrez à l’écran de Windows.'),
                    tr('إغلاق', 'Fermer'),
                  )) {
                    await windowManager.destroy();
                  }
                },
              ),
            ),
            if (Platform.isWindows) ...[
              const SizedBox(width: 12),
              Expanded(
                child: Btn(
                  label: tr('إطفاء الحاسوب', 'Éteindre l’ordinateur'),
                  icon: Icons.power_settings_new,
                  fg: C.red,
                  onTap: () async {
                    if (await confirm(
                      context,
                      tr('إطفاء الحاسوب؟', 'Éteindre l’ordinateur ?'),
                      tr('يمكنك التفعيل لاحقاً.', 'Vous pourrez activer plus tard.'),
                      tr('إطفاء', 'Éteindre'),
                    )) {
                      await Process.run('shutdown', ['/s', '/t', '0']);
                    }
                  },
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// A corner reminder while the till runs on its free days.
class TrialBadge extends StatelessWidget {
  const TrialBadge(this.activation, {super.key});
  final Activation activation;

  @override
  Widget build(BuildContext context) {
    final days = activation.trialDaysLeft;
    return Positioned(
      left: 0,
      right: 0,
      top: 0,
      child: IgnorePointer(
        child: Center(
          child: Container(
            key: const ValueKey('trial badge'),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
            decoration: BoxDecoration(
              color: days <= 2 ? C.red : C.accentShade,
              borderRadius: const BorderRadius.vertical(bottom: Radius.circular(12)),
            ),
            child: Text(
              days <= 1
                  ? tr('نسخة تجريبية: آخر يوم', 'Version d’essai : dernier jour')
                  : tr('نسخة تجريبية: بقي $days أيام', 'Version d’essai : $days jours restants'),
              style: ts(14, color: Colors.white),
            ),
          ),
        ),
      ),
    );
  }
}
