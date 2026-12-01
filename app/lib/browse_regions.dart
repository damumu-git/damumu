import 'package:flutter/material.dart';

import 'app_theme.dart';
import 'event_service.dart';
import 'l10n.dart';

typedef BrowseRegion = ({String? city, String? district, String? ward});

class BrowseRegionFields extends StatelessWidget {
  const BrowseRegionFields({
    required this.regions,
    required this.value,
    required this.onChanged,
    super.key,
  });

  final List<AdministrativeRegion> regions;
  final BrowseRegion value;
  final ValueChanged<BrowseRegion> onChanged;

  @override
  Widget build(BuildContext context) {
    final language = Localizations.localeOf(context).languageCode;
    Map<String, String> names(int level, String? parent) => {
      for (final region in regions)
        if (region.level == level &&
            (level == 1 || region.parentCode == parent))
          region.code: region.displayName(language),
    };
    final cities = names(1, null);
    final districts = names(2, value.city);
    final wards = names(3, value.district);
    return Row(
      children: [
        Expanded(
          child: CatalogSelect(
            label: context.tr('regionProvince'),
            value: value.city,
            options: cities,
            onChanged: (code) =>
                onChanged((city: code, district: null, ward: null)),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: CatalogSelect(
            label: context.tr('regionMunicipality'),
            value: value.district,
            options: districts,
            onChanged: (code) =>
                onChanged((city: value.city, district: code, ward: null)),
          ),
        ),
        if (wards.isNotEmpty) ...[
          const SizedBox(width: 8),
          Expanded(
            child: CatalogSelect(
              label: context.tr('regionWard'),
              value: value.ward,
              options: {
                for (final entry in wards.entries)
                  entry.key: regionNameWithoutParent(
                    entry.value,
                    districts[value.district] ?? '',
                  ),
              },
              onChanged: (code) => onChanged((
                city: value.city,
                district: value.district,
                ward: code,
              )),
            ),
          ),
        ],
      ],
    );
  }
}

class CatalogSelect extends StatelessWidget {
  const CatalogSelect({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    super.key,
  });

  final String label;
  final String? value;
  final Map<String, String> options;
  final ValueChanged<String?> onChanged;
  bool get enabled => options.isNotEmpty;

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    tooltip: label,
    enabled: enabled,
    position: PopupMenuPosition.under,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    onSelected: (selection) => onChanged(selection.isEmpty ? null : selection),
    itemBuilder: (context) => [
      CheckedPopupMenuItem(
        value: '',
        checked: value == null,
        child: Text(context.tr('discoverAll')),
      ),
      for (final option
          in (options.entries.toList()
            ..sort((a, b) => a.value.compareTo(b.value))))
        CheckedPopupMenuItem(
          value: option.key,
          checked: value == option.key,
          child: Text(option.value),
        ),
    ],
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: enabled
            ? AppPalette.soft
            : Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall,
                ),
                Text(
                  options[value] ?? context.tr('discoverAll'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: enabled ? null : Theme.of(context).disabledColor,
                  ),
                ),
              ],
            ),
          ),
          Icon(
            Icons.keyboard_arrow_down_rounded,
            size: 16,
            color: enabled ? null : Theme.of(context).disabledColor,
          ),
        ],
      ),
    ),
  );
}
