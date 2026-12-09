import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_decorations.dart';
import '../../core/theme/app_icons.dart';
import '../../services/nearby_store_service.dart';
import '../../core/utils/formatters.dart';
import '../../services/price_lookup.dart';
import '../../services/price_search_service.dart';
import '../../viewmodels/nearby_stores_viewmodel.dart';
import '../widgets/empty_state.dart';
import '../widgets/store_map.dart';

/// Toko Terdekat: membaca GPS HP lalu menampilkan toko di sekitarnya
/// (TomTom Search API, cadangan OpenStreetMap) beserta penjelasan tiap toko.
class NearbyStoresScreen extends StatelessWidget {
  const NearbyStoresScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<NearbyStoresViewModel>(
      create: (BuildContext context) => NearbyStoresViewModel(
        service: context.read<NearbyStoreService>(),
      )..load(),
      child: const _NearbyStoresView(),
    );
  }
}

class _NearbyStoresView extends StatefulWidget {
  const _NearbyStoresView();

  @override
  State<_NearbyStoresView> createState() => _NearbyStoresViewState();
}

class _NearbyStoresViewState extends State<_NearbyStoresView> {
  final MapController _map = MapController();
  int? _shownRadius;

  static double _zoomFor(int radius) => switch (radius) {
        <= 1000 => 15,
        <= 2000 => 14,
        <= 5000 => 12.5,
        _ => 11.5,
      };

