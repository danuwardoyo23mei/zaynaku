import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

class SearchableDropdownOption<T> {
  const SearchableDropdownOption({
    required this.value,
    required this.label,
    this.subtitle,
    this.leading,
    this.searchTerms = '',
  });

  final T value;
  final String label;
  final String? subtitle;
  final Widget? leading;
  final String searchTerms;

  bool matches(String query) {
    if (query.isEmpty) return true;
    final q = query.toLowerCase();
    return label.toLowerCase().contains(q) ||
        (subtitle?.toLowerCase().contains(q) ?? false) ||
        searchTerms.toLowerCase().contains(q);
  }
}

/// Type-to-filter inline dropdown field designed for fast mobile & bottom-sheet input.
/// Tapping opens an inline searchable dropdown list and lets the user type immediately
/// without needing to backspace the previous selection.
class SearchableDropdownField<T> extends StatefulWidget {
  const SearchableDropdownField({
    super.key,
    required this.label,
    required this.options,
    required this.selectedValue,
    required this.onChanged,
    this.hintText = 'Ketik untuk mencari...',
    this.emptyText = 'Tidak ada pilihan yang cocok',
    this.prefixIcon,
  });

  final String label;
  final List<SearchableDropdownOption<T>> options;
  final T? selectedValue;
  final ValueChanged<T> onChanged;
  final String hintText;
  final String emptyText;
  final IconData? prefixIcon;

  @override
  State<SearchableDropdownField<T>> createState() =>
      _SearchableDropdownFieldState<T>();
}

class _SearchableDropdownFieldState<T>
    extends State<SearchableDropdownField<T>> {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  bool _isOpen = false;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _syncTextWithSelection();
    _focusNode.addListener(_handleFocusChange);
  }

  @override
  void didUpdateWidget(covariant SearchableDropdownField<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_isOpen &&
        (oldWidget.selectedValue != widget.selectedValue ||
            oldWidget.options.length != widget.options.length ||
            (_selectedOption?.label ?? '') != _controller.text)) {
      _syncTextWithSelection();
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_handleFocusChange);
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  SearchableDropdownOption<T>? get _selectedOption {
    for (final opt in widget.options) {
      if (opt.value == widget.selectedValue) return opt;
    }
    return null;
  }

  void _syncTextWithSelection() {
    final selected = _selectedOption;
    _controller.text = selected?.label ?? '';
  }

  void _handleFocusChange() {
    if (!mounted) return;
    if (_focusNode.hasFocus) {
      if (!_isOpen) {
        setState(() {
          _isOpen = true;
          _query = '';
          _controller.clear();
        });
      }
    } else if (_isOpen) {
      setState(() {
        _isOpen = false;
        _query = '';
        _syncTextWithSelection();
      });
    }
  }

  void _toggleDropdown() {
    if (_isOpen) {
      _focusNode.unfocus();
      setState(() {
        _isOpen = false;
        _query = '';
        _syncTextWithSelection();
      });
    } else {
      _focusNode.requestFocus();
      setState(() {
        _isOpen = true;
        _query = '';
        _controller.clear();
      });
    }
  }

  void _selectOption(SearchableDropdownOption<T> option) {
    widget.onChanged(option.value);
    _focusNode.unfocus();
    setState(() {
      _isOpen = false;
      _query = '';
      _controller.text = option.label;
    });
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selectedOption;
    final filtered =
        widget.options.where((o) => o.matches(_query)).toList();

    return TapRegion(
      onTapOutside: (_) {
        if (_isOpen) {
          _focusNode.unfocus();
        }
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _controller,
            focusNode: _focusNode,
            onTap: () {
              if (!_isOpen) {
                setState(() {
                  _isOpen = true;
                  _query = '';
                  _controller.clear();
                });
              }
            },
            onChanged: (value) {
              setState(() {
                _isOpen = true;
                _query = value.trim();
              });
            },
            onSubmitted: (_) {
              if (filtered.length == 1) {
                _selectOption(filtered.first);
              }
            },
            decoration: InputDecoration(
              labelText: widget.label,
              hintText: _isOpen
                  ? (selected != null
                      ? '${selected.label} (${widget.hintText})'
                      : widget.hintText)
                  : widget.hintText,
              isDense: true,
              prefixIcon: _isOpen
                  ? const Icon(Icons.search_rounded, size: 20)
                  : (selected?.leading != null
                      ? Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: selected!.leading,
                        )
                      : (widget.prefixIcon != null
                          ? Icon(widget.prefixIcon, size: 20)
                          : null)),
              prefixIconConstraints:
                  const BoxConstraints(minWidth: 40, minHeight: 36),
              suffixIcon: IconButton(
                icon: Icon(
                  _isOpen
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                ),
                onPressed: _toggleDropdown,
              ),
            ),
          ),
          if (_isOpen) ...[
            const SizedBox(height: 6),
            Container(
              constraints: const BoxConstraints(maxHeight: 200),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: AppColors.primarySage.withValues(alpha: 0.45),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Material(
                color: Theme.of(context).colorScheme.surface,
                borderRadius: BorderRadius.circular(14),
                clipBehavior: Clip.antiAlias,
                child: filtered.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(14),
                        child: Text(
                          widget.emptyText,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      )
                    : SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (var idx = 0; idx < filtered.length; idx++) ...[
                              if (idx > 0) const Divider(height: 1),
                              Builder(
                                builder: (ctx) {
                                  final opt = filtered[idx];
                                  final isSelected =
                                      opt.value == widget.selectedValue;
                                  return ListTile(
                                    dense: true,
                                    visualDensity: VisualDensity.compact,
                                    selected: isSelected,
                                    selectedTileColor: AppColors.primarySage
                                        .withValues(alpha: 0.1),
                                    leading: opt.leading,
                                    title: Text(
                                      opt.label,
                                      style: Theme.of(ctx)
                                          .textTheme
                                          .bodyMedium
                                          ?.copyWith(
                                            fontWeight: isSelected
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                          ),
                                    ),
                                    subtitle: opt.subtitle != null
                                        ? Text(
                                            opt.subtitle!,
                                            style: Theme.of(ctx)
                                                .textTheme
                                                .bodySmall,
                                          )
                                        : null,
                                    trailing: isSelected
                                        ? const Icon(
                                            Icons.check_rounded,
                                            size: 18,
                                            color: AppColors.primarySage,
                                          )
                                        : null,
                                    onTap: () => _selectOption(opt),
                                  );
                                },
                              ),
                            ],
                          ],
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
