import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sakuskill/app.dart';
import 'package:sakuskill/core/config/app_config.dart';
import 'package:sakuskill/core/di/app_dependencies.dart';
import 'package:sakuskill/core/navigation/app_router.dart';
import 'package:sakuskill/core/state/account_finance_store.dart';
import 'package:sakuskill/core/utils/attachment_handler.dart';
import 'package:sakuskill/core/utils/formatters.dart';
import 'package:sakuskill/core/widgets/saku_form.dart';
import 'package:sakuskill/core/widgets/saku_transaction.dart';
import 'package:sakuskill/features/auth/data/auth_session.dart';
import 'package:sakuskill/features/auth/presentation/pages/profile_setup_page.dart';
import 'package:sakuskill/features/barter/data/datasources/barter_remote_data_source.dart';
import 'package:sakuskill/features/barter/data/models/barter_model.dart';
import 'package:sakuskill/features/barter/presentation/pages/barter_done_page.dart';
import 'package:sakuskill/features/barter/presentation/pages/barter_propose_page.dart';
import 'package:sakuskill/features/barter/presentation/pages/barter_workroom_page.dart';
import 'package:sakuskill/features/complaint/presentation/pages/complaint_page.dart';
import 'package:sakuskill/features/complaint/presentation/pages/help_center_page.dart';
import 'package:sakuskill/features/discovery/data/datasources/discovery_local_data_source.dart';
import 'package:sakuskill/features/discovery/data/datasources/discovery_remote_data_source.dart';
import 'package:sakuskill/features/discovery/data/models/service_listing_model.dart';
import 'package:sakuskill/features/discovery/data/repositories/discovery_repository_impl.dart';
import 'package:sakuskill/features/discovery/domain/entities/discovery_filter.dart';
import 'package:sakuskill/features/discovery/domain/entities/service_listing.dart';
import 'package:sakuskill/features/discovery/presentation/controllers/discovery_scope.dart';
import 'package:sakuskill/features/discovery/presentation/pages/campus_map_page.dart';
import 'package:sakuskill/features/discovery/presentation/pages/service_detail_page.dart';
import 'package:sakuskill/features/escrow/data/datasources/escrow_remote_data_source.dart';
import 'package:sakuskill/features/escrow/data/models/escrow_order_model.dart';
import 'package:sakuskill/features/escrow/presentation/pages/escrow_payment_page.dart';
import 'package:sakuskill/features/escrow/presentation/pages/incoming_order_page.dart';
import 'package:sakuskill/features/escrow/presentation/pages/order_chat_page.dart';
import 'package:sakuskill/features/escrow/presentation/pages/order_create_page.dart';
import 'package:sakuskill/features/escrow/presentation/pages/order_done_page.dart';
import 'package:sakuskill/features/escrow/presentation/pages/order_tracking_page.dart';
import 'package:sakuskill/features/escrow/presentation/pages/submit_work_page.dart';
import 'package:sakuskill/features/escrow/presentation/pages/workroom_page.dart';
import 'package:sakuskill/features/wallet/presentation/pages/wallet_page.dart';

