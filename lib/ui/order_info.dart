import 'package:flutter/material.dart';

import '../core/i18n.dart';
import '../core/theme.dart';
import '../state/pos.dart';
import 'dialogs.dart';
import 'widgets.dart';

/// Phone, name and address of a delivery. A known phone fills in the rest.
Future<void> askDeliveryInfo(BuildContext context, Pos pos) =>
    showModal<void>(context, width: 980, height: 700, child: _Delivery(pos));

enum _Field { client, address }

class _Delivery extends StatefulWidget {
  const _Delivery(this.pos);
  final Pos pos;

  @override
  State<_Delivery> createState() => _DeliveryState();
}

class _DeliveryState extends State<_Delivery> {
  Pos get pos => widget.pos;
  late String phone = pos.bill.phone;
  late String client = pos.bill.client;
  late String address = pos.bill.address;
  int known = 0;

  void _key(String k) => setState(() {
    if (k == 'C') {
      phone = '';
    } else if (k == '⌫') {
      if (phone.isNotEmpty) phone = phone.substring(0, phone.length - 1);
    } else if (phone.length < 14 && k != '.') {
      phone += k;
    }
    final c = pos.clientByPhone(phone);
    known = c?.orders ?? 0;
    if (c != null) {
      if (client.isEmpty) client = c.name;
      if (address.isEmpty) address = c.address;
    }
  });

  Future<void> _text(_Field f) async {
    final v = await askText(
      context,
      f == _Field.client ? tr('اسم الزبون', 'Nom du client') : tr('العنوان', 'Adresse'),
      f == _Field.client ? client : address,
    );
    if (v == null || !mounted) return;
    setState(() => f == _Field.client ? client = v : address = v);
  }

  void _save() {
    pos.setDeliveryInfo(phone: phone, client: client, address: address);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ModalHeader(
        tr('زبون التوصيل', 'Client de la livraison'),
        subtitle: known > 0
            ? tr('زبون معروف: $known طلب سابق', 'Client connu : $known commandes')
            : tr('اكتب الهاتف؛ الزبون المعروف يُملأ وحده', 'Tapez le téléphone ; un client connu se remplit seul'),
      ),
      const SizedBox(height: 12),
      Expanded(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ValueBox(tr('الهاتف', 'Téléphone'), phone, on: true, onTap: () {}),
                  const SizedBox(height: 10),
                  ValueBox(tr('الاسم', 'Nom'), client, onTap: () => _text(_Field.client)),
                  const SizedBox(height: 10),
                  Tap(
                    onTap: () => _text(_Field.address),
                    child: Container(
                      height: 150,
                      padding: const EdgeInsets.all(14),
                      decoration: cardBox(radius: 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(tr('العنوان', 'Adresse'), style: ts(15, color: C.muted)),
                          Expanded(
                            child: Text(
                              address.isEmpty ? '—' : address,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: ts(19, w: FontWeight.w800),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const Spacer(),
                  Btn(
                    key: const ValueKey('save delivery'),
                    label: tr('حفظ', 'Enregistrer'),
                    icon: Icons.check,
                    height: 76,
                    color: C.brand,
                    border: C.brand,
                    fg: Colors.white,
                    onTap: _save,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            SizedBox(width: 380, child: NumPad(doubleZero: false, onKey: _key)),
          ],
        ),
      ),
    ],
  );
}
