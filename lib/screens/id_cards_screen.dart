import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../core/api_client.dart';
import '../core/downloads.dart';
import '../core/theme.dart';
import '../widgets/async_list.dart';
import '../widgets/neu.dart';

/// The signed-in person's own ID cards, with the photo and a PDF. Issuing and revoking stay on the web app.
class IdCardsScreen extends StatelessWidget {
  const IdCardsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final api = context.read<AuthService>().api.dio;
    return AsyncBody<List<dynamic>>(
      load: () async => (await api.get('/api/id-cards/me')).data as List,
      isEmpty: (c) => c.isEmpty,
      emptyText: 'No ID card has been issued to you yet.',
      builder: (context, cards, reload) => RefreshIndicator(
        onRefresh: reload,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          children: [for (final c in cards.cast<Map<String, dynamic>>()) _CardView(card: c, api: api)],
        ),
      ),
    );
  }
}

class _CardView extends StatefulWidget {
  const _CardView({required this.card, required this.api});

  final Map<String, dynamic> card;
  final Dio api;

  @override
  State<_CardView> createState() => _CardViewState();
}

class _CardViewState extends State<_CardView> {
  late final Future<Uint8List?> _photo = _loadPhoto();

  Future<Uint8List?> _loadPhoto() async {
    if (widget.card['hasPhoto'] != true) return null;
    try {
      final res = await widget.api.get<List<int>>('/api/id-cards/${widget.card['id']}/photo', options: Options(responseType: ResponseType.bytes));
      return Uint8List.fromList(res.data!);
    } catch (_) {
      return null;
    }
  }

  Future<void> _pdf() async {
    final card = widget.card;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final problem = await downloadAndOpen(widget.api, '/api/id-cards/${card['id']}/pdf', '${card['cardNo']}.pdf');
      if (problem != null) messenger.showSnackBar(SnackBar(content: Text(problem)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(apiErrorMessage(e, 'Could not download the ID card.'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final card = widget.card;
    final status = card['status'] as String? ?? '';
    final valid = status == 'ISSUED';
    const muted = TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: NeuBox(
        padding: EdgeInsets.zero,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            decoration: BoxDecoration(
              color: valid ? AppColors.primary : AppColors.onSurfaceVariant,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            ),
            child: Row(children: [
              const Text('SarasVidya', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600)),
              const Spacer(),
              Text(status, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.all(18),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              NeuBox(
                depth: NeuDepth.pressed,
                radius: 14,
                padding: const EdgeInsets.all(5),
                child: FutureBuilder<Uint8List?>(
                  future: _photo,
                  builder: (context, snap) => ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SizedBox(
                      width: 84,
                      height: 104,
                      child: snap.data != null
                          ? Image.memory(snap.data!, fit: BoxFit.cover)
                          : const Icon(Icons.person, size: 44, color: AppColors.outline),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(card['fullName'] as String? ?? '', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text('${card['personType']}${card['designation'] != null ? ' · ${card['designation']}' : ''}', style: muted),
                  if (card['personCode'] != null)
                    Text('ID ${card['personCode']}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: AppColors.primaryText)),
                  if (card['batchName'] != null) Text(card['batchName'] as String, style: muted),
                  const SizedBox(height: 8),
                  Text('Card ${card['cardNo']}', style: muted),
                  Text('Valid until ${card['validUntil']}', style: muted),
                ]),
              ),
            ]),
          ),
          if (card['revokedReason'] != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
              child: Text('Revoked: ${card['revokedReason']}', style: const TextStyle(fontSize: 13, color: AppColors.error)),
            ),
          if (valid)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
              child: NeuButton(label: 'Download PDF', icon: Icons.picture_as_pdf_outlined, onPressed: _pdf),
            ),
        ]),
      ),
    );
  }
}
