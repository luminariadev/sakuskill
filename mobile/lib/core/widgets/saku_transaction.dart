import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../motion/saku_motion.dart';
import '../theme/app_colors.dart';
import '../theme/app_dimens.dart';
import '../utils/attachment_handler.dart';
import '../utils/formatters.dart';
import 'chat_attachment.dart';
import 'saku_icon.dart';
import 'saku_screen.dart';
import 'saku_sheets.dart';
import 'saku_surfaces.dart';

export 'chat_attachment.dart' show ChatAttachment;

/// Satu pesan chat.
class ChatMessage {
  const ChatMessage({
    required this.text,
    required this.time,
    this.mine = false,
    this.attachment,
  });

  final String text;
  final String time;

  /// True = dikirim pengguna (gelembung hijau, ✓✓).
  final bool mine;

  /// Foto/dokumen yang dilampirkan (opsional).
  final ChatAttachment? attachment;
}

/// Gelembung chat gaya WhatsApp: ujung lancip di sisi pengirim (atas kanan
/// untuk saya, atas kiri untuk lawan), jam & centang di pojok kanan bawah,
/// bayangan tipis agar gelembung terlihat mengambang di atas latar.
/// Warna dari token: saya hijau muda (ungu di ruang barter), lawan putih.
class ChatBubble extends StatelessWidget {
  const ChatBubble({super.key, required this.message, this.barter = false});

  final ChatMessage message;

  /// Ruang barter: gelembung saya ungu (#F3E8FF / #6B21A8).
  final bool barter;

