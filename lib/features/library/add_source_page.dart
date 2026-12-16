import 'package:flutter/material.dart';

import '../../core/device.dart';
import '../../core/mia_mark.dart';
import '../../core/theme.dart';
import '../browse/cover_art.dart';
import 'user_library.dart';
import 'user_source.dart';

Future<void> addUserSource(BuildContext context, UserLibrary library) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (context) => AddSourcePage(library: library),
    ),
  );
}

class AddSourcePage extends StatefulWidget {
  const AddSourcePage({super.key, required this.library});

  final UserLibrary library;

  @override
  State<AddSourcePage> createState() => _AddSourcePageState();
}

class _AddSourcePageState extends State<AddSourcePage> {
  UserSourceKind? _kind;

  @override
  Widget build(BuildContext context) {
    final kind = _kind;
    return Scaffold(
      backgroundColor: context.mia.background,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            if (kind != null) {
              setState(() => _kind = null);
            } else {
              Navigator.pop(context);
            }
          },
        ),
        title: Text(kind == null ? 'Kaynak ekle' : _title(kind)),
      ),
      body: kind == null
          ? _KindPicker(onPick: (value) => setState(() => _kind = value))
              : _SourceForm(
              kind: kind,
              library: widget.library,
              onSave: (source) async {
                final error = await widget.library.tryAdd(source);
                if (!context.mounted) {
                  return error ?? 'Kaynak yanıt vermedi';
                }
                if (error == null) {
                  Navigator.pop(context);
                }
                return error;
              },
            ),
    );
  }
}

class _KindPicker extends StatelessWidget {
  const _KindPicker({required this.onPick});

  final ValueChanged<UserSourceKind> onPick;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      children: [
        Text(
          'Kendi hesabın',
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 6),
        Text(
          'Liste bizden gelmez. Bağlantı bilgin sende kalır.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 20),
        _KindCard(
          icon: Icons.playlist_play,
          title: 'M3U / M3U8 Oynatma Listesi',
          body: 'Liste adresini yapıştır.',
          autofocus: MiaDevice.isTv,
          onTap: () => onPick(UserSourceKind.m3u),
        ),
        _KindCard(
          icon: Icons.dns_outlined,
          title: 'Xtream Codes',
          body: 'Ad, sunucu, kullanıcı adı ve şifre.',
          onTap: () => onPick(UserSourceKind.xtream),
        ),
        _KindCard(
          icon: Icons.router_outlined,
          title: 'Stalker Portalı',
          body: 'Sağlayıcının portal adresi ve cihaz MAC adresi. Portal bizden gelmez.',
          onTap: () => onPick(UserSourceKind.stalker),
        ),
      ],
    );
  }
}

class _KindCard extends StatelessWidget {
  const _KindCard({
    required this.icon,
    required this.title,
    required this.body,
    required this.onTap,
    this.autofocus = false,
  });

  final IconData icon;
  final String title;
  final String body;
  final VoidCallback onTap;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final mia = context.mia;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: FocusFrame(
        onTap: onTap,
        autofocus: autofocus,
        radius: 16,
        scale: 1.02,
        child: Ink(
            decoration: BoxDecoration(
              color: mia.card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: mia.line),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: mia.accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(icon, color: mia.accent),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: MiaType.manrope(15, 700, color: Colors.white)),
                        const SizedBox(height: 4),
                        Text(body, style: Theme.of(context).textTheme.bodyMedium),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right, color: mia.muted),
                ],
              ),
            ),
          ),
      ),
    );
  }
}

class _SourceForm extends StatefulWidget {
  const _SourceForm({required this.kind, required this.library, required this.onSave});

  final UserSourceKind kind;
  final UserLibrary library;
  final Future<String?> Function(UserSource source) onSave;

  @override
  State<_SourceForm> createState() => _SourceFormState();
}

class _SourceFormState extends State<_SourceForm> with SingleTickerProviderStateMixin {
  final _label = TextEditingController();
  final _primary = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _mac = TextEditingController();
  final _labelFocus = FocusNode(debugLabel: 'Kaynak ad');
  final _primaryFocus = FocusNode(debugLabel: 'Kaynak sunucu');
  final _usernameFocus = FocusNode(debugLabel: 'Kaynak kullanıcı');
  final _passwordFocus = FocusNode(debugLabel: 'Kaynak şifre');
  final _macFocus = FocusNode(debugLabel: 'Kaynak mac');
  final _saveFocus = FocusNode(debugLabel: 'Kaynak kaydet');
  String? _error;
  var _busy = false;
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  @override
  void dispose() {
    _motion.dispose();
    _label.dispose();
    _primary.dispose();
    _username.dispose();
    _password.dispose();
    _mac.dispose();
    _labelFocus.dispose();
    _primaryFocus.dispose();
    _usernameFocus.dispose();
    _passwordFocus.dispose();
    _macFocus.dispose();
    _saveFocus.dispose();
    super.dispose();
  }

