import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/theme.dart';
import '../design/widgets.dart';
import 'brand.dart';
import 'local_store.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

void showSnack(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

Rect _shareOrigin(BuildContext? context) {
  if (context != null && context.mounted) {
    final box = context.findRenderObject() as RenderBox?;
    if (box != null &&
        box.hasSize &&
        box.size.width > 0 &&
        box.size.height > 0) {
      return box.localToGlobal(Offset.zero) & box.size;
    }
    final size = MediaQuery.maybeSizeOf(context);
    if (size != null && size.width > 0 && size.height > 0) {
      return Rect.fromCenter(
        center: Offset(size.width / 2, size.height / 2),
        width: 1,
        height: 1,
      );
    }
  }
  return const Rect.fromLTWH(100, 100, 1, 1);
}

Future<void> shareText(
  String text, {
  String? subject,
  BuildContext? context,
}) async {
  final t = text.trim();
  if (t.isEmpty) return;
  try {
    await SharePlus.instance.share(
      ShareParams(
        text: t,
        subject: subject,
        sharePositionOrigin: _shareOrigin(context),
      ),
    );
  } catch (_) {
    await Clipboard.setData(ClipboardData(text: t));
    if (context != null && context.mounted) {
      showSnack(context, 'Скопировано в буфер обмена');
    }
  }
}

Future<void> copyText(BuildContext context, String text) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) showSnack(context, 'Скопировано');
}

Future<bool> openUri(Uri uri) async {
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}

Future<void> callPhone(BuildContext context, String phone) async {
  final digits = phone.replaceAll(RegExp(r'[^\d+]'), '');
  final ok = await openUri(Uri.parse('tel:$digits'));
  if (!ok && context.mounted) showSnack(context, 'Не удалось открыть телефон');
}

/// Письмо в почтовой программе. Не `queryParameters`: они кодируют пробел
/// как «+», и почта показывает плюсы в теме и тексте.
Uri mailtoUri(String to, {String subject = '', String body = ''}) => Uri(
  scheme: 'mailto',
  path: to,
  query: [
    if (subject.isNotEmpty) 'subject=${Uri.encodeComponent(subject)}',
    if (body.isNotEmpty) 'body=${Uri.encodeComponent(body)}',
  ].join('&'),
);

/// Жалоба на ответ AI. Текст виден в письме до отправки, его можно убрать.
Future<void> reportAiAnswer(BuildContext context, String answer) => sendEmail(
  context,
  to: AppBrand.supportEmail,
  subject: 'Слово: жалоба на ответ AI',
  body:
      'Что не так с ответом?\n\n\n— Ответ AI —\n'
      '${answer.characters.take(1500)}',
);

Future<void> sendEmail(
  BuildContext context, {
  required String to,
  String subject = '',
  String body = '',
}) async {
  final ok = await openUri(mailtoUri(to, subject: subject, body: body));
  if (!ok && context.mounted) {
    showSnack(context, 'Не удалось открыть почту. Напишите нам: $to');
  }
}

Future<void> openStoreListing(
  BuildContext context, {
  bool review = false,
}) async {
  final uri = Platform.isIOS
      ? Uri.parse(review ? AppBrand.appStoreReviewUrl : AppBrand.appStoreUrl)
      : Uri.parse(AppBrand.playStoreUrl);
  final ok = await openUri(uri);
  if (!ok && context.mounted) {
    showSnack(context, 'Магазин приложений недоступен');
  }
}

Future<void> exportUserData(BuildContext context, WidgetRef ref) async {
  final origin = _shareOrigin(context);
  final store = ref.read(localStoreProvider);
  final payload = <String, Object?>{
    'exportedAt': DateTime.now().toIso8601String(),
    'session': store.readJson('session'),
    'practices': store.readJson('practices'),
    'journal': store.readJson('journal'),
    'my_prayers': store.readJson('my_prayers'),
    'reader_marks': store.readJson('reader_marks'),
    'reading_progress': store.readJson('reading_progress'),
    'favorite_prayers': store.readJson('favorite_prayers'),
  };
  final dir = await getTemporaryDirectory();
  final file = File(
    '${dir.path}/slovo_export_${DateTime.now().millisecondsSinceEpoch}.json',
  );
  await file.writeAsString(const JsonEncoder.withIndent('  ').convert(payload));
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile(file.path, mimeType: 'application/json')],
      subject: 'Экспорт данных Слово',
      sharePositionOrigin: origin,
    ),
  );
  if (context.mounted) showSnack(context, 'Экспорт готов');
}

