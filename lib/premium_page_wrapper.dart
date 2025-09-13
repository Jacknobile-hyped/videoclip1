import 'package:flutter/material.dart';
import 'dart:io';
import 'premium_page.dart';
import 'premium_page(copiaperIOSSOLOUI).dart' as ios_premium;

class PremiumPageWrapper extends StatelessWidget {
  const PremiumPageWrapper({super.key});

  static const String routeName = '/premium';

  @override
  Widget build(BuildContext context) {
    // Se è iOS, mostra la versione semplificata (futuro Apple Pay)
    if (Platform.isIOS) {
      return const ios_premium.PremiumPage();
    }
    // Se è Android, mostra la versione completa con Stripe
    else {
      return const PremiumPage();
    }
  }
}
