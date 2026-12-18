import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_decorations.dart';
import '../../core/theme/app_icons.dart';
import '../../core/utils/formatters.dart';
import '../../services/price_lookup.dart';
import '../../services/product_favorites_store.dart';
import '../../services/product_price_search_history_store.dart';
import '../../services/product_unit_price.dart';
import '../../services/price_search_service.dart';

/// Mencari informasi harga barang secara daring, terpisah dari peta toko.
class ProductPriceInfoScreen extends StatefulWidget {
  const ProductPriceInfoScreen({super.key});

  @override
  State<ProductPriceInfoScreen> createState() => _ProductPriceInfoScreenState();
}

enum _OfferSort { priceLowToHigh, priceHighToLow }

class _ProductPriceInfoScreenState extends State<ProductPriceInfoScreen> {
  final TextEditingController _query = TextEditingController();
  bool _missingQuery = false;
  bool _loading = false;
  String? _searched;
  String? _error;
  List<PriceOffer>? _offers;
  DateTime? _checkedAt;
  final ProductFavoritesStore _favoritesStore = ProductFavoritesStore();
  List<String> _favorites = <String>[];
  bool _favoritesLoaded = false;
  bool _favoritesSaving = false;
  String? _favoritesError;
  final ProductPriceSearchHistoryStore _historyStore =
      ProductPriceSearchHistoryStore();
  late final Future<void> _historyLoad;
  List<String> _searchHistory = <String>[];
  bool _historyLoaded = false;
  String? _historyError;
  bool _historySaving = false;
  bool _onlyPricedOffers = false;
  String? _selectedSource;
  _OfferSort _offerSort = _OfferSort.priceLowToHigh;
  int _requestId = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_loadFavorites());
    _historyLoad = _loadSearchHistory();
    unawaited(_historyLoad);
  }

  Future<void> _loadSearchHistory() async {
    try {
      final List<String> history = await _historyStore.load();
      if (!mounted) return;
      setState(() {
        _searchHistory = history;
        _historyLoaded = true;
      });
    } on PlatformException {
      if (!mounted) return;
      setState(() {
        _historyLoaded = true;
        _historyError = 'Riwayat pencarian tidak dapat dimuat.';
      });
    }
  }

  Future<void> _rememberSearch(String item) async {
    setState(() {
      _historySaving = true;
      _historyError = null;
    });
    try {
      final List<String> history = await _historyStore.add(item);
      if (!mounted) return;
      setState(() {
        _searchHistory = history;
        _historyLoaded = true;
        _historySaving = false;
        _historyError = null;
      });
    } on ProductPriceSearchHistoryException {
      if (!mounted) return;
      setState(() {
        _historyLoaded = true;
        _historySaving = false;
        _historyError = 'Riwayat pencarian gagal disimpan.';
      });
    } on PlatformException {
      if (!mounted) return;
      setState(() {
        _historyLoaded = true;
        _historySaving = false;
        _historyError = 'Penyimpanan riwayat pencarian tidak dapat diakses.';
      });
    }
  }

  Future<void> _clearSearchHistory() async {
    if (_historySaving) return;
    setState(() {
      _historySaving = true;
      _historyError = null;
    });
    try {
      await _historyStore.clear();
      if (!mounted) return;
      setState(() {
        _searchHistory = <String>[];
        _historySaving = false;
        _historyError = null;
      });
    } on ProductPriceSearchHistoryException {
      if (!mounted) return;
      setState(() {
        _historySaving = false;
        _historyError = 'Riwayat pencarian gagal dihapus.';
      });
    } on PlatformException {
      if (!mounted) return;
      setState(() {
        _historySaving = false;
        _historyError = 'Penyimpanan riwayat pencarian tidak dapat diakses.';
      });
    }
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _loadFavorites() async {
    try {
      final List<String> favorites = await _favoritesStore.load();
      if (!mounted) return;
      setState(() {
        _favorites = favorites;
        _favoritesLoaded = true;
      });
    } on PlatformException {
      if (!mounted) return;
      setState(() {
        _favoritesLoaded = true;
        _favoritesError = 'Favorit tidak dapat dimuat dari penyimpanan.';
      });
    }
  }

  bool _isFavorite(String item) => _favorites.any(
        (String favorite) =>
            favorite.toLowerCase() == item.trim().toLowerCase(),
      );

  Future<void> _toggleFavorite([String? value]) async {
    final String item = (value ?? _query.text).trim();
    if (item.isEmpty) {
      setState(() => _missingQuery = true);
      return;
    }
    if (!_favoritesLoaded || _favoritesSaving) return;

    final List<String> updated = List<String>.of(_favorites);
    if (_isFavorite(item)) {
      updated.removeWhere(
        (String favorite) => favorite.toLowerCase() == item.toLowerCase(),
      );
    } else {
      updated.add(item);
    }
    setState(() {
      _favoritesSaving = true;
      _favoritesError = null;
    });
    try {
      await _favoritesStore.save(updated);
      if (!mounted) return;
      setState(() {
        _favorites = updated;
        _favoritesSaving = false;
      });
    } on ProductFavoritesException {
      if (!mounted) return;
      setState(() {
        _favoritesSaving = false;
        _favoritesError = 'Favorit gagal disimpan. Silakan coba lagi.';
      });
    } on PlatformException {
      if (!mounted) return;
      setState(() {
        _favoritesSaving = false;
        _favoritesError = 'Penyimpanan favorit tidak dapat diakses.';
      });
    }
  }

  Future<void> _search([String? suggestion]) async {
    if (_loading) return;
    final String item = (suggestion ?? _query.text).trim();
    setState(() {
      _missingQuery = item.isEmpty;
      if (item.isNotEmpty) {
        _loading = true;
        _searched = item;
        _error = null;
        _offers = null;
        _checkedAt = null;
        _selectedSource = null;
        _onlyPricedOffers = false;
        _offerSort = _OfferSort.priceLowToHigh;
      }
    });
    if (item.isEmpty) return;

    _query.text = item;
    FocusScope.of(context).unfocus();
    await _historyLoad;
    if (!mounted) return;
    await _rememberSearch(item);
    if (!mounted) return;
    final PriceSearchService? service = context.read<PriceSearchService?>();
    if (service == null || !service.isConfigured) {
      setState(() => _loading = false);
      await _openGoogleShopping(item);
      return;
    }

    final int requestId = ++_requestId;
    try {
      final List<PriceOffer> offers = await service.search(item);
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _offers = offers;
        _checkedAt = service.fetchedAt(item) ?? DateTime.now();
        _loading = false;
      });
    } on PriceSearchException catch (e) {
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    }
  }

  Future<void> _openGoogleShopping(String item) async {
    final bool opened = await launchUrl(
      PriceLookup.searchUri(item),
      mode: LaunchMode.externalApplication,
    );
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Tidak dapat membuka pencarian harga.')),
      );
    }
  }

  Future<void> _openOffer(Uri uri) async {
    final bool opened = await launchUrl(
      uri,
      mode: LaunchMode.externalApplication,
    );
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Tidak dapat membuka penawaran.')),
      );
    }
  }

  Widget _googleSearchButton(String item) => Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => _openGoogleShopping(item),
          icon: const Icon(Icons.open_in_new, size: 18),
          label: const Text('Cari di Google Shopping'),
        ),
      );

  List<Widget> _results(TextTheme textTheme) {
    final String? item = _searched;
    if (item == null) return const <Widget>[];
    if (_loading) {
      return <Widget>[
        const SizedBox(height: AppSpacing.md),
        const Center(child: CircularProgressIndicator()),
        const SizedBox(height: AppSpacing.sm),
        Center(child: Text('Mencari harga "$item"...')),
      ];
    }
    if (_error != null) {
      return <Widget>[
        const SizedBox(height: AppSpacing.md),
        Text(_error!,
            style: textTheme.bodyMedium?.copyWith(color: AppColors.error)),
        _googleSearchButton(item),
      ];
    }

    final List<PriceOffer> offers = _offers ?? const <PriceOffer>[];
    if (offers.isEmpty) {
      return <Widget>[
        const SizedBox(height: AppSpacing.md),
        if (_checkedAt != null) _sourceAndTime(textTheme, _checkedAt!),
        Text('Belum ada penawaran harga untuk "$item".',
            style: textTheme.bodyMedium),
        _googleSearchButton(item),
      ];
    }

    final List<String> sources = offers
        .map((PriceOffer offer) => offer.source)
        .toSet()
        .toList()
      ..sort(
          (String a, String b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final List<PriceOffer> filtered = offers.where((PriceOffer offer) {
      if (_selectedSource != null && offer.source != _selectedSource) {
        return false;
      }
      return !_onlyPricedOffers || offer.price != null;
    }).toList()
      ..sort((PriceOffer a, PriceOffer b) {
        if (a.price == null || b.price == null) {
          if (a.price == null && b.price == null) return 0;
          return a.price == null ? 1 : -1;
        }
        return _offerSort == _OfferSort.priceLowToHigh
            ? a.price!.compareTo(b.price!)
            : b.price!.compareTo(a.price!);
      });
    final List<PriceOffer> priced =
        filtered.where((PriceOffer offer) => offer.price != null).toList();
    if (filtered.isEmpty) {
      return <Widget>[
        if (_checkedAt != null) _sourceAndTime(textTheme, _checkedAt!),
        const SizedBox(height: AppSpacing.md),
        _offerControls(sources),
        const SizedBox(height: AppSpacing.md),
        const Text('Tidak ada penawaran yang cocok dengan filter.'),
      ];
    }
    return <Widget>[
      if (_checkedAt != null) _sourceAndTime(textTheme, _checkedAt!),
      if (priced.isNotEmpty) ...[
        const SizedBox(height: AppSpacing.md),
        Text(
          'Harga terendah ${AppFormatters.rupiah(priced.first.price!)}'
          ' di ${priced.first.source}',
          style: textTheme.titleSmall,
        ),
      ],
      const SizedBox(height: AppSpacing.sm),
      _offerControls(sources),
      const SizedBox(height: AppSpacing.sm),
      for (final PriceOffer offer in filtered.take(8))
        _PriceOfferTile(
          offer: offer,
          onTap: offer.link == null ? null : () => _openOffer(offer.link!),
        ),
      _googleSearchButton(item),
      const SizedBox(height: AppSpacing.sm),
      Text(
        'Harga daring dapat berbeda dari harga di toko fisik.',
        style: textTheme.bodySmall?.copyWith(color: AppColors.coolGray),
      ),
    ];
  }

  String get _offerSortLabel => switch (_offerSort) {
        _OfferSort.priceLowToHigh => 'Harga terendah',
        _OfferSort.priceHighToLow => 'Harga tertinggi',
      };

  Widget _offerControls(List<String> sources) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilterChip(
                label: const Text('Harga tersedia'),
                selected: _onlyPricedOffers,
                onSelected: (bool selected) =>
                    setState(() => _onlyPricedOffers = selected),
              ),
              PopupMenuButton<_OfferSort>(
                tooltip: 'Urutkan penawaran',
                onSelected: (_OfferSort sort) =>
                    setState(() => _offerSort = sort),
                itemBuilder: (BuildContext context) =>
                    <PopupMenuEntry<_OfferSort>>[
                  const PopupMenuItem<_OfferSort>(
                      value: _OfferSort.priceLowToHigh,
                      child: Text('Harga terendah')),
                  const PopupMenuItem<_OfferSort>(
                      value: _OfferSort.priceHighToLow,
                      child: Text('Harga tertinggi')),
                ],
                child: Chip(
                  avatar: const Icon(Icons.sort, size: 18),
                  label: Text(_offerSortLabel),
                ),
              ),
            ],
          ),
          if (sources.length > 1) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Filter penjual',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                FilterChip(
                  label: const Text('Semua'),
                  selected: _selectedSource == null,
                  onSelected: (_) => setState(() => _selectedSource = null),
                ),
                for (final String source in sources)
                  FilterChip(
                    label: Text(source),
                    selected: _selectedSource == source,
                    onSelected: (_) => setState(
                      () => _selectedSource =
                          _selectedSource == source ? null : source,
                    ),
                  ),
              ],
            ),
          ],
        ],
      );

  Widget _sourceAndTime(TextTheme textTheme, DateTime checkedAt) => Padding(
        padding: const EdgeInsets.only(top: AppSpacing.md),
        child: Text(
          'Sumber: Google Shopping via SerpApi · '
          'Waktu pencarian: ${DateFormat('d MMM yyyy, HH:mm', 'id_ID').format(checkedAt)}',
          style: textTheme.bodySmall?.copyWith(color: AppColors.coolGray),
        ),
      );

  List<Widget> _favoriteWidgets(TextTheme textTheme) {
    if (_favoritesError != null) {
      return <Widget>[
        const SizedBox(height: AppSpacing.md),
        Text(
          _favoritesError!,
          style: textTheme.bodySmall?.copyWith(color: AppColors.error),
        ),
      ];
    }
    if (!_favoritesLoaded || _favorites.isEmpty) {
      return const <Widget>[];
    }
    return <Widget>[
      const SizedBox(height: AppSpacing.lg),
      Text('Barang favorit', style: textTheme.titleMedium),
      const SizedBox(height: AppSpacing.sm),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final String favorite in _favorites)
            InputChip(
              avatar: const Icon(Icons.bookmark, size: 18),
              label: Text(favorite),
              onPressed: _loading ? null : () => _search(favorite),
              onDeleted:
                  _favoritesSaving ? null : () => _toggleFavorite(favorite),
              deleteButtonTooltipMessage: 'Hapus favorit $favorite',
            ),
        ],
      ),
    ];
  }

  List<Widget> _historyWidgets(TextTheme textTheme) {
    if (_historyError != null) {
      return <Widget>[
        const SizedBox(height: AppSpacing.md),
        Text(
          _historyError!,
          style: textTheme.bodySmall?.copyWith(color: AppColors.error),
        ),
      ];
    }
    if (!_historyLoaded || _searchHistory.isEmpty) {
      return const <Widget>[];
    }
    return <Widget>[
      const SizedBox(height: AppSpacing.lg),
      Row(
        children: [
          Expanded(
            child: Text('Riwayat pencarian', style: textTheme.titleMedium),
          ),
          TextButton(
            onPressed: _historySaving ? null : _clearSearchHistory,
            child: const Text('Hapus'),
          ),
        ],
      ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final String item in _searchHistory)
            ActionChip(
              avatar: const Icon(Icons.history, size: 18),
              label: Text(item),
              onPressed: _loading ? null : () => _search(item),
            ),
        ],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Informasi Harga Barang')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            Text(
              'Cari harga barang dari penjual online. Harga per satuan '
              'ditampilkan bila ukuran kemasannya dapat dikenali.',
              style: textTheme.bodyMedium,
            ),
            const SizedBox(height: AppSpacing.md),
            Container(
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: AppDecorations.card(),
              child: Column(
                children: [
                  TextField(
                    controller: _query,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _search(),
                    decoration: InputDecoration(
                      labelText: 'Nama barang',
                      hintText: 'Contoh: minyak goreng 1 liter',
                      prefixIcon: Icon(AppIcons.search),
                      errorText: _missingQuery ? 'Masukkan nama barang.' : null,
                    ),
                    onChanged: (_) {
                      setState(() => _missingQuery = false);
                    },
                  ),
                  const SizedBox(height: AppSpacing.md),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _loading ? null : () => _search(),
                      icon: const Icon(Icons.search),
                      label: const Text('Cari Harga'),
                    ),
                  ),
                ],
              ),
            ),
            if (_query.text.trim().isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              OutlinedButton.icon(
                onPressed: !_favoritesLoaded || _favoritesSaving
                    ? null
                    : () => _toggleFavorite(),
                icon: Icon(
                  _isFavorite(_query.text)
                      ? Icons.bookmark
                      : Icons.bookmark_border,
                ),
                label: Text(
                  _isFavorite(_query.text)
                      ? 'Hapus dari Favorit'
                      : 'Simpan Barang Favorit',
                ),
              ),
            ],
            ..._historyWidgets(textTheme),
            ..._favoriteWidgets(textTheme),
            if (_searched == null) ...[
              const SizedBox(height: AppSpacing.lg),
              Text('Barang populer', style: textTheme.titleMedium),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final String item in PriceLookup.quickItems)
                    ActionChip(
                      label: Text(item),
                      onPressed: _loading ? null : () => _search(item),
                    ),
                ],
              ),
            ],
            ..._results(textTheme),
          ],
        ),
      ),
    );
  }
}

