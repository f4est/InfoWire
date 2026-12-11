import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _securityChannel = MethodChannel('com.infowire/security');
const _whatsappPhone = '77473012579';
const _telegramUserId = '8037941564';

String _supportMessage({String? loginName, bool isRenewal = false}) {
  return isRenewal
      ? 'Здравствуйте! Хочу продлить подписку InfoWire${(loginName != null && loginName.isNotEmpty) ? ' (логин: $loginName)' : ''}.'
      : 'Здравствуйте! Хочу приобрести доступ к InfoWire.';
}

Future<bool> _launchExternal(String url) async {
  if (!Platform.isAndroid) return false;
  try {
    final ok = await _securityChannel.invokeMethod<bool>('openExternalUrl', {
      'url': url,
    });
    return ok == true;
  } catch (_) {
    return false;
  }
}

Future<void> openWhatsAppSupport(
  BuildContext context, {
  String? loginName,
  bool isRenewal = false,
}) async {
  final msg = _supportMessage(loginName: loginName, isRenewal: isRenewal);
  final url = 'https://wa.me/$_whatsappPhone?text=${Uri.encodeComponent(msg)}';
  final opened = await _launchExternal(url);
  if (!opened && context.mounted) {
    await Clipboard.setData(ClipboardData(text: msg));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Не удалось открыть WhatsApp. Текст сообщения скопирован.'),
      ),
    );
  }
}

Future<void> openTelegramSupport(
  BuildContext context, {
  String? loginName,
  bool isRenewal = false,
}) async {
  final msg = _supportMessage(loginName: loginName, isRenewal: isRenewal);
  final encodedMsg = Uri.encodeComponent(msg);
  var opened = await _launchExternal(
    'tg://openmessage?user_id=$_telegramUserId&text=$encodedMsg',
  );
  if (!opened) {
    opened = await _launchExternal('tg://user?id=$_telegramUserId');
    if (opened) {
      await Clipboard.setData(ClipboardData(text: msg));
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Текст сообщения скопирован в буфер обмена'),
          ),
        );
      }
      return;
    }
  }
  if (!opened && context.mounted) {
    await Clipboard.setData(ClipboardData(text: msg));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Не удалось открыть Telegram. Текст сообщения скопирован.'),
      ),
    );
  }
}

class TariffsAndContactCard extends StatelessWidget {
  final String? loginName;
  final bool isRenewal;
  final bool compact;
  final VoidCallback? onBeforeLaunch;

  const TariffsAndContactCard({
    super.key,
    this.loginName,
    this.isRenewal = false,
    this.compact = false,
    this.onBeforeLaunch,
  });

  static const _tariffs = <(String, String)>[
    ('1 месяц', '3500 ₸'),
    ('3 месяца', '9000 ₸'),
    ('1 год', '30000 ₸'),
    ('На постоянку', '50000 ₸'),
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Container(
      padding: EdgeInsets.all(compact ? 14 : 16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.workspace_premium_outlined, size: 18, color: scheme.primary),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Тарифы доступа',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '1 аккаунт — 1 устройство',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: scheme.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: compact ? 2.5 : 2.35,
            children: _tariffs.map((t) {
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHigh.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: scheme.outlineVariant.withValues(alpha: 0.35),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      t.$1,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      t.$2,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.amber.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.amber.withValues(alpha: 0.35)),
            ),
            child: Row(
              children: [
                const Icon(Icons.local_offer_outlined, size: 16, color: Colors.amber),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Добавляй новые машины в базу и получай скидку — до 50%',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () {
                    onBeforeLaunch?.call();
                    openWhatsAppSupport(
                      context,
                      loginName: loginName,
                      isRenewal: isRenewal,
                    );
                  },
                  icon: const Icon(Icons.chat_rounded, size: 18),
                  label: const Text('WhatsApp'),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF1FA855),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 11),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () {
                    onBeforeLaunch?.call();
                    openTelegramSupport(
                      context,
                      loginName: loginName,
                      isRenewal: isRenewal,
                    );
                  },
                  icon: const Icon(Icons.send_rounded, size: 18),
                  label: const Text('Telegram'),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF229ED9),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 11),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

Future<void> showContactSupportSheet(
  BuildContext context, {
  String? loginName,
  bool isRenewal = false,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              isRenewal ? 'Продление подписки' : 'Приобрести доступ к InfoWire',
              style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
            ),
            const SizedBox(height: 12),
            TariffsAndContactCard(
              loginName: loginName,
              isRenewal: isRenewal,
              onBeforeLaunch: () => Navigator.pop(ctx),
            ),
          ],
        ),
      ),
    ),
  );
}