void main() {
  test('AccountFinanceStore: akun baru live mulai Rp 0, sinkron & withdraw simulasi bekerja', () {
    final store = AccountFinanceStore.forTest(useMock: false);
    expect(store.availableBalance, 0);
    expect(store.escrowHeld, 0);
    expect(store.activeOrderCount, 0);
    expect(store.myServiceCount, 0);
    expect(store.mutations, isEmpty);

    // Gagal tarik jika saldo 0
    expect(
      store.simulateWithdraw(
        amount: 25000,
        methodLabel: 'Transfer Bank',
        destinationAccount: '13100123456',
      ),
      contains('Rp 0'),
    );

    // Sinkron dengan 1 order penyedia selesai (Rp 75.000) + 1 order berjalan ditahan (Rp 50.000)
    store.syncFromOrders(
      userId: 'user-qa-1',
      providerOrders: const [
        EscrowOrderModel(
          orderId: 'ord-done-1',
          kodePesanan: '#SK-101',
          judulLayanan: 'Desain UI Landing Page',
          statusPesanan: 'Selesai',
          statusEscrow: 'Dilepas',
          statusKode: 'completed',
          harga: 75000,
          stepperTahap: 3,
          bolehLanjutInProgress: true,
        ),
      ],
      customerOrders: const [
        EscrowOrderModel(
          orderId: 'ord-active-2',
          kodePesanan: '#SK-102',
          judulLayanan: 'Install Ulang Windows',
          statusPesanan: 'Dikerjakan',
          statusEscrow: 'Ditahan (Simulasi)',
          statusKode: 'in_progress',
          harga: 50000,
          stepperTahap: 1,
          bolehLanjutInProgress: true,
        ),
      ],
    );

    expect(store.availableBalance, 75000);
    expect(store.escrowHeld, 50000);
    expect(store.activeOrderCount, 1);
    expect(store.mutations.length, 2);

    // Penarikan valid
    final err = store.simulateWithdraw(
      amount: 25000,
      methodLabel: 'E-Wallet',
      destinationAccount: '081234567890',
    );
    expect(err, isNull);
    expect(store.availableBalance, 50000);
    expect(store.mutations.first.title, 'Penarikan Dana (Simulasi)');
    expect(store.mutations.first.amountLabel, '-Rp 25.000');

    // Reset saat logout
    store.resetForLogout();
    expect(store.availableBalance, 0);
    expect(store.escrowHeld, 0);
    expect(store.mutations, isEmpty);
  });

  testWidgets('LoginPage tidak menampilkan tombol Google yang tidak aktif',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      SakuSkillApp(
        dependencies: AppDependencies.offline(),
        initialRoute: AppRoutes.login,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Lanjutkan dengan Akun Google'), findsNothing);
    expect(find.byKey(const Key('login-submit')), findsOneWidget);
  });

  testWidgets(
      'ServiceDetailPage: Bagikan/Simpan dihapus & layanan hybrid punya CTA Pesan + Barter',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    const listing = ServiceListing(
      id: 'gig-hybrid-1',
      title: 'Jasa Desain Poster & Feed UMKM',
      description: 'Desain profesional siap cetak & sosial media.',
      offerType: OfferType.paidAndBarter,
      providerName: 'Rizkia Nuari',
      skillName: 'Desain Grafis',
      category: 'Desain',
      price: 75000,
      barterWant: 'Jasa Video Reels',
      deliveryDays: 2,
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: ServiceDetailPage(listing: listing),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Bagikan'), findsNothing);
    expect(find.text('Simpan'), findsNothing);
    expect(find.byKey(const Key('detail-save')), findsNothing);
    expect(find.byKey(const Key('detail-order')), findsOneWidget);
    expect(find.byKey(const Key('detail-barter')), findsOneWidget);
  });

  testWidgets('OrderCreatePage: dropzone berkas palsu dihapus dan diganti tautan opsional',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      SakuSkillApp(
        dependencies: AppDependencies.offline(),
        initialRoute: AppRoutes.orderService,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Unggah Berkas Aset'), findsNothing);
    expect(find.byType(OrderCreatePage), findsOneWidget);
    expect(find.byKey(const Key('order-ref-link')), findsOneWidget);
  });

  testWidgets('WelcomePage: statis menyatu background, tanpa teks escrow dan hanya tombol masuk/daftar',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      SakuSkillApp(
        dependencies: AppDependencies.offline(),
        initialRoute: AppRoutes.welcome,
      ),
    );
    // Jika animasi naik-turun kontinyu sudah dihapus, pumpAndSettle selesai tanpa timeout.
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('welcome-login')), findsOneWidget);
    expect(find.byKey(const Key('welcome-register')), findsOneWidget);
    expect(find.text('Dana Aman Rekening Bersama Escrow'), findsNothing);
    expect(find.text('Tukar Keahlian Tanpa Uang Tunai'), findsNothing);
    expect(find.text('Talenta Terdekat Sekitar Kampus Cibiru'), findsNothing);
  });

  testWidgets('OrderChatPage: penyedia melihat tombol Terima Pesanan, bukan Bayar Escrow',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    AuthSession.instance.save(
      token: 'tok-tsalsa',
      id: 'tsalsa-id',
      name: 'Tsalsa Nur Faridhla',
      userEmail: 'tsalsa@gmail.com',
      userRole: 'Mahasiswa',
    );
    addTearDown(AuthSession.instance.clear);

    const order = EscrowOrderModel(
      orderId: 'ord-1',
      kodePesanan: 'ORD-BADA0C18',
      judulLayanan: 'Desain Canva',
      statusPesanan: 'Diajukan',
      statusEscrow: 'Belum Dibayar',
      harga: 50000,
      stepperTahap: 1,
      statusKode: 'requested',
      pelangganId: 'suci-id',
      penyediaId: 'tsalsa-id',
      namaLawanTransaksi: 'Suci Pratiwi',
      peranLawanTransaksi: 'Pelanggan',
    );

    await tester.pumpWidget(
      AppScope(
        dependencies: AppDependencies.offline(),
        child: const MaterialApp(
          home: OrderChatPage(order: order),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byKey(const Key('chat-provider-accept')), findsOneWidget);
    expect(find.text('Bayar & Kunci Dana di Escrow'), findsNothing);
  });

  testWidgets('EscrowPaymentPage: bersih dari sisa anotasi [cite: 4]', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      AppScope(
        dependencies: AppDependencies.offline(),
        child: const MaterialApp(home: EscrowPaymentPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('[cite: 4]'), findsNothing);
  });

  testWidgets('ComplaintPage & HelpCenterPage: bukti tautan HTTPS & FAQ tanpa Dimas',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const MaterialApp(home: HelpCenterPage()),
    );
    await tester.pumpAndSettle();

    expect(find.text('PERTANYAAN UMUM (FAQ)'), findsOneWidget);
    expect(find.textContaining('Dimas'), findsNothing);

    await tester.pumpWidget(
      const MaterialApp(home: ComplaintPage()),
    );
    await tester.pumpAndSettle();

    expect(find.text('Unggah Bukti Pendukung'), findsNothing);
    expect(find.byKey(const Key('complaint-evidence-link')), findsOneWidget);
  });

  testWidgets('BarterDonePage: menampilkan nama mitra nyata untuk rating dua arah',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    AuthSession.instance.save(
      token: 'tok-tsalsa',
      id: 'tsalsa-id',
      name: 'Tsalsa Nur Faridhla',
      userEmail: 'tsalsa@gmail.com',
      userRole: 'Mahasiswa',
    );
    addTearDown(AuthSession.instance.clear);

    final barter = BarterAgreementModel(
      id: '421b55c2-f8c9-41dc-b9d4-5c80b9ff8b6f',
      listingId: 'lst-1',
      pengajuId: 'tsalsa-id',
      penerimaId: 'suci-id',
      deskripsiJasaPengaju: 'Edit Video',
      deskripsiJasaPenerima: 'Layanan Fotografi',
      tenggatPekerjaan: DateTime(2026, 11, 28),
      setujuPengaju: true,
      setujuPenerima: true,
      konfirmasiSelesaiPengaju: true,
      konfirmasiSelesaiPenerima: true,
      status: 'Selesai',
      statusKode: 'completed',
      namaPengaju: 'Tsalsa Nur Faridhla',
      namaPenerima: 'Suci Pratiwi',
    );

    await tester.pumpWidget(
      AppScope(
        dependencies: AppDependencies.offline(),
        child: MaterialApp(home: BarterDonePage(barter: barter)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Suci Pratiwi'), findsWidgets);
    expect(find.byKey(const Key('barter-done-submit')), findsOneWidget);
  });

  testWidgets('ProfileSetupPage: bebas dari preset bio & URL behance Salma',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    AuthSession.instance.save(
      token: 'tok-ys',
      id: 'ys-id',
      name: 'Yusuf Santoso',
      userEmail: 'yusuf@gmail.com',
      userRole: 'Mahasiswa',
    );
    addTearDown(AuthSession.instance.clear);

    await tester.pumpWidget(
      const MaterialApp(home: ProfileSetupPage()),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('salmanuroktavia'), findsNothing);
    expect(find.textContaining('Desainer grafis & ilustrator digital'), findsNothing);
    expect(find.text('YS'), findsOneWidget);
  });

  testWidgets('WalletPage: menampilkan desain clay/glass baru dan kontrol penarikan lengkap',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      AppScope(
        dependencies: AppDependencies.offline(),
        child: const MaterialApp(home: WalletPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('TERPROTEKSI'), findsOneWidget);
    expect(find.text('Transfer Bank'), findsOneWidget);
    expect(find.text('E-Wallet'), findsOneWidget);
    expect(find.byKey(const Key('wallet-account-input')), findsOneWidget);
    expect(find.byKey(const Key('wallet-amount-input')), findsOneWidget);
    expect(find.byKey(const Key('wallet-fill-max')), findsOneWidget);
    expect(find.byKey(const Key('wallet-withdraw')), findsOneWidget);
  });

  testWidgets('ProfileSetupPage: pilih foto profil dari galeri & hapus foto',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // Valid 1x1 transparent PNG bytes
    final samplePng = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
    );

    AuthSession.instance.save(
      token: 'tok-aj',
      id: 'aj-id',
      name: 'Ahmad Jaenudin',
      userEmail: 'ahmad@gmail.com',
      userRole: 'Mahasiswa',
    );
    addTearDown(AuthSession.instance.clear);

    await tester.pumpWidget(
      MaterialApp(
        home: ProfileSetupPage(
          pickPhoto: () async => samplePng,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Pilih Foto dari Galeri'), findsOneWidget);
    expect(find.byKey(const Key('profile-remove-photo')), findsNothing);

    await tester.tap(find.byKey(const Key('profile-pick-photo')));
    await tester.pumpAndSettle();

    expect(find.byType(Image), findsOneWidget);
    expect(find.text('Ganti Foto'), findsOneWidget);
    expect(find.byKey(const Key('profile-remove-photo')), findsOneWidget);

    await tester.tap(find.byKey(const Key('profile-remove-photo')));
    await tester.pumpAndSettle();

    expect(find.byType(Image), findsNothing);
    expect(find.text('Pilih Foto dari Galeri'), findsOneWidget);
    expect(find.text('AJ'), findsOneWidget);
  });

  testWidgets('BarterWorkroomPage: pengaju dapat membatalkan tawaran sebelum disepakati',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final fakeDs = _RecordingBarterDataSource();
    final draftBarter = BarterAgreementModel(
      id: 'btr-cancel-test',
      listingId: 'lst-1',
      pengajuId: 'aj-id',
      penerimaId: 'np-id',
      deskripsiJasaPengaju: 'Edit Design Canva',
      deskripsiJasaPenerima: 'Editing Reels Tiktok',
      tenggatPekerjaan: DateTime(2026, 12, 1),
      setujuPengaju: true,
      setujuPenerima: false,
      konfirmasiSelesaiPengaju: false,
      konfirmasiSelesaiPenerima: false,
      status: 'Diajukan',
      statusKode: 'requested',
      namaPengaju: 'Ahmad Jaenudin',
      namaPenerima: 'Nadia Pratiwi',
    );

    AuthSession.instance.save(
      token: 'tok-aj',
      id: 'aj-id',
      name: 'Ahmad Jaenudin',
      userEmail: 'ahmad@gmail.com',
      userRole: 'Mahasiswa',
    );
    addTearDown(AuthSession.instance.clear);

    await tester.pumpWidget(
      AppScope(
        dependencies: AppDependencies.offline(barterDataSource: fakeDs),
        child: MaterialApp(home: BarterWorkroomPage(barter: draftBarter)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('barter-cancel')), findsOneWidget);
    expect(find.byKey(const Key('barter-reject')), findsNothing);

    await tester.ensureVisible(find.byKey(const Key('barter-cancel')));
    await tester.tap(find.byKey(const Key('barter-cancel')));
    await tester.pumpAndSettle();

    expect(fakeDs.cancelledIds, ['btr-cancel-test']);
    expect(fakeDs.rejectedIds, isEmpty);
    expect(find.byKey(const Key('barter-cancelled-banner')), findsOneWidget);

    // Sisi penerima melihat tombol Tolak Tawaran Barter (reject)
    AuthSession.instance.save(
      token: 'tok-np',
      id: 'np-id',
      name: 'Nadia Pratiwi',
      userEmail: 'nadia@gmail.com',
      userRole: 'Mahasiswa',
    );
    await tester.pumpWidget(
      AppScope(
        dependencies: AppDependencies.offline(barterDataSource: fakeDs),
        child: MaterialApp(
          key: const ValueKey('receiver-view'),
          home: BarterWorkroomPage(barter: draftBarter),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('barter-reject')), findsOneWidget);
    expect(find.byKey(const Key('barter-cancel')), findsNothing);
  });

  test('matchBarterCandidates: memisahkan yang dicari vs barterWant & mendeteksi cocok 2 arah', () {
    const candidates = [
      ServiceListing(
        id: 'ui-ahmad',
        title: 'Design UI Mobile',
        description: 'Desain aplikasi online shop dengan Figma',
        offerType: OfferType.paidAndBarter,
        providerName: 'Ahmad Jaenudin',
        skillName: 'Desain UI/UX & Grafis Poster',
        category: 'Desain',
        barterWant: 'Editing Video Youtube 30 menit',
      ),
      ServiceListing(
        id: 'poster-nadia',
        title: 'Desain Poster UMKM Pro',
        description: 'Poster promosi UMKM cepat',
        offerType: OfferType.paidAndBarter,
        providerName: 'Nadia Pratiwi',
        skillName: 'Desain UI/UX & Grafis Poster',
        category: 'Desain',
        barterWant: 'Jasa Editing Video Reels',
      ),
      ServiceListing(
        id: 'video-sinta',
        title: 'Edit Video Reels & Shorts',
        description: 'Color grading dan cut dinamis video pendek',
        offerType: OfferType.barter,
        providerName: 'Sinta Lestari',
        skillName: 'Editing Video & Motion',
        category: 'Video',
        barterWant: 'Desain UI Mobile',
      ),
    ];

    // Cari "Editing Video" TIDAK boleh mencocokkan Design UI Mobile yang hanya MENCARI Editing Video
    final searchVideo = matchBarterCandidates(
      candidates: candidates,
      needQuery: 'Editing Video',
      currentUserName: 'Fadillah Ananda',
    );
    expect(searchVideo.map((m) => m.listing.id).toList(), ['video-sinta']);

    // Cari "Desain" dengan tawaran "Editing Video" harus menandai Cocok 2 Arah pada Desain
    final searchMutual = matchBarterCandidates(
      candidates: candidates,
      needQuery: 'Desain',
      offerQuery: 'Editing Video',
      currentUserName: 'Ahmad Jaenudin',
    );
    expect(searchMutual.map((m) => m.listing.id).toList(), ['poster-nadia']);
    expect(searchMutual.first.isMutualMatch, isTrue);
    expect(searchMutual.first.needMatched, isTrue);
  });

  testWidgets('BarterProposePage: kunci field terpisah & nonaktif bila tidak ada mitra cocok',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    AppConfig.customUseMockData = false;
    addTearDown(() => AppConfig.customUseMockData = null);

    const candidates = [
      ServiceListing(
        id: 'poster-nadia',
        title: 'Desain Poster UMKM Pro',
        description: 'Poster promosi UMKM cepat',
        offerType: OfferType.paidAndBarter,
        providerName: 'Nadia Pratiwi',
        skillName: 'Desain UI/UX & Grafis Poster',
        category: 'Desain',
        barterWant: 'Jasa Editing Video Reels',
      ),
    ];

    await tester.pumpWidget(
      AppScope(
        dependencies: AppDependencies.offline(),
        child: const MaterialApp(
          home: BarterProposePage(initialCandidates: candidates),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Mengisi tautan portofolio tidak boleh mengubah estimasi durasi
    const figmaUrl =
        'https://www.figma.com/design/7BVP6VW8NteNC0cjQulQt3/SakuSkill?node-id=321-996&t=h8K7lgMcfvUmjcTU-0';
    final portfolioFinder = find.byKey(const Key('barter-portfolio-input'));
    await tester.ensureVisible(portfolioFinder);
    await tester.enterText(portfolioFinder, figmaUrl);
    await tester.pumpAndSettle();

    final daysField = tester.widget<SakuTextField>(
      find.byKey(const Key('barter-days-input')),
    );
    final portfolioField = tester.widget<SakuTextField>(portfolioFinder);
    expect(daysField.controller?.text, '4');
    expect(portfolioField.controller?.text, figmaUrl);

    // Cari keahlian yang tidak ditawarkan kandidat -> empty card & submit nonaktif
    await tester.ensureVisible(find.byKey(const Key('barter-match-search')));
    await tester.enterText(
      find.byKey(const Key('barter-match-search')),
      'Install Linux Server',
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('barter-match-empty')), findsOneWidget);
    expect(find.byKey(const Key('barter-target-card')), findsNothing);
    expect(find.text('Pilih Mitra yang Sesuai Dahulu'), findsOneWidget);
  });

  testWidgets('WalletPage: kartu metode sama tinggi & 4 kanal E-Wallet sejajar mulus tanpa ChoiceChip',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      AppScope(
        dependencies: AppDependencies.offline(),
        child: const MaterialApp(home: WalletPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(ChoiceChip), findsNothing);
    final bankBox = tester.getRect(find.text('Transfer Bank').first);
    final ewalletBox = tester.getRect(find.text('E-Wallet').first);
    expect((bankBox.top - ewalletBox.top).abs(), lessThan(2.0));

    await tester.tap(find.text('E-Wallet'));
    await tester.pumpAndSettle();

    expect(find.byType(ChoiceChip), findsNothing);
    final gopayY = tester.getTopLeft(find.text('GoPay')).dy;
    final shopeeY = tester.getTopLeft(find.text('ShopeePay')).dy;
    expect((gopayY - shopeeY).abs(), lessThan(2.0));

    await tester.tap(find.text('OVO'));
    await tester.pumpAndSettle();
    expect(find.text('Nomor HP E-Wallet Tujuan'), findsOneWidget);
  });

  testWidgets('SakuTextField: didUpdateWidget memperbarui controller ketika controller diganti',
      (tester) async {
    final ctrlA = TextEditingController(text: '4');
    final ctrlB = TextEditingController(text: 'https://example.com');
    addTearDown(ctrlA.dispose);
    addTearDown(ctrlB.dispose);

    var useB = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Column(
              children: [
                SakuTextField(
                  controller: useB ? ctrlB : ctrlA,
                  hint: 'Input uji',
                ),
                TextButton(
                  onPressed: () => setState(() => useB = true),
                  child: const Text('Ganti'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    expect(find.text('4'), findsOneWidget);
    await tester.tap(find.text('Ganti'));
    await tester.pumpAndSettle();

    expect(find.text('https://example.com'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'https://baru.id');
    await tester.pumpAndSettle();

    expect(ctrlA.text, '4');
    expect(ctrlB.text, 'https://baru.id');
  });

  test('EscrowOrderModel: menentukan lawan transaksi sesuai akun login & membaca payment flat', () {
    AuthSession.instance.save(
      token: 'tok-salma',
      id: 'salma-id',
      name: 'Salma Nur Oktavia',
      userEmail: 'salma@gmail.com',
      userRole: 'Mahasiswa',
    );
    addTearDown(AuthSession.instance.clear);

    final parsed = EscrowOrderModel.fromJson({
      'order_id': '6900659e-b44f-467b-aaaf-cda4ef1d96e0',
      'pelanggan_id': 'sarah-id',
      'penyedia_id': 'salma-id',
      'nama_pelanggan': 'Sarah Nabila',
      'nama_penyedia': 'Salma Nur Oktavia',
      'snapshot_judul': 'Jasa Design Grafis',
      'harga_kesepakatan': 50000,
      'status_pesanan': 'Disepakati',
      'status_kode': 'accepted',
      'payment_status_kode': 'success',
      'tautan_berkas': 'https://drive.google.com/file/d/final',
      'sudah_diulas': true,
    });

    expect(parsed.namaLawanTransaksi, 'Sarah Nabila');
    expect(parsed.peranLawanTransaksi, 'Pelanggan');
    expect(parsed.isCurrentUserProvider(), isTrue);
    expect(parsed.bolehLanjutInProgress, isTrue);
    expect(parsed.sudahDiulas, isTrue);
    expect(parsed.tautanBerkas, 'https://drive.google.com/file/d/final');
  });

  test('friendlyErrorMessage: menyembunyikan detail SocketException/ClientException/URI teknis', () {
    final netMsg = friendlyErrorMessage(
      Exception(
        'ClientException with SocketException: Software caused connection abort (OS Error: Software caused connection abort, errno = 103), address = sakuskill.vercel.app, uri=https://sakuskill.vercel.app/api/v1/orders',
      ),
      fallback: 'Gagal menyegarkan pesanan.',
    );
    expect(netMsg, contains('Koneksi ke server terputus'));
    expect(netMsg, isNot(contains('SocketException')));
    expect(netMsg, isNot(contains('vercel.app')));

    final escrowMsg = friendlyErrorMessage(
      const EscrowException(
        'Pesanan ini sudah selesai.',
        code: 'INVALID_STATE_TRANSITION',
      ),
    );
    expect(escrowMsg, 'Pesanan ini sudah selesai.');
    expect(escrowMsg, isNot(contains('EscrowException')));
  });

  testWidgets('OrderTrackingPage (Penyedia): tampilkan nama klien, hindari dobel Dana/Brief, dan routing SubmitWork',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    AuthSession.instance.save(
      token: 'tok-salma',
      id: 'salma-id',
      name: 'Salma Nur Oktavia',
      userEmail: 'salma@gmail.com',
      userRole: 'Mahasiswa',
    );
    addTearDown(AuthSession.instance.clear);

    final order = EscrowOrderModel(
      orderId: '6900659e-b44f-467b-aaaf-cda4ef1d96e0',
      kodePesanan: 'ORD-6900659E',
      judulLayanan: 'Jasa Design Grafis',
      statusPesanan: 'Dikerjakan',
      statusEscrow: 'Dana Ditahan (Simulasi)',
      harga: 50000,
      stepperTahap: 2,
      statusKode: 'in_progress',
      paymentStatusKode: 'success',
      bolehLanjutInProgress: true,
      pelangganId: 'sarah-id',
      penyediaId: 'salma-id',
      namaLawanTransaksi: 'Sarah Nabila',
      peranLawanTransaksi: 'Pelanggan',
      deskripsiBrief: 'Pesanan: Jasa Design Grafis\nCatatan: Banner 3x1 m',
      catatanBrief: 'Pesanan: Jasa Design Grafis\nCatatan: Banner 3x1 m',
      detikTersisa: const Duration(hours: 23, minutes: 59).inSeconds,
    );

    await tester.pumpWidget(
      AppScope(
        dependencies: AppDependencies.offline(),
        child: MaterialApp(
          home: OrderTrackingPage(order: order),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Dana Dana Ditahan'), findsNothing);
    expect(find.text('Buka Chat dengan Sarah'), findsOneWidget);
    expect(find.text('Buka Chat dengan Salma'), findsNothing);
    expect(find.text('SISA TENGGAT PENGERJAAN ANDA'), findsOneWidget);
    expect(find.text('Kirim Bukti & Ajukan Selesai'), findsOneWidget);
    expect(
      find.text('Brief: Pesanan: Jasa Design Grafis\nCatatan: Banner 3x1 m'),
      findsOneWidget,
    );
  });

  testWidgets('IncomingOrderPage (Penyedia): tampilkan nama klien & kode pesanan tanpa lokasi Cibiru palsu',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    AuthSession.instance.save(
      token: 'tok-salma',
      id: 'salma-id',
      name: 'Salma Nur Oktavia',
      userEmail: 'salma@gmail.com',
      userRole: 'Mahasiswa',
    );
    addTearDown(AuthSession.instance.clear);

    const order = EscrowOrderModel(
      orderId: '6900659e-b44f-467b-aaaf-cda4ef1d96e0',
      kodePesanan: 'ORD-6900659E',
      judulLayanan: 'Jasa Design Grafis',
      statusPesanan: 'Disepakati',
      statusEscrow: 'Dana Ditahan (Simulasi)',
      harga: 50000,
      stepperTahap: 2,
      statusKode: 'accepted',
      paymentStatusKode: 'success',
      bolehLanjutInProgress: true,
      pelangganId: 'sarah-id',
      penyediaId: 'salma-id',
      namaLawanTransaksi: 'Sarah Nabila',
      peranLawanTransaksi: 'Pelanggan',
    );

    await tester.pumpWidget(
      AppScope(
        dependencies: AppDependencies.offline(),
        child: const MaterialApp(
          home: IncomingOrderPage(order: order, isProviderView: true),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Sarah Nabila'), findsOneWidget);
    expect(find.text('Pelanggan · ORD-6900659E'), findsOneWidget);
    expect(find.text('Buka Chat dengan Sarah'), findsOneWidget);
    expect(find.textContaining('Cibiru, Bandung'), findsNothing);
  });

  testWidgets('WorkroomPage & SubmitWorkPage (Pesanan Selesai): hentikan timer/75% dan blokir kirim bukti ulang',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    AuthSession.instance.save(
      token: 'tok-salma',
      id: 'salma-id',
      name: 'Salma Nur Oktavia',
      userEmail: 'salma@gmail.com',
      userRole: 'Mahasiswa',
    );
    addTearDown(AuthSession.instance.clear);

    const completedOrder = EscrowOrderModel(
      orderId: '6900659e-b44f-467b-aaaf-cda4ef1d96e0',
      kodePesanan: 'ORD-6900659E',
      judulLayanan: 'Jasa Design Grafis',
      statusPesanan: 'Selesai',
      statusEscrow: 'Dana Dilepas ke Penyedia (Simulasi)',
      harga: 50000,
      stepperTahap: 4,
      statusKode: 'completed',
      paymentStatusKode: 'success',
      bolehLanjutInProgress: true,
      pelangganId: 'sarah-id',
      penyediaId: 'salma-id',
      namaLawanTransaksi: 'Sarah Nabila',
      peranLawanTransaksi: 'Pelanggan',
      tautanBerkas: 'https://drive.google.com/drive/folders/desain-final',
    );

    await tester.pumpWidget(
      AppScope(
        dependencies: AppDependencies.offline(),
        child: const MaterialApp(home: WorkroomPage(order: completedOrder)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('SISA WAKTU PENGERJAAN'), findsNothing);
    expect(find.textContaining('75% Selesai'), findsNothing);
    expect(find.textContaining('Sedang Dikerjakan'), findsNothing);
    expect(find.byKey(const Key('workroom-submit')), findsNothing);
    expect(find.text('Progres: 100% Selesai · Dana Dilepas'), findsOneWidget);
    expect(find.text('https://drive.google.com/drive/folders/desain-final'), findsOneWidget);

    await tester.pumpWidget(
      AppScope(
        dependencies: AppDependencies.offline(),
        child: const MaterialApp(home: SubmitWorkPage(order: completedOrder)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('submit-work')), findsNothing);
    expect(find.textContaining('sudah berstatus Selesai'), findsOneWidget);
  });

  testWidgets('OrderDonePage (Penyedia): tampilkan dana masuk ke Dompet Anda tanpa form ulasan pelanggan',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    AuthSession.instance.save(
      token: 'tok-salma',
      id: 'salma-id',
      name: 'Salma Nur Oktavia',
      userEmail: 'salma@gmail.com',
      userRole: 'Mahasiswa',
    );
    addTearDown(AuthSession.instance.clear);

    const completedOrder = EscrowOrderModel(
      orderId: '6900659e-b44f-467b-aaaf-cda4ef1d96e0',
      kodePesanan: 'ORD-6900659E',
      judulLayanan: 'Jasa Design Grafis',
      statusPesanan: 'Selesai',
      statusEscrow: 'Dana Dilepas ke Penyedia (Simulasi)',
      harga: 50000,
      stepperTahap: 4,
      statusKode: 'completed',
      paymentStatusKode: 'success',
      bolehLanjutInProgress: true,
      pelangganId: 'sarah-id',
      penyediaId: 'salma-id',
      namaLawanTransaksi: 'Sarah Nabila',
      peranLawanTransaksi: 'Pelanggan',
    );

    await tester.pumpWidget(
      AppScope(
        dependencies: AppDependencies.offline(),
        child: const MaterialApp(home: OrderDonePage(order: completedOrder)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Dana telah diteruskan ke Saldo Dompet Anda.'), findsOneWidget);
    expect(find.byKey(const Key('done-submit')), findsNothing);
  });

  testWidgets('MainShell: pindah tab Aktivitas/Chat lalu kembali ke Beranda tidak macet',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      SakuSkillApp(
        dependencies: AppDependencies.offline(),
        initialRoute: AppRoutes.shell,
      ),
    );
    await tester.pumpAndSettle();

    // Pindah ke Aktivitas lalu ke Chat lalu kembali ke Beranda
    await tester.tap(find.byKey(const Key('nav-activity')));
    await tester.pumpAndSettle();
    expect(find.text('Aktivitas Saya'), findsOneWidget);

    await tester.tap(find.byKey(const Key('nav-chat')));
    await tester.pumpAndSettle();
    expect(find.text('Pesan & Diskusi'), findsOneWidget);

    await tester.tap(find.byKey(const Key('nav-home')));
    await tester.pumpAndSettle();

    // Pastikan Beranda tampil di depan & bisa di-tap tanpa tertimpa tab lain
    expect(find.text('Temukan keahlian di sekitarmu'), findsOneWidget);
    await tester.tap(find.byKey(const Key('home-search-field')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('search-input')), findsOneWidget);
  });

  testWidgets('PinnedChatScaffold: chat lama di atas, terbaru di bawah & tombol + sisipkan template',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PinnedChatScaffold(
          header: const Text('Mitra QA'),
          agreementCard: const Text('KESEPAKATAN'),
          messages: const [
            ChatMessage(text: 'Pesan Pertama (Lama)', time: '10:00 WIB'),
            ChatMessage(text: 'Pesan Kedua (Terbaru)', time: '10:05 WIB', mine: true),
          ],
          onSendMessage: (_) async => true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final topOld = tester.getTopLeft(find.text('Pesan Pertama (Lama)')).dy;
    final topNew = tester.getTopLeft(find.text('Pesan Kedua (Terbaru)')).dy;
    expect(topOld, lessThan(topNew));

    await tester.tap(find.byKey(const Key('chat-quick-insert')));
    await tester.pumpAndSettle();
    expect(find.text('Sisipkan Pesan Cepat'), findsOneWidget);

    await tester.tap(
      find.text('Halo, saya ingin mengonfirmasi detail dan tenggat pengerjaan.'),
    );
    await tester.pumpAndSettle();

    final textField = tester.widget<TextField>(find.byKey(const Key('chat-input')));
    expect(
      textField.controller?.text,
      'Halo, saya ingin mengonfirmasi detail dan tenggat pengerjaan.',
    );
  });

  testWidgets('BarterWorkroomPage & BarterDonePage: kirim link hasil & blokir ulasan ganda',
      (tester) async {
    final fakeDs = _RecordingBarterDataSource();
    final inProgressBarter = BarterAgreementModel(
      id: 'btr-prog-1',
      listingId: 'lst-1',
      pengajuId: 'aj-id',
      penerimaId: 'np-id',
      deskripsiJasaPengaju: 'Desain UI Figma',
      deskripsiJasaPenerima: 'Edit Video Reels',
      tenggatPekerjaan: DateTime(2026, 12, 10),
      setujuPengaju: true,
      setujuPenerima: true,
      konfirmasiSelesaiPengaju: false,
      konfirmasiSelesaiPenerima: false,
      status: 'Dikerjakan',
      statusKode: 'in_progress',
      namaPengaju: 'Ahmad Jaenudin',
      namaPenerima: 'Nadia Pratiwi',
    );

    AuthSession.instance.save(
      token: 'tok-aj',
      id: 'aj-id',
      name: 'Ahmad Jaenudin',
      userEmail: 'ahmad@gmail.com',
      userRole: 'Mahasiswa',
    );
    addTearDown(AuthSession.instance.clear);

    await tester.pumpWidget(
      AppScope(
        dependencies: AppDependencies.offline(barterDataSource: fakeDs),
        child: MaterialApp(home: BarterWorkroomPage(barter: inProgressBarter)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('barter-submit')));
    await tester.tap(find.byKey(const Key('barter-submit')));
    await tester.pumpAndSettle();

    expect(find.text('Kirim Hasil Karya Barter'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('barter-deliverable-link')),
      'https://drive.google.com/file/d/barter-hasil',
    );
    await tester.enterText(
      find.byKey(const Key('barter-deliverable-notes')),
      'File final sudah diunggah.',
    );
    await tester.tap(
      find.text('Hasil karya bagian saya sudah selesai dan siap ditinjau mitra.'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kirim Hasil & Konfirmasi'));
    await tester.pumpAndSettle();

    expect(fakeDs.confirmedLinks, ['https://drive.google.com/file/d/barter-hasil']);
    expect(fakeDs.confirmedNotes, ['File final sudah diunggah.']);

    // Sudah selesai dan sudah diulas -> tombol Beri Rating tersembunyi di Workroom & Done
    final reviewedBarter = BarterAgreementModel(
      id: 'btr-done-1',
      listingId: 'lst-1',
      pengajuId: 'aj-id',
      penerimaId: 'np-id',
      deskripsiJasaPengaju: 'Desain UI Figma',
      deskripsiJasaPenerima: 'Edit Video Reels',
      tenggatPekerjaan: DateTime(2026, 12, 10),
      setujuPengaju: true,
      setujuPenerima: true,
      konfirmasiSelesaiPengaju: true,
      konfirmasiSelesaiPenerima: true,
      status: 'Selesai',
      statusKode: 'completed',
      namaPengaju: 'Ahmad Jaenudin',
      namaPenerima: 'Nadia Pratiwi',
      tautanBerkasPengaju: 'https://drive.google.com/file/d/ui-final',
      sudahDiulas: true,
      ratingSaya: 5,
    );

    await tester.pumpWidget(
      AppScope(
        dependencies: AppDependencies.offline(barterDataSource: fakeDs),
        child: MaterialApp(
          key: const ValueKey('workroom-reviewed'),
          home: BarterWorkroomPage(barter: reviewedBarter),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('barter-already-reviewed')), findsOneWidget);
    expect(find.byKey(const Key('barter-mutual-review')), findsNothing);
    expect(find.text('https://drive.google.com/file/d/ui-final'), findsOneWidget);

    await tester.pumpWidget(
      AppScope(
        dependencies: AppDependencies.offline(barterDataSource: fakeDs),
        child: MaterialApp(
          key: const ValueKey('done-reviewed'),
          home: BarterDonePage(barter: reviewedBarter),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('barter-done-already-reviewed')), findsOneWidget);
    expect(find.byKey(const Key('barter-done-submit')), findsNothing);
  });

  test('Model chat inbox deserializes unread_count and pesan_terakhir cleanly', () {
    final order = EscrowOrderModel.fromJson({
      'order_id': 'ord-99',
      'pelanggan_id': 'u-1',
      'penyedia_id': 'u-2',
      'unread_count': 2,
      'pesan_terakhir': {
        'isi_pesan': 'Halo kak, sudah siap',
        'sender_id': 'u-2',
        'dibuat_pada': '2026-12-07T10:00:00.000Z',
      },
    });
    expect(order.unreadCount, 2);
    expect(order.lastMessageText, 'Halo kak, sudah siap');
    expect(order.lastMessageSenderId, 'u-2');
    expect(order.lastMessageAt, isNotNull);

    final barter = BarterAgreementModel.fromJson({
      'barter_id': 'btr-99',
      'pengaju_id': 'u-1',
      'penerima_id': 'u-2',
      'unread_count': 1,
      'sudah_diulas': true,
      'rating_saya': 4,
      'tautan_berkas_pengaju': 'https://drive.google.com/a',
      'pesan_terakhir': {
        'isi_pesan': 'Hasil barter selesai',
        'sender_id': 'u-2',
        'dibuat_pada': '2026-12-07T11:00:00.000Z',
      },
    });
    expect(barter.unreadCount, 1);
    expect(barter.sudahDiulas, isTrue);
    expect(barter.ratingSaya, 4);
    expect(barter.tautanBerkasPengaju, 'https://drive.google.com/a');
    expect(barter.lastMessageText, 'Hasil barter selesai');
  });

  testWidgets('OrderChatPage & EscrowPaymentPage: mencegah bayar 2x saat pembayaran sudah lunas + tenggat 1 hari akurat',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    AppConfig.customUseMockData = false;
    addTearDown(() => AppConfig.customUseMockData = null);

    AuthSession.instance.save(
      token: 'tok-cust',
      id: 'cust-1',
      name: 'Pelanggan QA',
      userEmail: 'cust@example.com',
      userRole: 'Mahasiswa',
    );
    addTearDown(AuthSession.instance.clear);

    const paidAcceptedOrder = EscrowOrderModel(
      orderId: 'ord-paid-1',
      kodePesanan: 'ORD-57DDA966',
      judulLayanan: 'Bimbingan Belajar',
      statusPesanan: 'Disepakati',
      statusEscrow: 'Dana Ditahan (Saldo Dompet)',
      harga: 50000,
      stepperTahap: 2,
      statusKode: 'accepted',
      paymentStatusKode: 'success',
      bolehLanjutInProgress: true,
      pelangganId: 'cust-1',
      penyediaId: 'prov-1',
      namaLawanTransaksi: 'Ivana Ariyanti',
      peranLawanTransaksi: 'Penyedia Jasa',
      detikTersisa: 86400 + 780, // 1 hari + 13 menit tetap terbaca Tenggat: 1 Hari
    );

    await tester.pumpWidget(
      AppScope(
        dependencies: AppDependencies.offline(),
        child: const MaterialApp(home: OrderChatPage(order: paidAcceptedOrder)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('chat-agree')), findsNothing);
    expect(find.byKey(const Key('chat-payment-paid-banner')), findsOneWidget);
    expect(find.byKey(const Key('chat-track-paid')), findsOneWidget);
    expect(find.textContaining('Tenggat: 1 Hari'), findsOneWidget);

    await tester.pumpWidget(
      AppScope(
        dependencies: AppDependencies.offline(),
        child: const MaterialApp(
          key: ValueKey('payment-guard'),
          home: EscrowPaymentPage(order: paidAcceptedOrder),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('payment-already-paid')), findsOneWidget);
    expect(find.byKey(const Key('payment-submit')), findsNothing);
  });

  testWidgets('BarterProposePage: menampilkan seluruh 8 mitra cocok tanpa dipotong 5',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 3200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    AppConfig.customUseMockData = false;
    addTearDown(() => AppConfig.customUseMockData = null);

    final eightCandidates = [
      for (var i = 1; i <= 8; i++)
        ServiceListing(
          id: 'cand-$i',
          title: 'Layanan Barter $i',
          description: 'Jasa keahlian $i siap ditukar.',
          offerType: OfferType.paidAndBarter,
          providerName: 'Mitra $i',
          providerId: 'u-$i',
          skillName: 'Desain UI/UX',
          category: 'Desain',
          barterWant: 'Editing Video',
        ),
    ];

    await tester.pumpWidget(
      AppScope(
        dependencies: AppDependencies.offline(),
        child: MaterialApp(
          home: BarterProposePage(initialCandidates: eightCandidates),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('MITRA COCOK (8)'), findsOneWidget);
    for (var i = 1; i <= 8; i++) {
      expect(find.byKey(ValueKey('match-cand-$i')), findsOneWidget);
    }
  });

  test('Model avatar resolution mengubah relative /users/:id/avatar ke URL absolut', () {
    final listing = ServiceListingModel.fromJson({
      'listing_id': 'lst-av-1',
      'judul': 'Desain Poster',
      'deskripsi': 'Cepat',
      'harga': 50000,
      'tipe_penawaran': 'Berbayar',
      'nama_penyedia': 'Ivana Ariyanti',
      'penyedia_id': 'u-ivana',
      'foto_profil_penyedia': '/users/u-ivana/avatar?v=abc123',
      'nama_keterampilan': 'Desain',
      'kategori': 'Desain',
    });
    expect(
      listing.providerAvatarUrl,
      '${AppConfig.apiBaseUrl}/users/u-ivana/avatar?v=abc123',
    );

    final order = EscrowOrderModel.fromJson({
      'order_id': 'ord-av-1',
      'pelanggan_id': 'u-me',
      'penyedia_id': 'u-ivana',
      'lawan_transaksi': {
        'user_id': 'u-ivana',
        'nama': 'Ivana Ariyanti',
        'peran': 'Penyedia Jasa',
        'foto_profil': '/users/u-ivana/avatar?v=xyz',
      },
    });
    expect(
      order.fotoProfilLawanTransaksi,
      '${AppConfig.apiBaseUrl}/users/u-ivana/avatar?v=xyz',
    );

    final barter = BarterAgreementModel.fromJson({
      'barter_id': 'btr-av-1',
      'pengaju_id': 'u-me',
      'penerima_id': 'u-ivana',
      'foto_profil_pengaju': '/users/u-me/avatar?v=1',
      'foto_profil_penerima': '/users/u-ivana/avatar?v=2',
    });
    expect(
      barter.partnerAvatarUrl('u-me'),
      '${AppConfig.apiBaseUrl}/users/u-ivana/avatar?v=2',
    );
  });

  test('DiscoveryRepositoryImpl cache menyaring radius/kind tanpa request berulang', () async {
    var netCalls = 0;
    final mockHttp = MockClient((req) async {
      netCalls++;
      return http.Response(
        jsonEncode({
          'success': true,
          'data': [
            {
              'listing_id': 'l-1',
              'judul': 'Jasa 1',
              'deskripsi': 'Deskripsi 1',
              'harga': 50000,
              'tipe_penawaran': 'Berbayar',
              'nama_penyedia': 'User Satu',
              'penyedia_id': 'u-1',
              'nama_keterampilan': 'Desain',
              'kategori': 'Desain',
              'latitude': AppConfig.campusCenter.latitude,
              'longitude': AppConfig.campusCenter.longitude,
              'jarak_km': 0,
            },
            {
              'listing_id': 'l-2',
              'judul': 'Jasa 2',
              'deskripsi': 'Deskripsi 2',
              'harga': 60000,
              'tipe_penawaran': 'Berbayar dan Barter',
              'nama_penyedia': 'User Dua',
              'penyedia_id': 'u-2',
              'nama_keterampilan': 'Video',
              'kategori': 'Fotografi',
              'latitude': AppConfig.campusCenter.latitude,
              'longitude': AppConfig.campusCenter.longitude,
              'jarak_km': 0,
            },
          ],
        }),
        200,
      );
    });

    final repo = DiscoveryRepositoryImpl(
      remote: DiscoveryRemoteDataSource(client: mockHttp),
      local: const DiscoveryLocalDataSource(),
      forceLocal: false,
    );

    final first = await repo.searchNearby(const DiscoveryFilter(radiusMeters: 2000));
    expect(netCalls, 1);
    expect(first.listings.length, 2);
    expect(repo.cachedListings.length, 2);

    final filtered = await repo.searchNearby(
      const DiscoveryFilter(radiusMeters: 1000, barterOnly: true),
    );
    expect(netCalls, 1, reason: 'Filter radius lebih kecil & barter harus pakai cache 0ms');
    expect(filtered.listings.map((e) => e.id).toList(), ['l-2']);
  });

  testWidgets('CampusMapPage Explore menampilkan deck geser banyak jasa di radar',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final deps = AppDependencies.offline();
    final discoveryController = deps.createDiscoveryController();
    addTearDown(discoveryController.dispose);
    await discoveryController.init();

    await tester.pumpWidget(
      AppScope(
        dependencies: deps,
        child: DiscoveryScope(
          controller: discoveryController,
          child: const MaterialApp(
            home: Scaffold(
              body: CampusMapPage(enableTileNetwork: false),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('1 dari '), findsOneWidget);
    expect(find.byKey(const Key('map-next-card')), findsOneWidget);

    await tester.tap(find.byKey(const Key('map-next-card')));
    await tester.pumpAndSettle();
    expect(find.textContaining('2 dari '), findsOneWidget);
  });

  testWidgets(
      'PinnedChatScaffold composer pakai hint singkat & file dokumen bisa diunduh/buka',
      (tester) async {
    String? savedName;
    AttachmentHandler.debugSaveOverride = (att) async {
      savedName = att.name;
      return 'Download/SakuSkill/${att.name}';
    };
    addTearDown(() => AttachmentHandler.debugSaveOverride = null);

    final doc = ChatAttachment.fromBytes(
      name: 'Leaflet_SakuSkill.pdf',
      mime: 'application/pdf',
      bytes: Uint8List.fromList(utf8.encode('%PDF-1.4 dummy')),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: PinnedChatScaffold(
          header: const Text('Bianca'),
          agreementCard: const SizedBox.shrink(),
          messages: [
            ChatMessage(
              text: '',
              time: '11:50 WIB',
              attachment: doc,
            ),
          ],
          onSendMessage: (_) async => true,
          onAttach: (_) async => true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Ketik pesan...'), findsOneWidget);
    expect(find.text('Ketik pesan kesepakatan...'), findsNothing);
    expect(find.byKey(const Key('chat-attachment-file')), findsOneWidget);

    await tester.tap(find.byKey(const Key('chat-attachment-file')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('attachment-action-open')), findsOneWidget);
    expect(find.byKey(const Key('attachment-action-download')), findsOneWidget);
    expect(find.byKey(const Key('attachment-action-copy')), findsOneWidget);

    await tester.tap(find.byKey(const Key('attachment-action-download')));
    await tester.pumpAndSettle();

    expect(savedName, 'Leaflet_SakuSkill.pdf');
    expect(
      find.textContaining('Download/SakuSkill/Leaflet_SakuSkill.pdf'),
      findsOneWidget,
    );
  });

  testWidgets(
      'OrderChatPage mode inquiry pra-order tampilkan DISKUSI LAYANAN tanpa auto-draft',
      (tester) async {
    const listing = ServiceListing(
      id: 'lst-ngaji-1',
      title: 'Mengajar Ngaji',
      description: 'Mengajar ngaji anak SD',
      offerType: OfferType.paid,
      providerName: 'Bianca',
      providerId: 'prov-bianca',
      skillName: 'Bimbingan Belajar',
      category: 'Akademik',
      price: 25000,
      deliveryDays: 3,
    );

    await tester.pumpWidget(
      AppScope(
        dependencies: AppDependencies.offline(),
        child: const MaterialApp(
          home: OrderChatPage(listing: listing),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('DISKUSI LAYANAN'), findsOneWidget);
    expect(find.text('BELUM DIAJUKAN'), findsOneWidget);
    expect(find.byKey(const Key('chat-submit-inquiry')), findsOneWidget);
    expect(find.text('DRAFT KESEPAKATAN'), findsNothing);
  });

  testWidgets(
      'OrderChatPage pada status accepted belum dibayar tampilkan batas 24 jam & Batalkan Pesanan',
      (tester) async {
    AuthSession.instance.save(
      token: 'tok',
      id: 'cust-1',
      name: 'Pelanggan Uji',
      userEmail: 'cust@example.com',
      userRole: 'Pelanggan',
    );
    addTearDown(AuthSession.instance.clear);

    final order = EscrowOrderModel.fromJson({
      'order_id': 'ord-unpaid-24h',
      'kode_pesanan': 'ORD-FF6232C8',
      'pelanggan_id': 'cust-1',
      'penyedia_id': 'prov-1',
      'nama_pelanggan': 'Pelanggan Uji',
      'nama_penyedia': 'Faradiba',
      'snapshot_judul': 'Desain Logo',
      'harga_kesepakatan': 40000,
      'status_kode': 'accepted',
      'status_pesanan': 'Disepakati',
      'is_inquiry': false,
      'batas_pembayaran':
          DateTime.now().add(const Duration(hours: 23)).toUtc().toIso8601String(),
      'payment_deadline': {
        'batas_pembayaran':
            DateTime.now().add(const Duration(hours: 23)).toUtc().toIso8601String(),
        'detik_tersisa': 23 * 3600,
        'sudah_kedaluwarsa': false,
      },
    });

    await tester.pumpWidget(
      AppScope(
        dependencies: AppDependencies.offline(),
        child: MaterialApp(
          home: OrderChatPage(order: order),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('chat-payment-deadline-banner')), findsOneWidget);
    expect(find.textContaining('24 jam'), findsOneWidget);
    expect(find.byKey(const Key('chat-agree')), findsOneWidget);
    expect(find.byKey(const Key('chat-cancel-unpaid')), findsOneWidget);
    expect(find.text('Ajukan Penyesuaian Harga / Tenggat'), findsNothing);
  });
}

class _RecordingBarterDataSource extends BarterRemoteDataSource {
  final List<String> cancelledIds = [];
  final List<String> rejectedIds = [];
  final List<String?> confirmedLinks = [];
  final List<String?> confirmedNotes = [];

  @override
  Future<BarterAgreementModel> confirmCompletion(
    String barterId, {
    String? note,
    String? tautanBerkas,
  }) async {
    confirmedNotes.add(note);
    confirmedLinks.add(tautanBerkas);
    return BarterAgreementModel(
      id: barterId,
      listingId: 'lst-1',
      pengajuId: 'aj-id',
      penerimaId: 'np-id',
      deskripsiJasaPengaju: 'Desain UI Figma',
      deskripsiJasaPenerima: 'Edit Video Reels',
      tenggatPekerjaan: DateTime(2026, 12, 10),
      setujuPengaju: true,
      setujuPenerima: true,
      konfirmasiSelesaiPengaju: true,
      konfirmasiSelesaiPenerima: false,
      status: 'Menunggu Konfirmasi',
      statusKode: 'completion_requested',
      namaPengaju: 'Ahmad Jaenudin',
      namaPenerima: 'Nadia Pratiwi',
      tautanBerkasPengaju: tautanBerkas,
      catatanKonfirmasiPengaju: note,
    );
  }

  @override
  Future<BarterAgreementModel> getBarterDetail(String barterId) async {
    throw const BarterException('offline test');
  }

  @override
  Future<BarterAgreementModel> cancelBarter(
    String barterId, {
    String? reason,
  }) async {
    cancelledIds.add(barterId);
    return BarterAgreementModel(
      id: barterId,
      listingId: 'lst-1',
      pengajuId: 'aj-id',
      penerimaId: 'np-id',
      deskripsiJasaPengaju: 'Edit Design Canva',
      deskripsiJasaPenerima: 'Editing Reels Tiktok',
      tenggatPekerjaan: DateTime(2026, 12, 1),
      setujuPengaju: true,
      setujuPenerima: false,
      konfirmasiSelesaiPengaju: false,
      konfirmasiSelesaiPenerima: false,
      status: 'Dibatalkan',
      statusKode: 'cancelled',
      namaPengaju: 'Ahmad Jaenudin',
      namaPenerima: 'Nadia Pratiwi',
    );
  }

  @override
  Future<BarterAgreementModel> rejectBarter(
    String barterId, {
    String? reason,
  }) async {
    rejectedIds.add(barterId);
    return BarterAgreementModel(
      id: barterId,
      listingId: 'lst-1',
      pengajuId: 'aj-id',
      penerimaId: 'np-id',
      deskripsiJasaPengaju: 'Edit Design Canva',
      deskripsiJasaPenerima: 'Editing Reels Tiktok',
      tenggatPekerjaan: DateTime(2026, 12, 1),
      setujuPengaju: true,
      setujuPenerima: false,
      konfirmasiSelesaiPengaju: false,
      konfirmasiSelesaiPenerima: false,
      status: 'Ditolak',
      statusKode: 'rejected',
      namaPengaju: 'Ahmad Jaenudin',
      namaPenerima: 'Nadia Pratiwi',
    );
  }
}