  /// Radius berubah (dipilih atau diperluas otomatis): sesuaikan zoom peta.
  void _fitRadius(NearbyStoresViewModel vm) {
    final LatLng? me = vm.position;
    if (me == null || vm.isBusy || _shownRadius == null) return;
    if (_shownRadius == vm.radius) return;
    _shownRadius = vm.radius;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _map.move(me, _zoomFor(vm.radius));
    });
  }

  void _focus(NearbyStoresViewModel vm, NearbyStore store) {
    vm.select(store);
    _map.move(store.point, 17);
    showStoreDetail(context, store);
  }

  @override
  Widget build(BuildContext context) {
    final NearbyStoresViewModel vm = context.watch<NearbyStoresViewModel>();
    _fitRadius(vm);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Toko Terdekat'),
        actions: [
          IconButton(
            tooltip: 'Cari ulang dari posisi sekarang',
            onPressed: vm.isBusy ? null : vm.load,
            icon: Icon(AppIcons.locate),
          ),
        ],
      ),
      body: _body(context, vm),
    );
  }

  Widget _body(BuildContext context, NearbyStoresViewModel vm) {
    final LatLng? me = vm.position;
    if (me == null) {
      if (vm.status == NearbyStatus.failed) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: EmptyState(
              icon: AppIcons.mapPinOff,
              title: 'Lokasi tidak tersedia',
              message: vm.message ?? 'Posisi HP tidak dapat dibaca.',
              actionLabel:
                  vm.needsLocationSettings ? 'Buka Pengaturan' : 'Coba Lagi',
              onAction: vm.needsLocationSettings
                  ? () => vm.openLocationSettings()
                  : vm.load,
            ),
          ),
        );
      }
      return _Busy(message: vm.message ?? 'Membaca posisi GPS...');
    }

    final List<NearbyStore> stores = vm.stores;
    // Peta dibuat dengan zoom untuk radius ini; perubahan berikutnya lewat
    // _fitRadius.
    _shownRadius ??= vm.radius;
    return Column(
      children: [
        Expanded(
          flex: 5,
          child: FlutterMap(
            mapController: _map,
            options: MapOptions(
              initialCenter: me,
              initialZoom: _zoomFor(vm.radius),
              interactionOptions: const InteractionOptions(
                flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
              ),
              onTap: (TapPosition _, LatLng __) => vm.select(null),
            ),
            children: [
              osmTileLayer(),
              CircleLayer(circles: <CircleMarker>[
                CircleMarker(
                  point: me,
                  radius: vm.radius.toDouble(),
                  useRadiusInMeter: true,
                  color: const Color(0x1416855A),
                  borderColor: AppColors.emerald,
                  borderStrokeWidth: 1,
                ),
              ]),
              MarkerLayer(markers: <Marker>[
                for (final NearbyStore s in stores)
                  Marker(
                    point: s.point,
                    width: 44,
                    height: 44,
                    alignment: Alignment.topCenter,
                    child: GestureDetector(
                      onTap: () => _focus(vm, s),
                      child: StorePin(
                        size: identical(s, vm.selected) ? 44 : 34,
                        color: identical(s, vm.selected)
                            ? AppColors.forest
                            : AppColors.emerald,
                      ),
                    ),
                  ),
                Marker(
                  point: me,
                  width: 22,
                  height: 22,
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFF2563EB),
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.white, width: 3),
                      boxShadow: const <BoxShadow>[
                        BoxShadow(color: Color(0x55000000), blurRadius: 6),
                      ],
                    ),
                  ),
                ),
              ]),
              osmAttribution(),
            ],
          ),
        ),
        _Filters(vm: vm),
        Expanded(
          flex: 6,
          child: _results(context, vm, stores),
        ),
      ],
    );
  }

  Widget _results(
    BuildContext context,
    NearbyStoresViewModel vm,
    List<NearbyStore> stores,
  ) {
    if (vm.isBusy) return _Busy(message: vm.message ?? 'Mencari toko...');
    if (vm.status == NearbyStatus.failed) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: EmptyState(
            icon: AppIcons.mapPinOff,
            title: 'Toko tidak dapat dimuat',
            message: vm.message ?? 'Terjadi kesalahan.',
            actionLabel: 'Coba Lagi',
            onAction: vm.load,
          ),
        ),
      );
    }
    if (stores.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: EmptyState(
            icon: AppIcons.store,
            title: 'Belum ada toko tercatat',
            message:
                'Tidak ada toko tercatat dalam radius ${NearbyStoresViewModel.radiusLabel(vm.radius)}. '
                'Data peta di daerah ini masih sedikit; coba radius yang lebih besar.',
          ),
        ),
      );
    }
    final TextTheme textTheme = Theme.of(context).textTheme;
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.md, AppSpacing.sm, AppSpacing.md, AppSpacing.lg),
      itemCount: stores.length + 1,
      separatorBuilder: (_, __) => const SizedBox(height: AppSpacing.sm),
      itemBuilder: (BuildContext context, int i) {
        if (i == 0) {
          return Text(
            '${vm.expandedFrom == null ? '' : 'Tidak ada toko dalam ${NearbyStoresViewModel.radiusLabel(vm.expandedFrom!)}, pencarian diperluas. '}'
            '${stores.length} toko dalam radius ${NearbyStoresViewModel.radiusLabel(vm.radius)}'
            ' · sumber ${stores.first.source}'
            '${vm.accuracyMeters == null ? '' : ' · akurasi GPS ±${vm.accuracyMeters!.round()} m'}',
            style: textTheme.bodySmall,
          );
        }
        final NearbyStore s = stores[i - 1];
        return _StoreTile(store: s, onTap: () => _focus(vm, s));
      },
    );
  }
}

class _Busy extends StatelessWidget {
  const _Busy({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: AppSpacing.md),
          Text(message, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}

class _Filters extends StatelessWidget {
  const _Filters({required this.vm});

  final NearbyStoresViewModel vm;

  @override
  Widget build(BuildContext context) {
    final List<String> kinds = vm.kinds;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.md, AppSpacing.sm, AppSpacing.md, 0),
      child: Row(
        children: [
          for (final int r in NearbyStoresViewModel.radiusOptions) ...[
            ChoiceChip(
              label: Text(NearbyStoresViewModel.radiusLabel(r)),
              selected: vm.radius == r,
              onSelected: vm.isBusy ? null : (_) => vm.setRadius(r),
            ),
            const SizedBox(width: 6),
          ],
          if (kinds.length > 1) ...[
            const SizedBox(width: 6),
            for (final String k in kinds) ...[
              FilterChip(
                label: Text(k),
                selected: vm.kindFilter == k,
                onSelected: (_) => vm.setKindFilter(k),
              ),
              const SizedBox(width: 6),
            ],
          ],
        ],
      ),
    );
  }
}

