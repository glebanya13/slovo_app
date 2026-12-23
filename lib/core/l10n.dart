import 'dart:io';

import 'package:flutter/widgets.dart';

import 'brand.dart';

enum AppLanguage {
  ru('ru', 'Русский'),
  en('en', 'English');

  const AppLanguage(this.code, this.label);
  final String code;
  final String label;

  static AppLanguage fromCode(String? code) =>
      code == 'en' ? AppLanguage.en : AppLanguage.ru;
}

extension L10nContext on BuildContext {
  bool get isEn => Localizations.localeOf(this).languageCode == 'en';
  String tr(String ru, String en) => isEn ? en : ru;
}

String appShareMessage({required bool isEn}) {
  final storeUrl = Platform.isIOS
      ? AppBrand.appStoreUrl
      : AppBrand.playStoreUrl;
  return isEn
      ? '${AppBrand.nameLatin} — Bible reading, prayers, and calm answers to questions of faith.\n$storeUrl'
      : '${AppBrand.name} — чтение Библии, молитвы и спокойные ответы на вопросы веры.\n$storeUrl';
}