  @override
  Widget build(BuildContext context) {
    final mine = message.mine;
    const r = Radius.circular(12);
    const tip = Radius.circular(2);
    final textColor = mine
        ? (barter ? AppColors.bubbleBarterText : AppColors.bubbleProviderText)
        : AppColors.textPrimary;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: message.text.trim().isEmpty
            ? null
            : () async {
                await Clipboard.setData(ClipboardData(text: message.text));
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Pesan disalin ke clipboard.'),
                    duration: Duration(seconds: 2),
                  ),
                );
              },
        child: Container(
          margin: EdgeInsets.only(left: mine ? 48 : 0, right: mine ? 0 : 48),
        padding: const EdgeInsets.fromLTRB(10, 7, 10, 6),
        decoration: BoxDecoration(
          color: mine
              ? (barter ? AppColors.barterSurface : AppColors.bubbleProvider)
              : AppColors.cardSurface,
          borderRadius: BorderRadius.only(
            topLeft: mine ? r : tip,
            topRight: mine ? tip : r,
            bottomLeft: r,
            bottomRight: r,
          ),
          boxShadow: const [
            BoxShadow(
                color: Color(0x14000000), blurRadius: 3, offset: Offset(0, 1)),
          ],
        ),
        // Jam menempel di kanan bawah; teks pendek berbagi baris dengan jam.
        child: Wrap(
          alignment: WrapAlignment.end,
          crossAxisAlignment: WrapCrossAlignment.end,
          spacing: 8,
          children: [
            if (message.attachment != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: _AttachmentView(
                  attachment: message.attachment!,
                  textColor: textColor,
                ),
              ),
            if (message.text.trim().isNotEmpty)
              Text(
                message.text,
                style:
                    TextStyle(fontSize: 14, height: 19 / 14, color: textColor),
              ),
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 3,
                children: [
                  Text(
                    message.time,
                    style: const TextStyle(
                      fontSize: 10,
                      height: 14 / 10,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  if (mine)
                    const Icon(
                      Icons.done_all_rounded,
                      size: 14,
                      color: AppColors.escrowText,
                      semanticLabel: 'Terkirim',
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }
}

/// Isi lampiran di gelembung: foto (ketuk = layar penuh + unduh/buka) atau kartu dokumen.
class _AttachmentView extends StatelessWidget {
  const _AttachmentView({required this.attachment, required this.textColor});

  final ChatAttachment attachment;
  final Color textColor;

  Future<void> _downloadAttachment(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final savedLocation = await AttachmentHandler.saveToDownloads(attachment);
      messenger.showSnackBar(
        SnackBar(
          content: Text('File disimpan ke $savedLocation'),
          backgroundColor: AppColors.primaryPressed,
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Gagal mengunduh file: $e'),
          backgroundColor: Colors.red.shade700,
        ),
      );
    }
  }

  Future<void> _openAttachment(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final opened = await AttachmentHandler.openFile(attachment);
      if (!opened) {
        final savedLocation = await AttachmentHandler.saveToDownloads(attachment);
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              'Tidak ada aplikasi pembuka langsung. File disimpan ke $savedLocation',
            ),
          ),
        );
      }
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Gagal membuka file: $e'),
          backgroundColor: Colors.red.shade700,
        ),
      );
    }
  }

  Future<void> _copyAttachmentName(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: attachment.name));
    messenger.showSnackBar(
      SnackBar(
        content: Text('Nama file "${attachment.name}" disalin.'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _showFileActionsSheet(BuildContext context) async {
    if (attachment.bytes == null || attachment.bytes!.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Isi file belum termuat. Muat ulang chat lalu coba lagi.'),
        ),
      );
      return;
    }

    await showSakuSheet<void>(
      context,
      builder: (ctx) => Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 4,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                attachment.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            ListTile(
              key: const Key('attachment-action-open'),
              leading: const Icon(Icons.open_in_new_rounded, color: AppColors.primary),
              title: const Text('Buka File'),
              subtitle: const Text('Buka dengan aplikasi pembuka di perangkat'),
              onTap: () {
                Navigator.of(ctx).pop();
                _openAttachment(context);
              },
            ),
            ListTile(
              key: const Key('attachment-action-download'),
              leading: const Icon(Icons.download_rounded, color: AppColors.primary),
              title: const Text('Unduh ke Perangkat'),
              subtitle: const Text('Simpan ke folder Download/SakuSkill'),
              onTap: () {
                Navigator.of(ctx).pop();
                _downloadAttachment(context);
              },
            ),
            ListTile(
              key: const Key('attachment-action-copy'),
              leading: const Icon(Icons.copy_rounded, color: AppColors.textSecondary),
              title: const Text('Salin Nama File'),
              onTap: () {
                Navigator.of(ctx).pop();
                _copyAttachmentName(context);
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bytes = attachment.bytes;
    if (attachment.isImage && bytes != null) {
      return GestureDetector(
        key: const Key('chat-attachment-image'),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (viewerCtx) => Scaffold(
              backgroundColor: Colors.black,
              appBar: AppBar(
                backgroundColor: Colors.black,
                foregroundColor: Colors.white,
                title: Text(attachment.name, overflow: TextOverflow.ellipsis),
                actions: [
                  IconButton(
                    tooltip: 'Unduh Foto',
                    icon: const Icon(Icons.download_rounded),
                    onPressed: () => _downloadAttachment(viewerCtx),
                  ),
                  IconButton(
                    tooltip: 'Buka dengan Aplikasi Lain',
                    icon: const Icon(Icons.open_in_new_rounded),
                    onPressed: () => _openAttachment(viewerCtx),
                  ),
                ],
              ),
              body: InteractiveViewer(
                child: Center(child: Image.memory(bytes)),
              ),
            ),
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 220, maxHeight: 260),
            child:
                Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true),
          ),
        ),
      );
    }
    return Material(
      key: const Key('chat-attachment-file'),
      color: Colors.black.withValues(alpha: 0.04),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: () => _showFileActionsSheet(context),
        onLongPress: () => _showFileActionsSheet(context),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 240),
          padding: const EdgeInsets.all(10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 10,
            children: [
              Icon(
                attachment.mime == 'application/pdf'
                    ? Icons.picture_as_pdf_rounded
                    : Icons.insert_drive_file_rounded,
                size: 28,
                color: textColor,
              ),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      attachment.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: textColor,
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 4,
                      children: [
                        Text(
                          attachment.sizeLabel,
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const Flexible(
                          child: Text(
                            '· Unduh / Buka',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.download_for_offline_outlined,
                size: 18,
                color: textColor.withValues(alpha: 0.75),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Daftar pesan + kolom ketik. Default menampilkan pesan terbaru teratas.
class ChatThread extends StatefulWidget {
  const ChatThread({
    super.key,
    required this.initial,
    this.messages,
    this.onSendMessage,
    this.sending = false,
    this.hint = 'Ketik pesan...',
    this.barter = false,
    this.showComposer = true,
    this.newestFirst = false,
    this.quickTemplates = const [],
  });

  final List<ChatMessage> initial;
  final List<ChatMessage>? messages;
  final Future<bool> Function(String text)? onSendMessage;
  final bool sending;
  final String hint;
  final bool barter;
  final bool showComposer;
  final bool newestFirst;
  final List<String> quickTemplates;

  @override
  State<ChatThread> createState() => _ChatThreadState();
}

class _ChatThreadState extends State<ChatThread> {
  late final List<ChatMessage> _localMessages = [...widget.initial];
  final _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || widget.sending) return;
    SakuMotion.tick();

    if (widget.onSendMessage != null) {
      final ok = await widget.onSendMessage!(text);
      if (ok && mounted) {
        _input.clear();
      }
      return;
    }

    final now = DateTime.now();
    setState(() {
      _localMessages.add(ChatMessage(
        text: text,
        time: formatTimeWib(now),
        mine: true,
      ));
      _input.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final raw = widget.messages ?? _localMessages;
    final displayed = widget.newestFirst ? raw.reversed.toList() : raw;
    return Column(
      spacing: 6,
      children: [
        for (var i = 0; i < displayed.length; i++)
          FadeSlideIn(
            key: ValueKey(
              'msg-${widget.newestFirst ? raw.length - 1 - i : i}-${displayed[i].time}-${displayed[i].text.hashCode}',
            ),
            index: i < 4 ? i : 0,
            child: ChatBubble(message: displayed[i], barter: widget.barter),
          ),
        if (widget.showComposer)
          ChatComposer(
            controller: _input,
            hint: widget.hint,
            onSend: _send,
            quickTemplates: widget.quickTemplates,
          ),
      ],
    );
  }
}

/// Kerangka ruang chat dengan header + daftar pesan scrollable di atas
/// dan kolom ketik [ChatComposer] yang selalu tertambat di bagian bawah layar.
class PinnedChatScaffold extends StatefulWidget {
  const PinnedChatScaffold({
    super.key,
    required this.header,
    required this.agreementCard,
    required this.messages,
    required this.onSendMessage,
    this.loading = false,
    this.sending = false,
    this.barter = false,
    this.hint = 'Ketik pesan...',
    this.emptyNotice,
    this.onAttach,
    this.newestFirst = false,
    this.quickTemplates = const [],
  });

  /// Lampirkan foto/dokumen; menerima teks yang sedang diketik sebagai
  /// keterangan. Return true bila terkirim (kolom ketik dikosongkan).
  final Future<bool> Function(String text)? onAttach;

  final Widget header;
  final Widget agreementCard;
  final List<ChatMessage> messages;
  final Future<bool> Function(String text) onSendMessage;
  final bool loading;
  final bool sending;
  final bool barter;
  final String hint;
  final String? emptyNotice;
  final bool newestFirst;
  final List<String> quickTemplates;

  @override
  State<PinnedChatScaffold> createState() => _PinnedChatScaffoldState();
}

class _PinnedChatScaffoldState extends State<PinnedChatScaffold> {
  final _input = TextEditingController();
  final _scrollCtrl = ScrollController();

  @override
  void initState() {
    super.initState();
    if (!widget.newestFirst && widget.messages.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom(animate: false));
    }
  }

  @override
  void didUpdateWidget(covariant PinnedChatScaffold oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.newestFirst &&
        (widget.messages.length > oldWidget.messages.length ||
            (oldWidget.loading && !widget.loading && widget.messages.isNotEmpty))) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _scrollToBottom(animate: oldWidget.messages.isNotEmpty),
      );
    }
  }

  void _scrollToBottom({bool animate = true}) {
    if (!mounted || !_scrollCtrl.hasClients) return;
    final max = _scrollCtrl.position.maxScrollExtent;
    if (max <= 0) return;
    if (animate) {
      _scrollCtrl.animateTo(
        max,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    } else {
      _scrollCtrl.jumpTo(max);
    }
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    _input.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || widget.sending) return;
    SakuMotion.tick();
    final ok = await widget.onSendMessage(text);
    if (ok && mounted) {
      _input.clear();
      if (!widget.newestFirst) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
      }
    }
  }

  Future<void> _attach() async {
    if (widget.sending) return;
    final ok = await widget.onAttach!(_input.text.trim());
    if (ok && mounted) _input.clear();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.canvasLight,
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          controller: _scrollCtrl,
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 16,
            children: [
              const BackArrowButton(),
              widget.header,
              widget.agreementCard,
              if (widget.loading && widget.messages.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else ...[
                if (widget.emptyNotice != null && widget.messages.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      widget.emptyNotice!,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                ChatThread(
                  initial: widget.messages,
                  messages: widget.messages,
                  barter: widget.barter,
                  showComposer: false,
                  newestFirst: widget.newestFirst,
                  quickTemplates: widget.quickTemplates,
                ),
              ],
            ],
          ),
        ),
      ),
      bottomNavigationBar: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SafeArea(
          top: false,
          child: Container(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            color: AppColors.canvasLight,
            child: ChatComposer(
              controller: _input,
              hint: widget.hint,
              onSend: _send,
              sending: widget.sending,
              onAttach: widget.onAttach == null ? null : _attach,
              quickTemplates: widget.quickTemplates,
            ),
          ),
        ),
      ),
    );
  }
}

