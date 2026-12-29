import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/transactions/domain/transaction_filter.dart'
    show normalizeForSearch;

/// Clientes que se sugieren a la vez.
const int _suggested = 3;

/// Lo más largo que puede ser un nombre, y qué se cobra o se compra. Son los
/// topes del servidor: con más, no lo guardaría.
const int nameLength = 120;
const int conceptLength = 200;

/// Si [name] alcanza para reconocer a alguien.
bool isName(String name) => name.trim().length >= 2;

/// El cliente de una factura o una cotización, con los que ya tienes a un
/// toque: se escribe menos y siempre igual.
class ClientField extends ConsumerWidget {
  const ClientField({
    required this.controller,
    required this.onChanged,
    required this.next,
    super.key,
    this.error,
  });

  final TextEditingController controller;
  final VoidCallback onChanged;

  /// El campo que sigue.
  final FocusNode next;
  final String? error;

  /// Los de las facturas más recientes que empiezan a parecerse a lo escrito.
  List<String> _suggestions(WidgetRef ref) {
    final typed = normalizeForSearch(controller.text);
    final known = {
      for (final i in ref.watch(invoicesProvider).value ?? const <Invoice>[])
        i.client: normalizeForSearch(i.client),
    };
    return known.entries
        .where((e) => e.value.contains(typed) && e.value != typed)
        .map((e) => e.key)
        .take(_suggested)
        .toList();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final suggestions = _suggestions(ref);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppField(
          label: '¿Quién es el cliente?',
          hint: 'Ej. Estudio Alameda S.A.S.',
          controller: controller,
          autofocus: true,
          maxLength: nameLength,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          error: error,
          onChanged: (_) => onChanged(),
          onSubmitted: (_) => next.requestFocus(),
        ),
        if (suggestions.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.xs),
            child: Semantics(
              container: true,
              explicitChildNodes: true,
              label: 'Clientes que ya tienes',
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: AppSpace.side,
                child: Row(
                  spacing: AppSpace.xs,
                  children: [
                    for (final name in suggestions)
                      AppChip(
                        label: name,
                        onTap: () {
                          Haptics.select();
                          controller.text = name;
                          onChanged();
                          next.requestFocus();
                        },
                      ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