class _StoreTile extends StatelessWidget {
  const _StoreTile({required this.store, required this.onTap});

  final NearbyStore store;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    return InkWell(
      borderRadius: BorderRadius.circular(AppRadius.card),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: AppDecorations.card(),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: AppColors.emeraldTint,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(AppIcons.store, color: AppColors.emerald, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(store.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleSmall),
                  Text(
                    store.address == null
                        ? store.kind.label
                        : '${store.kind.label} · ${store.address}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              store.distanceLabel,
              style: textTheme.labelMedium?.copyWith(
                color: AppColors.emeraldDeep,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Lembar detail toko: jenis dan penjelasannya, jarak, alamat, jam buka,
/// kontak, dan tombol rute.
Future<void> showStoreDetail(BuildContext context, NearbyStore store) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (BuildContext context) => _StoreDetail(store: store),
  );
}

class _StoreDetail extends StatelessWidget {
  const _StoreDetail({required this.store});

  final NearbyStore store;

  Future<void> _open(BuildContext context, Uri uri) async {
    final bool ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Tidak dapat membuka tautan.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    final String? hours = store.openingHoursLabel;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg,
            AppSpacing.lg + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(store.name, style: textTheme.titleLarge),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _Chip(store.kind.label),
                _Chip('${store.distanceLabel} dari Anda'),
                if (store.isOpen24h) const _Chip('24 jam'),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Text(store.kind.description, style: textTheme.bodyMedium),
            const SizedBox(height: AppSpacing.md),
            if (store.brand != null && store.brand != store.name)
              _InfoRow(
                  icon: Icons.storefront_outlined,
                  text: 'Jaringan: ${store.brand}'),
            _InfoRow(
              icon: Icons.place_outlined,
              text: store.address ?? 'Alamat belum tercatat di ${store.source}',
            ),
            _InfoRow(
              icon: Icons.schedule,
              text: hours ?? 'Jam buka belum tercatat',
            ),
            if (store.phone != null)
              _InfoRow(
                icon: Icons.phone_outlined,
                text: store.phone!,
                onTap: () => _open(context,
                    Uri(scheme: 'tel', path: store.phone!.replaceAll(' ', ''))),
              ),
            if (store.website != null)
              _InfoRow(
                icon: Icons.public,
                text: store.website!,
                onTap: () {
                  final String w = store.website!;
                  _open(context,
                      Uri.parse(w.startsWith('http') ? w : 'https://$w'));
                },
              ),
            const SizedBox(height: AppSpacing.md),
            if (PriceLookup.supportsOnlineCompare(store))
              _PriceLookupSection(
                store: store,
                onOpen: (Uri uri) => _open(context, uri),
              )
            else
              _MenuLookupSection(
                store: store,
                onOpen: (Uri uri) => _open(context, uri),
              ),
            const SizedBox(height: AppSpacing.md),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () => _open(context, store.directionsUri),
                icon: const Icon(Icons.directions),
                label: const Text('Rute di Google Maps'),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              store.source == 'TomTom'
                  ? 'Data toko dari TomTom Search API.'
                  : 'Data toko dari OpenStreetMap (Overpass API).',
              style: textTheme.labelSmall?.copyWith(color: AppColors.coolGray),
            ),
          ],
        ),
      ),
    );
  }
}

/// Untuk rumah makan, kafe, SPBU, dan jasa: harga menu dan layanan tidak ada
/// di toko online, jadi pengguna diarahkan ke foto menu dan ulasan di Maps.
class _MenuLookupSection extends StatelessWidget {
  const _MenuLookupSection({required this.store, required this.onOpen});

