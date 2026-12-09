import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';

import 'core/theme/app_theme.dart';
import 'core/utils/app_router.dart';
import 'data/database/app_database.dart';
import 'core/theme/category_palette.dart';
import 'data/models/category_model.dart';
import 'data/repositories/budget_repository.dart';
import 'data/repositories/income_repository.dart';
import 'data/repositories/qris_pending_repository.dart';
import 'data/repositories/savings_repository.dart';
import 'data/repositories/shopping_plan_repository.dart';
import 'data/repositories/store_location_repository.dart';
import 'data/repositories/category_repository.dart';
import 'data/repositories/recurring_repository.dart';
import 'data/repositories/ml_classification_repository.dart';
import 'data/repositories/ocr_result_repository.dart';
import 'data/repositories/parsed_receipt_repository.dart';
import 'data/repositories/session_repository.dart';
import 'data/repositories/transaction_repository.dart';
import 'data/repositories/user_repository.dart';
import 'services/budget_service.dart';
import 'services/cash_flow_service.dart';
import 'services/income_service.dart';
import 'services/shopping_plan_service.dart';
import 'services/geocoding_service.dart';
import 'services/store_location_service.dart';
import 'services/export_service.dart';
import 'services/image_enhancement_service.dart';
import 'services/image_format_service.dart';
import 'services/image_picker_service.dart';
import 'services/image_storage_service.dart';
import 'services/ml_service.dart';
import 'services/notification_service.dart';
import 'services/ocr_service.dart';
import 'services/ocr_space_client.dart';
import 'services/parsing_service.dart';
import 'services/recurring_service.dart';
import 'services/reminder_coordinator.dart';
import 'services/correction_memory.dart';
import 'services/monthly_report.dart';
import 'services/nearby_store_service.dart';
import 'services/tomtom_places_client.dart';
import 'services/price_search_service.dart';
import 'services/spending_alert_service.dart';
import 'viewmodels/auth_viewmodel.dart';
import 'viewmodels/budget_viewmodel.dart';
import 'viewmodels/shopping_plan_viewmodel.dart';
import 'viewmodels/category_management_viewmodel.dart';
import 'viewmodels/data_tools_viewmodel.dart';
import 'viewmodels/manual_entry_viewmodel.dart';
import 'viewmodels/reminder_viewmodel.dart';
import 'viewmodels/dashboard_viewmodel.dart';
import 'viewmodels/profile_viewmodel.dart';
import 'viewmodels/qris_pending_viewmodel.dart';
import 'viewmodels/qris_viewmodel.dart';
import 'viewmodels/scan_viewmodel.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  _step('main() dimulai');

  // Data format tanggal Indonesia (contoh: 24 September 2026).
  await initializeDateFormatting('id_ID');
  _step('format tanggal siap');

  // Membuka (dan membuat, jika belum ada) basis data lokal SQLite.
  _step('membuka database...');
  await AppDatabase.instance.database;
  _step('database terbuka');

  // Repository.
  final UserRepository userRepository = UserRepository();
  final CategoryRepository categoryRepository = CategoryRepository();
  final OcrResultRepository ocrResultRepository = OcrResultRepository();
  final ParsedReceiptRepository parsedReceiptRepository =
      ParsedReceiptRepository();
  final MlClassificationRepository mlClassificationRepository =
      MlClassificationRepository();
  final TransactionRepository transactionRepository = TransactionRepository();
  final SessionRepository sessionRepository = SessionRepository();
  final BudgetRepository budgetRepository = BudgetRepository();
  final RecurringRepository recurringRepository = RecurringRepository();
  final IncomeRepository incomeRepository = IncomeRepository();
  final SavingsRepository savingsRepository = SavingsRepository();
  final QrisPendingRepository qrisPendingRepository = QrisPendingRepository();
  final ShoppingPlanRepository shoppingPlanRepository =
      ShoppingPlanRepository();

  // Seed akun demo (hanya mode debug) agar bisa langsung login.
  if (kDebugMode) {
    _step('seed akun demo...');
    await _seedDemoUsers(userRepository);
    _step('seed akun demo selesai');
  }

  // Ikon dan warna kustom kategori dimuat sebelum tampilan pertama.
  CategoryPalette.applyTo(await categoryRepository.getAll());
  _step('palet kategori dimuat');

  // Service (OCR, parsing, ML, penyimpanan gambar).
  // OCR.space API (online) dengan ML Kit sebagai cadangan offline.
  final OcrService ocrService = OcrService(cloud: OcrSpaceClient());
  const ParsingService parsingService = ParsingService();
  final MlService mlService = MlService();
  final ImageStorageService imageStorageService = ImageStorageService();
  final ImageFormatService imageFormatService = ImageFormatService();
  final ImageEnhancementService imageEnhancementService =
      ImageEnhancementService();
  final ImagePickerService imagePickerService = ImagePickerService();

  // Fitur UAS: notifikasi, anggaran, transaksi berulang, dan ekspor.
  final NotificationService notificationService = NotificationService();
  final BudgetService budgetService = BudgetService(
    budgets: budgetRepository,
    transactions: transactionRepository,
    categories: categoryRepository,
    notifications: notificationService,
  );
  final RecurringService recurringService = RecurringService(
    recurring: recurringRepository,
    transactions: transactionRepository,
  );
  // Pemasukan, tabungan, dan arus kas (pemasukan - pengeluaran - tabungan).
  final IncomeService incomeService = IncomeService(
    incomes: incomeRepository,
    savings: savingsRepository,
  );
  final CashFlowService cashFlowService = CashFlowService(
    incomes: incomeRepository,
    savings: savingsRepository,
    transactions: transactionRepository,
  );
  final ReminderCoordinator reminderCoordinator = ReminderCoordinator(
    notifications: notificationService,
    transactions: transactionRepository,
    recurring: recurringService,
    budgets: budgetService,
    incomes: incomeService,
    spendingAlerts: SpendingAlertService(
      transactions: transactionRepository,
      notifications: notificationService,
    ),
  );
  final ExportService exportService = ExportService(
    transactions: transactionRepository,
  );
  // Rencana belanja: dicocokkan dengan tokenizer model AI agar singkatan
  // struk ("TLR AYM") tetap cocok dengan rencana ("Telur ayam").
  final ShoppingPlanService shoppingPlanService = ShoppingPlanService(
    repository: shoppingPlanRepository,
    matcher: ShoppingMatcher(tokenizer: mlService.tokenize),
  );

  // Lokasi toko: alamat struk -> API Nominatim (OpenStreetMap) + GPS,
  // dengan cache riwayat toko di SQLite.
  final StoreLocationService storeLocationService = StoreLocationService(
    locator: StoreLocator(client: NominatimClient()),
    cache: StoreLocationRepository(),
  );

  // ViewModel.
  final AuthViewModel authViewModel = AuthViewModel(
    userRepository: userRepository,
    sessionRepository: sessionRepository,
  );
  // Cek sesi sebelum UI tampil, agar router langsung ke Dasbor atau Login.
  _step('cek sesi...');
  await authViewModel.checkSession();
  _step('cek sesi selesai');

  final DashboardViewModel dashboardViewModel = DashboardViewModel(
    authViewModel: authViewModel,
    transactionRepository: transactionRepository,
    ocrResultRepository: ocrResultRepository,
    imageStorageService: imageStorageService,
  );
  final ShoppingPlanViewModel shoppingPlanViewModel = ShoppingPlanViewModel(
    authViewModel: authViewModel,
    repository: shoppingPlanRepository,
  );
  final ScanViewModel scanViewModel = ScanViewModel(
    authViewModel: authViewModel,
    ocrService: ocrService,
    parsingService: parsingService,
    mlService: mlService,
    categoryRepository: categoryRepository,
    transactionRepository: transactionRepository,
    imageStorageService: imageStorageService,
    imageFormatService: imageFormatService,
    imagePickerService: imagePickerService,
    imageEnhancementService: imageEnhancementService,
    shoppingPlanService: shoppingPlanService,
    // Lokasi dari alamat struk dimatikan (tidak akurat); lokasi toko kini
    // lewat menu Toko Terdekat.
    qrisPendingRepository: qrisPendingRepository,
    correctionMemory: CorrectionMemory(),
    onTransactionSaved: () {
      dashboardViewModel.loadDashboard();
      unawaited(shoppingPlanViewModel.load());
      final int? userId = authViewModel.currentUser?.id;
      if (userId != null) {
        unawaited(budgetService.checkAndNotify(userId));
      }
    },
  );
  // Scan QRIS: membaca kode QR toko, lalu mencatat (atau menunggu struk).
  final QrisViewModel qrisViewModel = QrisViewModel(
    authViewModel: authViewModel,
    transactionRepository: transactionRepository,
    categoryRepository: categoryRepository,
    pendingRepository: qrisPendingRepository,
    storeLocationService: storeLocationService,
    onSaved: () {
      dashboardViewModel.loadDashboard();
      final int? userId = authViewModel.currentUser?.id;
      if (userId != null) {
        unawaited(budgetService.checkAndNotify(userId));
      }
    },
  );
  final QrisPendingViewModel qrisPendingViewModel = QrisPendingViewModel(
    authViewModel: authViewModel,
    pendingRepository: qrisPendingRepository,
    transactionRepository: transactionRepository,
    categoryRepository: categoryRepository,
    onChanged: dashboardViewModel.loadDashboard,
  );
  final ProfileViewModel profileViewModel = ProfileViewModel(
    authViewModel: authViewModel,
    userRepository: userRepository,
  );
  final BudgetViewModel budgetViewModel = BudgetViewModel(
    authViewModel: authViewModel,
    budgetRepository: budgetRepository,
    budgetService: budgetService,
  );
  final ManualEntryViewModel manualEntryViewModel = ManualEntryViewModel(
    authViewModel: authViewModel,
    transactionRepository: transactionRepository,
    categoryRepository: categoryRepository,
    recurringRepository: recurringRepository,
    budgetService: budgetService,
  );
  final CategoryManagementViewModel categoryManagementViewModel =
      CategoryManagementViewModel(categoryRepository: categoryRepository);
  final ReminderViewModel reminderViewModel = ReminderViewModel(
    authViewModel: authViewModel,
    notifications: notificationService,
    coordinator: reminderCoordinator,
  );
  final DataToolsViewModel dataToolsViewModel = DataToolsViewModel(
    authViewModel: authViewModel,
    exportService: exportService,
    reportService: MonthlyReportService(
      transactions: transactionRepository,
      cashFlow: cashFlowService,
    ),
  );

  if (kDebugMode) {
    final List<CategoryModel> categories = await categoryRepository.getAll();
    debugPrint(
      '[SmartReceipt] Database siap. Kategori awal: '
      '${categories.map((CategoryModel c) => c.name).join(', ')}',
    );
    debugPrint(
      '[SmartReceipt] Sesi: ${authViewModel.isLoggedIn ? 'login sebagai ${authViewModel.currentUser?.email}' : 'belum login'}',
    );
  }

  _step('atur orientasi layar...');
  await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
    DeviceOrientation.portraitUp,
  ]);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      statusBarBrightness: Brightness.light,
    ),
  );

  // Melatih model TF-IDF + Naive Bayes (offline) setelah tampilan pertama muncul,
  // sehingga aplikasi tidak menunggu pelatihan saat dibuka.
  unawaited(Future<void>.delayed(
    const Duration(milliseconds: 700),
    mlService.initialize,
  ));

  // Transaksi berulang yang jatuh tempo, cek anggaran, dan jadwal pengingat.
  final int? openedUserId = authViewModel.currentUser?.id;
  if (openedUserId != null) {
    unawaited(Future<void>.delayed(
      const Duration(milliseconds: 1200),
      () => reminderCoordinator.onAppOpened(openedUserId),
    ));
  }

  _step('memanggil runApp');
  runApp(
    MultiProvider(
      providers: [
        // Repository & service (lapisan data dan AI).
        Provider<UserRepository>.value(value: userRepository),
        Provider<CategoryRepository>.value(value: categoryRepository),
        Provider<OcrResultRepository>.value(value: ocrResultRepository),
        Provider<ParsedReceiptRepository>.value(value: parsedReceiptRepository),
        Provider<MlClassificationRepository>.value(
          value: mlClassificationRepository,
        ),
        Provider<TransactionRepository>.value(value: transactionRepository),
        Provider<SessionRepository>.value(value: sessionRepository),
        Provider<OcrService>.value(value: ocrService),
        Provider<ParsingService>.value(value: parsingService),
        Provider<MlService>.value(value: mlService),
        Provider<ImageStorageService>.value(value: imageStorageService),
        Provider<ImageFormatService>.value(value: imageFormatService),
        Provider<ImagePickerService>.value(value: imagePickerService),
        Provider<StoreLocationService>.value(value: storeLocationService),
        // Toko terdekat dari GPS: TomTom Search API (kunci gratis lewat
        // --dart-define=TOMTOM_API_KEY), cadangan Overpass/OpenStreetMap.
        Provider<NearbyStoreService>.value(
            value: NearbyStoreService(tomtom: TomTomPlacesClient())),
        // Perbandingan harga barang: SerpApi Google Shopping (kunci gratis
        // lewat --dart-define=SERPAPI_API_KEY).
        Provider<PriceSearchService?>.value(value: PriceSearchService()),
        Provider<IncomeRepository>.value(value: incomeRepository),
        Provider<SavingsRepository>.value(value: savingsRepository),
        Provider<IncomeService>.value(value: incomeService),
        Provider<CashFlowService>.value(value: cashFlowService),
        // ViewModel (state management).
        ChangeNotifierProvider<AuthViewModel>.value(value: authViewModel),
        ChangeNotifierProvider<DashboardViewModel>.value(
          value: dashboardViewModel,
        ),
        ChangeNotifierProvider<ScanViewModel>.value(value: scanViewModel),
        ChangeNotifierProvider<QrisViewModel>.value(value: qrisViewModel),
        ChangeNotifierProvider<QrisPendingViewModel>.value(
          value: qrisPendingViewModel,
        ),
        ChangeNotifierProvider<ProfileViewModel>.value(value: profileViewModel),
        ChangeNotifierProvider<BudgetViewModel>.value(value: budgetViewModel),
        ChangeNotifierProvider<ShoppingPlanViewModel>.value(
          value: shoppingPlanViewModel,
        ),
        ChangeNotifierProvider<ManualEntryViewModel>.value(
          value: manualEntryViewModel,
        ),
        ChangeNotifierProvider<CategoryManagementViewModel>.value(
          value: categoryManagementViewModel,
        ),
        ChangeNotifierProvider<ReminderViewModel>.value(
          value: reminderViewModel,
        ),
        ChangeNotifierProvider<DataToolsViewModel>.value(
          value: dataToolsViewModel,
        ),
      ],
      child: const SmartReceiptApp(),
    ),
  );
}

