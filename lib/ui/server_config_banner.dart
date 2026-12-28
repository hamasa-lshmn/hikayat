import 'package:flutter/material.dart';

import '../app.dart';
import '../data/cloud.dart';
import '../i18n.dart';
import '../theme.dart';

/// Banner shown on [JoinPage] when no cloud gateway URL is configured yet.
/// Explains offline multi-person WhatsApp `.hky` merging AND lets the user
/// paste a deployed Worker HTTPS URL directly without rebuilding the APK.
class ServerConfigBanner extends StatefulWidget {
  final VoidCallback onConfigured;
  const ServerConfigBanner({super.key, required this.onConfigured});

  @override
  State<ServerConfigBanner> createState() => _ServerConfigBannerState();
}

class _ServerConfigBannerState extends State<ServerConfigBanner> {
  final _urlCtrl = TextEditingController(text: Cloud.runtimeBaseUrl ?? '');
  bool _expanded = false;
  String? _err;

  @override
  void dispose() {
    _urlCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final l = LocaleScope.read(context);
    final ok = await AppScope.read(context).setApiUrl(_urlCtrl.text);
    if (!mounted) return;
    if (!ok) {
      setState(() {
        _err = l.ar
            ? 'اكتب رابط HTTPS صحيح (مثال: https://hikayat-api.workers.dev)'
            : 'Enter a valid HTTPS URL (e.g. https://hikayat-api.workers.dev)';
      });
      return;
    }
    setState(() {
      _err = null;
      _expanded = false;
    });
    widget.onConfigured();
  }

  @override
  Widget build(BuildContext context) {
    final l = LocaleScope.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      margin: const EdgeInsets.only(bottom: 18),
      decoration: BoxDecoration(
        color: PaperInk.paperDeep.withValues(alpha: 0.7),
        border: Border.all(color: PaperInk.paperEdge),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.cloud_off_outlined,
                  size: 20, color: PaperInk.inkSoft),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  l.t('cloudNotConfigured'),
                  style: const TextStyle(
                    fontFamily: Fonts.ui,
                    fontSize: 13,
                    height: 1.6,
                    color: PaperInk.inkSoft,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: const Size(0, 34),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: () => setState(() => _expanded = !_expanded),
            icon: Icon(
              _expanded ? Icons.expand_less : Icons.link_rounded,
              size: 18,
              color: PaperInk.ink,
            ),
            label: Text(
              l.ar ? 'إعداد رابط سيرفر العيلة (Worker URL)' : 'Configure family server URL',
              style: const TextStyle(
                fontFamily: Fonts.ui,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: PaperInk.ink,
              ),
            ),
          ),
          if (_expanded) ...[
            const SizedBox(height: 8),
            Directionality(
              textDirection: TextDirection.ltr,
              child: TextField(
                controller: _urlCtrl,
                keyboardType: TextInputType.url,
                style: const TextStyle(fontFamily: Fonts.ui, fontSize: 13.5),
                decoration: const InputDecoration(
                  hintText: 'https://hikayat-api.your-account.workers.dev',
                  border: UnderlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            if (_err != null) ...[
              const SizedBox(height: 6),
              Text(
                _err!,
                style: const TextStyle(
                  fontFamily: Fonts.ui,
                  fontSize: 12,
                  color: PaperInk.redPen,
                ),
              ),
            ],
            const SizedBox(height: 10),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: OutlinedButton(
                onPressed: _save,
                child: Text(
                  l.ar ? 'حفظ وتفعيل' : 'Save & enable',
                  style: const TextStyle(
                    fontFamily: Fonts.ui,
                    fontSize: 12.5,
                    color: PaperInk.ink,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
