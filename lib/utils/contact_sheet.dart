import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _securityChannel = MethodChannel('com.infowire/security');
const _whatsappPhone = '77473012579';
const _telegramUserId = '8366513442';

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

Future<void> showContactSupportSheet(
  BuildContext context, {
  String? loginName,
  bool isRenewal = false,
}) async {
  final msg = isRenewal
      ? 'Здравствуйте! Хочу продлить подписку InfoWire${(loginName != null && loginName.isNotEmpty) ? ' (логин: $loginName)' : ''}.'
      : 'Здравствуйте! Хочу приобрести доступ к InfoWire.';

  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isRenewal ? 'Продление подписки' : 'Приобрести доступ к InfoWire',
              style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
            ),
            const SizedBox(height: 6),
            Text(
              'Выберите удобный мессенджер для связи с менеджером:',
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
            const SizedBox(height: 14),
            ListTile(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              tileColor: Colors.green.withValues(alpha: 0.12),
              leading: const CircleAvatar(
                backgroundColor: Colors.green,
                child: Icon(Icons.chat_rounded, color: Colors.white),
              ),
              title: const Text(
                'WhatsApp',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: const Text('+7 747 301 25 79'),
              trailing: const Icon(Icons.open_in_new_rounded, size: 18),
              onTap: () async {
                Navigator.pop(ctx);
                final url =
                    'https://wa.me/$_whatsappPhone?text=${Uri.encodeComponent(msg)}';
                final opened = await _launchExternal(url);
                if (!opened && context.mounted) {
                  await Clipboard.setData(
                    const ClipboardData(text: '+77473012579'),
                  );
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Номер WhatsApp скопирован: +77473012579'),
                    ),
                  );
                }
              },
            ),
            const SizedBox(height: 10),
            ListTile(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              tileColor: Colors.blue.withValues(alpha: 0.12),
              leading: const CircleAvatar(
                backgroundColor: Color(0xFF0088CC),
                child: Icon(Icons.send_rounded, color: Colors.white),
              ),
              title: const Text(
                'Telegram',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: const Text('ID: 8366513442'),
              trailing: const Icon(Icons.open_in_new_rounded, size: 18),
              onTap: () async {
                Navigator.pop(ctx);
                final opened = await _launchExternal(
                  'tg://user?id=$_telegramUserId',
                );
                if (!opened && context.mounted) {
                  await Clipboard.setData(
                    const ClipboardData(text: _telegramUserId),
                  );
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Telegram ID скопирован: $_telegramUserId'),
                    ),
                  );
                }
              },
            ),
          ],
        ),
      ),
    ),
  );
}