  final NearbyStore store;
  final ValueChanged<Uri> onOpen;

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: Theme.of(context)
            .colorScheme
            .surfaceContainerHighest
            .withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Harga menu & layanan', style: textTheme.titleSmall),
          const SizedBox(height: 4),
          Text(
            'Harga ${store.kind.label.toLowerCase()} tidak ada di toko online. '
            'Lihat foto menu dan ulasan pengunjung di Google Maps.',
            style: textTheme.bodySmall?.copyWith(color: AppColors.coolGray),
          ),
          const SizedBox(height: AppSpacing.sm),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => onOpen(PriceLookup.mapsUri(store)),
              icon: const Icon(Icons.photo_library_outlined),
              label: const Text('Foto, menu & ulasan di Google Maps'),
            ),
          ),
        ],
      ),
    );
  }
}

/// Cek harga barang di toko ini: membuka katalog resmi (Indomaret,
/// Alfamart) atau pencarian Google dengan kata kunci yang sudah terisi.
class _PriceLookupSection extends StatefulWidget {
  const _PriceLookupSection({required this.store, required this.onOpen});

  final NearbyStore store;
  final ValueChanged<Uri> onOpen;

  @override
  State<_PriceLookupSection> createState() => _PriceLookupSectionState();
}

class _PriceLookupSectionState extends State<_PriceLookupSection> {
  final TextEditingController _item = TextEditingController();
  bool _missing = false;
  bool _loading = false;
  String? _error;
  String? _searched;
  List<PriceOffer>? _offers;

  @override
  void dispose() {
    _item.dispose();
    super.dispose();
  }

  /// Pembanding harga di dalam aplikasi (SerpApi), bila API key diisi.
  PriceSearchService? get _service {
    final PriceSearchService? s = context.read<PriceSearchService?>();
    return s != null && s.isConfigured ? s : null;
  }