/// Прогрев STT заранее (initialize на iOS может занимать секунды).
/// Только если доступ уже дан: initialize сам запрашивает микрофон, а просить
/// его можно лишь после нажатия на кнопку микрофона.
Future<void> warmSpeechToText() async {
  try {
    final host = _SttHost.instance;
    if (await host.speech.hasPermission) await host.ensureReady();
  } catch (e) {
    debugPrint('STT: $e');
  }
}

class _SttHost {
  _SttHost._();
  static final instance = _SttHost._();

  final speech = SpeechToText();
  Future<bool>? _ready;

  Future<bool> ensureReady() => _ready ??= _init();

  Future<bool> _init() async {
    var ok = false;
    try {
      ok = await speech.initialize(
        onError: (e) => debugPrint('STT: $e'),
        onStatus: (s) => debugPrint('STT status: $s'),
      );
    } catch (e) {
      debugPrint('STT: $e');
    }
    // Отказ не запоминаем: доступ могут дать позже в настройках.
    if (!ok) _ready = null;
    return ok;
  }
}

/// Диктовка в текстовое поле. Возвращает true, если что-то распознано.
Future<bool> dictateInto(
  BuildContext context,
  TextEditingController controller,
) async {
  // Сразу показываем шторку — initialize() иногда долгий.
  if (!context.mounted) return false;
  final sheetReady = Completer<BuildContext>();
  final done = Completer<void>();
  var recognized = false;

  // Параллельно с UI догреваем STT.
  final readyFuture = _SttHost.instance.ensureReady();

  unawaited(
    showModalBottomSheet<void>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      builder: (sheet) {
        if (!sheetReady.isCompleted) sheetReady.complete(sheet);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  PhosphorIconsRegular.microphone,
                  size: 40,
                  color: sheet.colors.goldStrong,
                ),
                const SizedBox(height: 12),
                Text('Говорите…', style: sheet.text.titleLarge),
                const SizedBox(height: 8),
                Text(
                  'Нажмите «Готово», когда закончите',
                  style: sheet.text.bodyMedium?.copyWith(
                    color: sheet.colors.textMuted,
                  ),
                ),
                const SizedBox(height: 20),
                PrimaryButton(
                  label: 'Готово',
                  onPressed: () {
                    if (!done.isCompleted) done.complete();
                    Navigator.pop(sheet);
                  },
                ),
              ],
            ),
          ),
        );
      },
    ).whenComplete(() {
      if (!done.isCompleted) done.complete();
    }),
  );

  final sheet = await sheetReady.future;
  final available = await readyFuture;
  if (!available) {
    if (sheet.mounted) Navigator.pop(sheet);
    if (context.mounted) {
      showSnack(
        context,
        'Голосовой ввод недоступен. Проверьте доступ к микрофону и распознаванию речи в настройках телефона.',
      );
    }
    return false;
  }

  final speech = _SttHost.instance.speech;
  final stem = controller.text.trimRight();
  final isEn =
      context.mounted && Localizations.localeOf(context).languageCode == 'en';
  await speech.listen(
    listenOptions: SpeechListenOptions(
      partialResults: true,
      listenMode: ListenMode.dictation,
      localeId: isEn ? 'en_US' : 'ru_RU',
      cancelOnError: true,
    ),
    onResult: (r) {
      recognized = r.recognizedWords.trim().isNotEmpty;
      final prefix = stem.isEmpty ? '' : '$stem ';
      controller.text = '$prefix${r.recognizedWords}';
      controller.selection = TextSelection.collapsed(
        offset: controller.text.length,
      );
    },
  );

  await done.future;
  await speech.stop();
  return recognized || controller.text.trim().isNotEmpty;
}
