import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/request_contact_service.dart';
import 'app_button.dart';

class RequestContactButton extends StatefulWidget {
  const RequestContactButton({
    super.key,
    required this.type,
    required this.requestId,
    required this.accepted,
    this.service,
  });

  final RequestContactType type;
  final String requestId;
  final bool accepted;
  final RequestContactService? service;

  @override
  State<RequestContactButton> createState() => _RequestContactButtonState();
}

class _RequestContactButtonState extends State<RequestContactButton> {
  late final RequestContactService _service =
      widget.service ?? RequestContactService();
  bool _loading = false;

  void _message(String value) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  Future<void> _appeler() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final phone = await _service.obtenirTelephone(
        type: widget.type,
        requestId: widget.requestId,
      );
      if (!mounted) return;
      if (phone == null || phone.trim().isEmpty) {
        _message('Le numéro de contact est indisponible.');
        return;
      }
      final tel = phone.replaceAll(RegExp(r'[^\d+]'), '');
      final uri = Uri(scheme: 'tel', path: tel);
      if (!await launchUrl(uri)) {
        _message('Impossible de lancer l’appel sur cet appareil.');
      }
    } on RequestContactException catch (error) {
      if (mounted) _message(error.message);
    } on Exception {
      if (mounted) {
        _message('Impossible d’obtenir le numéro. Réessayez.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.accepted) {
      return const Text('Le numéro est communiqué après l’acceptation.');
    }
    return AppButton(
      label: 'Appeler',
      icon: Icons.call_outlined,
      onPressed: _loading ? null : _appeler,
    );
  }
}
