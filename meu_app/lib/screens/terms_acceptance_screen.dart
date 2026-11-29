
part of '../main.dart';

Future<bool> requestTermsAcceptance(
  BuildContext context,
  String email,
) async {
  final service = TermsService.instance;

  if (await service.hasAccepted(email)) {
    return true;
  }

  if (!context.mounted) return false;

  final accepted = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const TermsAcceptanceDialog(),
  );

  if (accepted != true) return false;

  await service.accept(email);

  return true;
}

class TermsAcceptanceDialog extends StatefulWidget {
  const TermsAcceptanceDialog({super.key});

  @override
  State<TermsAcceptanceDialog> createState() =>
      _TermsAcceptanceDialogState();
}

class _TermsAcceptanceDialogState
    extends State<TermsAcceptanceDialog> {
  bool termsAccepted = false;
  bool privacyAccepted = false;

  bool get canContinue =>
      termsAccepted && privacyAccepted;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
      ),
      title: Column(
        children: [
          Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              color: softGreen,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.verified_user_outlined,
              color: green,
              size: 34,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Termos e Privacidade',
            textAlign: TextAlign.center,
            style: type(23, bold: true),
          ),
          const SizedBox(height: 8),
          Text(
            'Antes de continuar, leia e confirme '
            'os documentos abaixo.',
            textAlign: TextAlign.center,
            style: type(12, color: muted),
          ),
        ],
      ),
      content: SizedBox(
        width: 340,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _documentCard(
              icon: Icons.description_outlined,
              title: 'Termos de Uso',
              description: 'Ler documento completo',
              confirmation:
                  'Li e concordo com os Termos de Uso.',
              checked: termsAccepted,
              page: const TermsScreen(),
              onChanged: (value) {
                setState(() {
                  termsAccepted = value ?? false;
                });
              },
            ),
            const SizedBox(height: 12),
            _documentCard(
              icon: Icons.privacy_tip_outlined,
              title: 'Política de Privacidade',
              description: 'Ler documento completo',
              confirmation:
                  'Li e estou ciente da Política de Privacidade.',
              checked: privacyAccepted,
              page: const PrivacyPolicyScreen(),
              onChanged: (value) {
                setState(() {
                  privacyAccepted = value ?? false;
                });
              },
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: green,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    vertical: 15,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius:
                        BorderRadius.circular(12),
                  ),
                ),
                onPressed: canContinue
                    ? () => Navigator.pop(context, true)
                    : null,
                child: const Text(
                  'Aceitar e continuar',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            TextButton(
              onPressed: () =>
                  Navigator.pop(context, false),
              child: Text(
                'Recusar e sair',
                style: type(13, color: muted),
              ),
            ),
            Text(
              'Termos v${TermsService.currentVersion} '
              '· Privacidade v${TermsService.privacyVersion}',
              textAlign: TextAlign.center,
              style: type(10, color: muted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _documentCard({
    required IconData icon,
    required String title,
    required String description,
    required String confirmation,
    required bool checked,
    required Widget page,
    required ValueChanged<bool?> onChanged,
  }) {
    return Container(
      decoration: BoxDecoration(
        border: Border.all(
          color: checked ? green : line,
        ),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 6,
            ),
            leading: Icon(
              icon,
              color: green,
              size: 28,
            ),
            title: Text(
              title,
              style: type(14, bold: true),
            ),
            subtitle: Text(
              description,
              style: type(11, color: muted),
            ),
            trailing: Icon(
              Icons.chevron_right,
              color: muted,
            ),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => page,
                ),
              );
            },
          ),
          Divider(
            height: 1,
            color: line,
          ),
          CheckboxListTile(
            value: checked,
            activeColor: green,
            controlAffinity:
                ListTileControlAffinity.leading,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 4,
            ),
            title: Text(
              confirmation,
              style: type(12),
            ),
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}