class _PriceOfferTile extends StatelessWidget {
  const _PriceOfferTile({required this.offer, this.onTap});

  final PriceOffer offer;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    final ProductUnitPrice? unitPrice =
        ProductUnitPrice.fromTitle(offer.title, offer.price);
    return Card(
      key: ValueKey<String>('price-offer-${offer.title}'),
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: ListTile(
        onTap: onTap,
        minLeadingWidth: 72,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: 8),
        leading: offer.thumbnail == null
            ? const CircleAvatar(
                radius: 36,
                child: Icon(Icons.shopping_bag_outlined),
              )
            : ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.network(
                  offer.thumbnail!,
                  width: 72,
                  height: 72,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) =>
                      const Icon(Icons.shopping_bag_outlined),
                ),
              ),
        title: Text(offer.title, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          offer.source,
          style: textTheme.bodySmall?.copyWith(color: AppColors.coolGray),
        ),
        trailing: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              offer.price == null
                  ? (offer.priceLabel ?? '-')
                  : AppFormatters.rupiah(offer.price!),
              style:
                  textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
            if (unitPrice != null) ...[
              const SizedBox(height: 4),
              Text(
                '${AppFormatters.rupiah(unitPrice.amount)}/${unitPrice.unit}',
                style: textTheme.labelSmall?.copyWith(
                  color: AppColors.coolGray,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