class SmartReceiptApp extends StatefulWidget {
  const SmartReceiptApp({super.key});

  @override
  State<SmartReceiptApp> createState() => _SmartReceiptAppState();
}

class _SmartReceiptAppState extends State<SmartReceiptApp> {
  late final GoRouter _router;

  @override
  void initState() {
    super.initState();
    final AuthViewModel auth = context.read<AuthViewModel>();
    _router = AppRouter.create(
      refreshListenable: auth,
      isLoggedIn: () => auth.isLoggedIn,
    );
  }

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'SmartReceipt',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      routerConfig: _router,
      locale: const Locale('id', 'ID'),
      supportedLocales: const <Locale>[Locale('id', 'ID')],
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
    );
  }
}

/// Data seed pengguna untuk pengujian login (dilewati jika email sudah ada).
Future<void> _seedDemoUsers(UserRepository repo) async {
  const List<(String, String, String)> seeds = <(String, String, String)>[
    ('Demo User', 'demo@smartreceipt.com', 'Demo1234!'),
    ('Admin', 'admin@smartreceipt.com', 'Admin1234!'),
  ];
  for (final (String name, String email, String password) in seeds) {
    if (await repo.getByEmail(email) == null) {
      await repo.register(name: name, email: email, password: password);
    }
  }
}

/// Log waktu startup per langkah (hanya mode debug) untuk melacak macet.
final Stopwatch _startupWatch = Stopwatch()..start();
void _step(String label) {
  if (kDebugMode) {
    debugPrint('[Startup +${_startupWatch.elapsedMilliseconds}ms] $label');
  }
}