  Future<void> _editField({
    required String title,
    required TextEditingController controller,
    bool obscure = false,
    TextInputType? keyboardType,
  }) async {
    final draft = TextEditingController(text: controller.text);
    final value = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return AlertDialog(
          backgroundColor: const Color(0xFF15151B),
          title: Text(title, style: MiaType.outfit(22, 700, color: Colors.white)),
          content: SizedBox(
            width: 480,
            child: TextField(
              controller: draft,
              autofocus: true,
              obscureText: obscure,
              keyboardType: keyboardType,
              textInputAction: TextInputAction.done,
              onSubmitted: (text) => Navigator.pop(context, text),
              decoration: InputDecoration(labelText: title),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Vazgeç')),
            FilledButton(
              autofocus: false,
              onPressed: () => Navigator.pop(context, draft.text),
              child: const Text('Tamam'),
            ),
          ],
        );
      },
    );
    draft.dispose();
    if (value == null || !mounted) {
      return;
    }
    setState(() => controller.text = value.trim());
  }

  Future<void> _save() async {
    if (_busy) {
      return;
    }
    final source = UserSource(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      label: _label.text,
      kind: widget.kind,
      value: _primary.text,
      username: _username.text,
      password: _password.text,
      mac: _mac.text,
    );
    if (!source.isComplete) {
      setState(() => _error = 'Eksik alan var.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    _motion.repeat(reverse: true);
    final error = await widget.onSave(source);
    if (!mounted) {
      return;
    }
    _motion.stop();
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_busy) {
      return ListenableBuilder(
        listenable: widget.library,
        builder: (context, _) {
          final count = widget.library.loadCount;
          final label = widget.library.loadLabel;
          return Padding(
            padding: const EdgeInsets.fromLTRB(24, 48, 24, 28),
            child: Column(
              children: [
                ScaleTransition(
                  scale: Tween<double>(begin: 0.9, end: 1.08).animate(
                    CurvedAnimation(parent: _motion, curve: Curves.easeInOut),
                  ),
                  child: const MiaWord(size: 36),
                ),
                const SizedBox(height: 22),
                SizedBox(
                  height: 78,
                  child: ClipRect(
                    child: AnimatedBuilder(
                      animation: _motion,
                      builder: (context, _) {
                        return Transform.translate(
                          offset: Offset((_motion.value * 2 - 1) * 70, 0),
                          child: OverflowBox(
                            maxWidth: 520,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (var i = 0; i < 7; i++)
                                  Container(
                                    width: 46,
                                    height: 68,
                                    margin: const EdgeInsets.symmetric(horizontal: 5),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(8),
                                      gradient: LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: [
                                          Color.lerp(miaRed, const Color(0xFF5A1020), i / 6)!,
                                          const Color(0xFF1A1A1A),
                                        ],
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                Text('İçerikler yükleniyor', style: MiaType.outfit(26, 700, color: Colors.white)),
                const SizedBox(height: 8),
                Text(label, style: MiaType.manrope(15, 600, color: const Color(0xFFB3B3B3))),
                const SizedBox(height: 18),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: const LinearProgressIndicator(
                    minHeight: 6,
                    color: miaRed,
                    backgroundColor: Color(0xFF2A2A2A),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  count == 0 ? 'Sunucu sayılıyor' : '$count içerik geldi',
                  style: MiaType.manrope(18, 700, color: Colors.white),
                ),
              ],
            ),
          );
        },
      );
    }
    if (MiaDevice.isTv) {
      return _tvForm(context);
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      children: [
        if (widget.kind == UserSourceKind.stalker) ...[
          Text(
            'Stalker, bazı sağlayıcıların kullandığı portaldır. Portal adresini ve cihazının MAC adresini yazarsın. Biz portal vermeyiz.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
        ],
        TextField(
          controller: _label,
          focusNode: _labelFocus,
          textInputAction: TextInputAction.next,
          onSubmitted: (_) => _primaryFocus.requestFocus(),
          decoration: const InputDecoration(labelText: 'Ad'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _primary,
          focusNode: _primaryFocus,
          keyboardType: TextInputType.url,
          textInputAction: widget.kind == UserSourceKind.m3u ? TextInputAction.done : TextInputAction.next,
          onSubmitted: (_) {
            if (widget.kind == UserSourceKind.xtream) {
              _usernameFocus.requestFocus();
            } else if (widget.kind == UserSourceKind.stalker) {
              _macFocus.requestFocus();
            } else {
              _saveFocus.requestFocus();
            }
          },
          decoration: InputDecoration(labelText: _primaryLabel(widget.kind)),
        ),
        if (widget.kind == UserSourceKind.xtream) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _username,
            focusNode: _usernameFocus,
            textInputAction: TextInputAction.next,
            onSubmitted: (_) => _passwordFocus.requestFocus(),
            decoration: const InputDecoration(labelText: 'Kullanıcı adı'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _password,
            focusNode: _passwordFocus,
            obscureText: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _saveFocus.requestFocus(),
            decoration: const InputDecoration(labelText: 'Şifre'),
          ),
        ],
        if (widget.kind == UserSourceKind.stalker) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _mac,
            focusNode: _macFocus,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _saveFocus.requestFocus(),
            decoration: const InputDecoration(labelText: 'MAC adresi'),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: MiaType.manrope(13, 600, color: context.mia.accent)),
        ],
        const SizedBox(height: 20),
        FilledButton(
          focusNode: _saveFocus,
          onPressed: _busy ? null : _save,
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Kaydet'),
        ),
      ],
    );
  }

  Widget _tvForm(BuildContext context) {
    final primary = _primaryLabel(widget.kind);
    return ListView(
      padding: const EdgeInsets.fromLTRB(28, 12, 28, 36),
      children: [
        Text(
          'Alanı seç, OK ile yaz. Aşağı/yukarı ile sıradaki alana geç.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 18),
        if (widget.kind == UserSourceKind.stalker) ...[
          Text(
            'Stalker, bazı sağlayıcıların kullandığı portaldır. Portal adresini ve cihazının MAC adresini yazarsın.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
        ],
        _TvFieldRow(
          autofocus: true,
          label: 'Ad',
          value: _label.text,
          onEdit: () => _editField(title: 'Ad', controller: _label),
        ),
        _TvFieldRow(
          label: primary,
          value: _primary.text,
          onEdit: () => _editField(
            title: primary,
            controller: _primary,
            keyboardType: TextInputType.url,
          ),
        ),
        if (widget.kind == UserSourceKind.xtream) ...[
          _TvFieldRow(
            label: 'Kullanıcı adı',
            value: _username.text,
            onEdit: () => _editField(title: 'Kullanıcı adı', controller: _username),
          ),
          _TvFieldRow(
            label: 'Şifre',
            value: _password.text,
            obscure: true,
            onEdit: () => _editField(title: 'Şifre', controller: _password, obscure: true),
          ),
        ],
        if (widget.kind == UserSourceKind.stalker)
          _TvFieldRow(
            label: 'MAC adresi',
            value: _mac.text,
            onEdit: () => _editField(title: 'MAC adresi', controller: _mac),
          ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: MiaType.manrope(14, 700, color: context.mia.accent)),
        ],
        const SizedBox(height: 24),
        FilledButton(
          focusNode: _saveFocus,
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(52),
          ).copyWith(side: MiaTheme.lightFocusRing),
          onPressed: _busy ? null : _save,
          child: const Text('Kaydet'),
        ),
      ],
    );
  }
}

class _TvFieldRow extends StatelessWidget {
  const _TvFieldRow({
    required this.label,
    required this.value,
    required this.onEdit,
    this.autofocus = false,
    this.obscure = false,
  });

  final String label;
  final String value;
  final VoidCallback onEdit;
  final bool autofocus;
  final bool obscure;

  @override
  Widget build(BuildContext context) {
    final empty = value.trim().isEmpty;
    final shown = empty ? 'Yazmak için OK' : (obscure ? '•' * value.trim().length.clamp(4, 16) : value);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: FocusFrame(
        autofocus: autofocus,
        onTap: onEdit,
        radius: 14,
        scale: 1.02,
        child: Ink(
          decoration: BoxDecoration(
            color: context.mia.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: context.mia.line),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: MiaType.manrope(13, 700, color: const Color(0xFF9A9AA3))),
                      const SizedBox(height: 6),
                      Text(
                        shown,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: MiaType.manrope(17, 700, color: empty ? const Color(0xFF6E6E78) : Colors.white),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.edit_outlined, color: Colors.white70),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _title(UserSourceKind kind) {
  return switch (kind) {
    UserSourceKind.m3u => 'M3U / M3U8',
    UserSourceKind.xtream => 'Xtream Codes',
    UserSourceKind.stalker => 'Stalker Portalı',
  };
}

String _primaryLabel(UserSourceKind kind) {
  return switch (kind) {
    UserSourceKind.m3u => 'Liste adresi',
    UserSourceKind.xtream => 'Sunucu',
    UserSourceKind.stalker => 'Portal adresi',
  };
}