/// Kolom ketik gaya WhatsApp: kotak pesan membulat + tombol kirim bulat
/// hijau di sebelahnya.
class ChatComposer extends StatelessWidget {
  const ChatComposer({
    super.key,
    required this.controller,
    required this.onSend,
    this.hint = 'Ketik pesan...',
    this.sending = false,
    this.onAttach,
    this.quickTemplates = const [],
  });

  final TextEditingController controller;
  final VoidCallback onSend;
  final String hint;
  final bool sending;

  /// Bila diisi, tombol klip (lampirkan foto/dokumen) tampil di kolom ketik.
  final VoidCallback? onAttach;

  final List<String> quickTemplates;

  static const _defaultTemplates = [
    'Halo, saya ingin mengonfirmasi detail dan tenggat pengerjaan.',
    'Baik, ruang lingkup dan estimasi waktunya sudah sesuai.',
    'Progres sedang dikerjakan, akan segera saya kirimkan pembaruan.',
    'Tautan hasil kerja: https://drive.google.com/',
  ];

  void _openQuickTemplates(BuildContext context) {
    SakuMotion.tick();
    final items = quickTemplates.isNotEmpty ? quickTemplates : _defaultTemplates;
    showSakuSheet<void>(
      context,
      builder: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          const Text(
            'Sisipkan Pesan Cepat',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const Text(
            'Pilih draf pesan atau awalan tautan hasil kerja untuk langsung diisi ke kolom ketik.',
            style: TextStyle(
              fontSize: 12.5,
              color: AppColors.textSecondary,
            ),
          ),
          for (final tpl in items)
            SakuCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              onTap: () {
                final existing = controller.text.trim();
                final next = existing.isEmpty ? tpl : '$existing\n$tpl';
                controller.value = TextEditingValue(
                  text: next,
                  selection: TextSelection.collapsed(offset: next.length),
                );
                Navigator.of(ctx).pop();
              },
              child: Row(
                children: [
                  const SakuIcon(
                    SakuIcons.plus,
                    size: 16,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      tpl,
                      style: const TextStyle(
                        fontSize: 13,
                        height: 18 / 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Gaya WhatsApp: kotak pesan membulat (pesan cepat, lampiran, teks) +
    // tombol kirim bulat hijau di sebelahnya.
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      spacing: 8,
      children: [
        Expanded(
          // Tanpa `alignment`: Container ber-alignment melebar ke tinggi
          // maksimum, sehingga di bottomBar kolom ketik memenuhi layar.
          child: Container(
            padding: const EdgeInsets.fromLTRB(6, 0, 12, 0),
            constraints: const BoxConstraints(minHeight: 46),
            decoration: BoxDecoration(
              color: AppColors.cardSurface,
              borderRadius: BorderRadius.circular(AppRadius.pill),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x14000000),
                  blurRadius: 4,
                  offset: Offset(0, 1),
                ),
              ],
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                IconButton(
                  key: const Key('chat-quick-insert'),
                  tooltip: 'Sisipkan pesan cepat atau tautan',
                  onPressed: () => _openQuickTemplates(context),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(width: 36, height: 44),
                  visualDensity: VisualDensity.compact,
                  icon: const SakuIcon(
                    SakuIcons.plus,
                    size: 20,
                    color: AppColors.textSecondary,
                  ),
                ),
                if (onAttach != null)
                  IconButton(
                    key: const Key('chat-attach'),
                    tooltip: 'Lampirkan foto atau dokumen',
                    onPressed: sending ? null : onAttach,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(width: 36, height: 44),
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(
                      Icons.attach_file_rounded,
                      size: 20,
                      color: AppColors.textSecondary,
                    ),
                  ),
                const SizedBox(width: 2),
                Expanded(
                  child: TextField(
                    key: const Key('chat-input'),
                    controller: controller,
                    onSubmitted: (_) => onSend(),
                    textInputAction: TextInputAction.send,
                    minLines: 1,
                    maxLines: 4,
                    textAlignVertical: TextAlignVertical.center,
                    style: const TextStyle(
                      fontSize: 14,
                      color: AppColors.textPrimary,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: false,
                      contentPadding: const EdgeInsets.symmetric(vertical: 11),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      hintText: hint,
                      hintMaxLines: 1,
                      hintStyle: const TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Material(
          color: AppColors.primary,
          shape: const CircleBorder(),
          child: IconButton(
            key: const Key('chat-send'),
            tooltip: 'Kirim',
            onPressed: sending ? null : onSend,
            constraints: const BoxConstraints.tightFor(width: 46, height: 46),
            icon: sending
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const SakuIcon(SakuIcons.send, size: 20, color: Colors.white),
          ),
        ),
      ],
    );
  }
}

/// [ChatComposer] yang menempel di bawah layar dan ikut naik di atas
/// keyboard. Pasang di `SakuScreen.bottomBar`.
class ChatComposerBar extends StatelessWidget {
  const ChatComposerBar({
    super.key,
    required this.controller,
    required this.onSend,
    this.hint = 'Ketik pesan...',
    this.sending = false,
    this.onAttach,
  });

  final TextEditingController controller;
  final VoidCallback onSend;
  final String hint;
  final bool sending;

  /// Bila diisi, tombol klip (lampirkan foto/dokumen) tampil di kolom ketik.
  final VoidCallback? onAttach;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ColoredBox(
        color: AppColors.canvasLight,
        child: SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(12, 8, 12, 10),
          // bottomNavigationBar memberi batas tinggi longgar; paksa setinggi isi.
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ChatComposer(
                controller: controller,
                onSend: onSend,
                hint: hint,
                sending: sending,
                onAttach: onAttach,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum TimelineState { done, current, pending }

/// Timeline status vertikal (Figma "Milestone timeline"): ✓ selesai,
/// ● berjalan (bold), ○ menunggu (abu). Teks 12/17.
class StatusTimeline extends StatelessWidget {
  const StatusTimeline({super.key, required this.items});

  final List<(String, TimelineState)> items;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.cardSurface,
        borderRadius: AppRadius.cardBr,
        border: Border.all(color: AppColors.borderLight),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          for (var i = 0; i < items.length; i++)
            FadeSlideIn(
              index: i,
              offset: 6,
              child: Text(
                '${switch (items[i].$2) {
                  TimelineState.done => '✓',
                  TimelineState.current => '●',
                  TimelineState.pending => '○',
                }}  ${items[i].$1}',
                style: TextStyle(
                  fontSize: 12,
                  height: 17 / 12,
                  fontWeight: items[i].$2 == TimelineState.current
                      ? FontWeight.w700
                      : FontWeight.w500,
                  color: items[i].$2 == TimelineState.pending
                      ? AppColors.textSecondary
                      : AppColors.primary,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Kartu hitung mundur gelap (Figma "Countdown timer" / "Estimated
/// completion"). Angka berdetak tiap detik.
class CountdownCard extends StatefulWidget {
  const CountdownCard({
    super.key,
    required this.label,
    required this.remaining,
    this.note,
    this.color = AppColors.accent,
    this.showDays = false,
    this.fontSize = 22,
  });

  final String label;
  final Duration remaining;
  final String? note;
  final Color color;

  /// Format "02 Hari : 14 Jam : 30 Menit" (true) atau
  /// "04 Jam : 32 Menit : 15 Detik" (false).
  final bool showDays;
  final double fontSize;

  @override
  State<CountdownCard> createState() => _CountdownCardState();
}

class _CountdownCardState extends State<CountdownCard> {
  late Duration _left = widget.remaining;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        _left = _left > const Duration(seconds: 1)
            ? _left - const Duration(seconds: 1)
            : Duration.zero;
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _two(int n) => n.toString().padLeft(2, '0');

  String get _text {
    if (widget.showDays) {
      return '${_two(_left.inDays)} Hari : ${_two(_left.inHours % 24)} Jam : '
          '${_two(_left.inMinutes % 60)} Menit';
    }
    return '${_two(_left.inHours)} Jam : ${_two(_left.inMinutes % 60)} Menit : '
        '${_two(_left.inSeconds % 60)} Detik';
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: const BoxDecoration(
        color: AppColors.deepCanvas,
        borderRadius: AppRadius.cardBr,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          Text(
            widget.label,
            style: const TextStyle(
              fontSize: 10,
              height: 14 / 10,
              fontWeight: FontWeight.w700,
              color: AppColors.textMuted,
            ),
          ),
          Semantics(
            liveRegion: false,
            label: 'Sisa waktu $_text',
            excludeSemantics: true,
            child: Text(
              _text,
              style: TextStyle(
                fontSize: widget.fontSize,
                height: 31 / 22,
                fontWeight: FontWeight.w700,
                color: widget.color,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          if (widget.note != null)
            Text(
              widget.note!,
              style: const TextStyle(
                fontSize: 12,
                height: 17 / 12,
                color: AppColors.bannerBody,
              ),
            ),
        ],
      ),
    );
  }
}

/// Baris rincian "Harga jasa ……… Rp 50.000".
class AmountRow extends StatelessWidget {
  const AmountRow(this.label, this.value, {super.key, this.total = false});

  final String label;
  final String value;
  final bool total;

  @override
  Widget build(BuildContext context) {
    final style = total
        ? const TextStyle(
            fontSize: 18,
            height: 25 / 18,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          )
        : const TextStyle(
            fontSize: 13, height: 18 / 13, color: AppColors.textSecondary);
    return Row(
      children: [
        Expanded(child: Text(label, style: style)),
        Text(value, style: style),
      ],
    );
  }
}

/// Opsi pilihan berbingkai (metode bayar, jenis kompensasi): terpilih =
/// latar hijau muda + ◉ #047857; lainnya putih berborder + ○ abu.
class SelectableOption extends StatelessWidget {
  const SelectableOption({
    super.key,
    required this.title,
    this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.primaryPressed : AppColors.textSecondary;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: selected,
      label: subtitle == null ? title : '$title, $subtitle',
      excludeSemantics: true,
      child: PressableScale(
        scale: 0.985,
        onTap: () {
          SakuMotion.tick();
          onTap();
        },
        child: AnimatedContainer(
          duration: SakuMotion.base,
          curve: SakuMotion.curve,
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: selected ? AppColors.primarySurface : AppColors.cardSurface,
            borderRadius: AppRadius.cardBr,
            border: Border.all(
              color:
                  selected ? AppColors.primarySurface : AppColors.borderLight,
            ),
          ),
          child: Text(
            '${selected ? '◉' : '○'} $title'
            '${subtitle != null ? '\n    $subtitle' : ''}',
            style: TextStyle(
              fontSize: 12,
              height: 17 / 12,
              fontWeight: FontWeight.w500,
              color: color,
            ),
          ),
        ),
      ),
    );
  }
}

/// Bilah progres 6 px (Figma "Progress 75%"): mengisi dari 0 ke [value]
/// dalam 700 ms saat tampil, dan beranimasi saat nilai berubah.
class SakuProgressBar extends StatelessWidget {
  const SakuProgressBar({
    super.key,
    required this.value,
    this.color = AppColors.primary,
    this.height = 6,
  });

  final double value;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      value: '${(value * 100).round()}%',
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: value.clamp(0, 1)),
        duration: SakuMotion.reduced(context)
            ? Duration.zero
            : const Duration(milliseconds: 700),
        curve: SakuMotion.curve,
        builder: (_, v, __) => ClipRRect(
          borderRadius: BorderRadius.circular(height / 2),
          child: Stack(
            children: [
              Container(height: height, color: AppColors.borderLight),
              FractionallySizedBox(
                widthFactor: v,
                child: Container(
                  height: height,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(height / 2),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Pilihan segmen sebaris di dalam kotak hijau (Figma "+6 Jam ◉ +12 Jam
/// +24 Jam").
class InlineChoice extends StatelessWidget {
  const InlineChoice({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
  });

  final List<String> options;
  final int selected;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: const BoxDecoration(
        color: AppColors.primarySurface,
        borderRadius: AppRadius.cardBr,
      ),
      child: Row(
        children: [
          for (var i = 0; i < options.length; i++)
            Expanded(
              child: Semantics(
                inMutuallyExclusiveGroup: true,
                checked: i == selected,
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () {
                    SakuMotion.tick();
                    onChanged(i);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: AnimatedDefaultTextStyle(
                      duration: SakuMotion.fast,
                      style: TextStyle(
                        fontSize: 12,
                        height: 17 / 12,
                        fontWeight:
                            i == selected ? FontWeight.w700 : FontWeight.w500,
                        color: AppColors.primaryPressed,
                      ),
                      child:
                          Text(i == selected ? '◉ ${options[i]}' : options[i]),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Lingkaran sukses 64 px dengan ✓ (Figma "Success icon"). Muncul sekali
/// dengan skala 0.7 → 1 (easeOutBack, 420 ms) — perayaan kecil, tidak heboh.
class SuccessBadge extends StatelessWidget {
  const SuccessBadge(
      {super.key,
      this.color = AppColors.primary,
      this.surface = AppColors.primarySurface});

  final Color color;
  final Color surface;

  @override
  Widget build(BuildContext context) {
    final badge = Container(
      width: 64,
      height: 64,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: surface, shape: BoxShape.circle),
      child: SakuIcon(SakuIcons.check, size: 32, color: color),
    );
    if (SakuMotion.reduced(context)) return badge;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.7, end: 1),
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutBack,
      builder: (_, s, child) => Transform.scale(scale: s, child: child),
      child: badge,
    );
  }
}

/// Rating bintang 32 px amber (Figma "★ ★ ★ ★ ★"); bintang yang dipilih
/// membesar sebentar.
class StarRating extends StatelessWidget {
  const StarRating({super.key, required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 14,
      children: [
        for (var i = 1; i <= 5; i++)
          Semantics(
            button: true,
            selected: i <= value,
            label: 'Beri $i bintang',
            excludeSemantics: true,
            child: PressableScale(
              scale: 0.85,
              onTap: () {
                SakuMotion.tick();
                onChanged(i);
              },
              child: AnimatedSwitcher(
                duration: SakuMotion.fast,
                transitionBuilder: (c, a) =>
                    ScaleTransition(scale: a, child: c),
                child: Text(
                  i <= value ? '★' : '☆',
                  key: ValueKey(i <= value),
                  style: const TextStyle(
                    fontSize: 32,
                    height: 45 / 32,
                    fontWeight: FontWeight.w700,
                    color: AppColors.warning,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