  Future<void> _search([String? item]) async {
    final String text = (item ?? _item.text).trim();
    setState(() => _missing = text.isEmpty);
    if (text.isEmpty) return;
    if (item != null) _item.text = item;
    FocusScope.of(context).unfocus();

    final PriceSearchService? service = _service;
    if (service == null) {
      // Tanpa pembanding harga: buka katalog resmi / Google.
      widget.onOpen(PriceLookup.searchUri(widget.store, text));
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _searched = text;
    });
    try {
      final List<PriceOffer> offers =
          await service.search(text, chain: PriceLookup.chainOf(widget.store));
      if (!mounted || _searched != text) return;
      setState(() {
        _offers = offers;
        _loading = false;
      });
    } on PriceSearchException catch (e) {
      if (!mounted || _searched != text) return;
      setState(() {
        _offers = null;
        _error = e.message;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    final PriceSourceKind source = PriceLookup.sourceFor(widget.store);
    final bool inApp = _service != null;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: Theme.of(context)
            .colorScheme
            .surfaceContainerHighest
            .withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.sell_outlined, size: 20),
              const SizedBox(width: 8),
              Text('Cek harga barang', style: textTheme.titleSmall),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            inApp
                ? 'Sumber: Google Shopping (SerpApi API)'
                : 'Sumber: ${PriceLookup.sourceLabel(source)}',
            style: textTheme.bodySmall?.copyWith(color: AppColors.coolGray),
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _item,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _search(),
                  decoration: InputDecoration(
                    hintText: 'Nama barang, mis. minyak goreng',
                    isDense: true,
                    prefixIcon: const Icon(Icons.search),
                    errorText: _missing ? 'Ketik nama barang dulu.' : null,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _loading ? null : _search,
                child: const Text('Cari'),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final String item in PriceLookup.quickItems(widget.store))
                ActionChip(
                  label: Text(item),
                  visualDensity: VisualDensity.compact,
                  onPressed: _loading ? null : () => _search(item),
                ),
            ],
          ),
          if (inApp) ..._results(context),
          const SizedBox(height: AppSpacing.sm),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => widget.onOpen(PriceLookup.mapsUri(widget.store)),
              icon: const Icon(Icons.photo_library_outlined),
              label: const Text('Foto, menu & ulasan di Google Maps'),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            inApp
                ? 'Harga dari penjual online; harga di rak toko bisa berbeda.'
                : source == PriceSourceKind.google
                    ? 'Harga toko kecil jarang ada di internet; hasil Google bisa berupa harga di sekitar daerah ini.'
                    : 'Harga online bisa berbeda dari harga di rak toko.',
            style: textTheme.labelSmall?.copyWith(color: AppColors.coolGray),
          ),
        ],
      ),
    );
  }

  /// Hasil perbandingan harga di dalam aplikasi.
  List<Widget> _results(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    final String? searched = _searched;
    if (searched == null) return const <Widget>[];
    final String? chain = PriceLookup.chainOf(widget.store);
    final Widget openSource = Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: () =>
            widget.onOpen(PriceLookup.searchUri(widget.store, searched)),
        icon: const Icon(Icons.open_in_new, size: 18),
        label: Text(
            'Buka di ${PriceLookup.sourceLabel(PriceLookup.sourceFor(widget.store))}'),
      ),
    );
    if (_loading) {
      return <Widget>[
        const SizedBox(height: AppSpacing.md),
        Row(
          children: [
            const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2)),
            const SizedBox(width: 10),
            Text('Membandingkan harga "$searched"...',
                style: textTheme.bodySmall),
          ],
        ),
      ];
    }
    if (_error != null) {
      return <Widget>[
        const SizedBox(height: AppSpacing.sm),
        Text(_error!,
            style: textTheme.bodySmall?.copyWith(color: AppColors.error)),
        openSource,
      ];
    }
    final List<PriceOffer> offers = _offers ?? const <PriceOffer>[];
    if (offers.isEmpty) {
      return <Widget>[
        const SizedBox(height: AppSpacing.sm),
        Text('Belum ada harga online untuk "$searched".',
            style: textTheme.bodySmall),
        openSource,
      ];
    }
    final List<PriceOffer> priced = offers
        .where((PriceOffer o) => o.price != null)
        .toList()
      ..sort((PriceOffer a, PriceOffer b) => a.price!.compareTo(b.price!));
    final List<PriceOffer> shown = offers.take(8).toList();
    return <Widget>[
      const SizedBox(height: AppSpacing.md),
      if (priced.isNotEmpty)
        Text(
          'Termurah ${AppFormatters.rupiah(priced.first.price!)} di ${priced.first.source}'
          '${priced.length > 1 ? ' · termahal ${AppFormatters.rupiah(priced.last.price!)}' : ''}',
          style: textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
      const SizedBox(height: 6),
      for (final PriceOffer o in shown)
        _OfferTile(
          offer: o,
          fromChain: o.isFromChain(chain),
          onTap: o.link == null ? null : () => widget.onOpen(o.link!),
        ),
      openSource,
    ];
  }
}

class _OfferTile extends StatelessWidget {
  const _OfferTile({required this.offer, required this.fromChain, this.onTap});

  final PriceOffer offer;
  final bool fromChain;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    final String? thumb = offer.thumbnail;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 44,
                height: 44,
                child: thumb == null
                    ? const ColoredBox(
                        color: Color(0x11000000),
                        child: Icon(Icons.shopping_bag_outlined, size: 20))
                    : Image.network(
                        thumb,
                        fit: BoxFit.cover,
                        errorBuilder: (BuildContext _, Object __,
                                StackTrace? ___) =>
                            const Icon(Icons.shopping_bag_outlined, size: 20),
                      ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(offer.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodySmall),
                  const SizedBox(height: 2),
                  Text(
                    offer.source,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.labelSmall
                        ?.copyWith(color: AppColors.coolGray),
                  ),
                  if (fromChain) ...[
                    const SizedBox(height: 4),
                    const _Chip('Jaringan toko ini'),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              offer.price == null
                  ? (offer.priceLabel ?? '-')
                  : AppFormatters.rupiah(offer.price!),
              style:
                  textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.emeraldTint,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: AppColors.emeraldDeep,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.icon, required this.text, this.onTap});

  final IconData icon;
  final String text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: AppColors.coolGray),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: textTheme.bodyMedium?.copyWith(
                  color: onTap == null ? null : AppColors.emeraldDeep,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
