import 'package:flutter/material.dart';

import '../../core/db/database.dart';
import '../theme/app_colors.dart';
import 'select_field.dart';
import 'side_panel.dart';

class KeySelectField extends StatelessWidget {
  final String? value;
  final List<Identity> identities;
  final ValueChanged<String?>? onChanged;
  final String? Function(String?)? validator;
  final String label;

  const KeySelectField({
    super.key,
    required this.value,
    required this.identities,
    required this.onChanged,
    this.validator,
    this.label = 'SSH key',
  });

  @override
  Widget build(BuildContext context) {
    return FormField<String?>(
      initialValue: value,
      validator: validator,
      builder: (field) {
        final hasKeys = identities.isNotEmpty;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (hasKeys)
              SelectField<String?>(
                value: field.value,
                label: label,
                icon: Icons.vpn_key_outlined,
                searchable: identities.length >= 8,
                options: [
                  for (final identity in identities)
                    SelectOption<String?>(
                      identity.id,
                      identity.name,
                      subtitle: identity.comment.isEmpty
                          ? null
                          : identity.comment,
                      icon: Icons.vpn_key_outlined,
                    ),
                ],
                onChanged: (v) {
                  field.didChange(v);
                  onChanged?.call(v);
                },
              )
            else
              LabeledField(
                label: label,
                child: NoteText(
                  'You have no keys yet. Add one on the Keys page first.',
                  color: AppColors.warning,
                ),
              ),
            if (field.hasError)
              Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Text(
                  field.errorText!,
                  style: TextStyle(fontSize: 12.5, color: AppColors.danger),
                ),
              ),
          ],
        );
      },
    );
  }
}
