import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sakuskill/features/escrow/data/datasources/escrow_local_data_source.dart';
import 'package:sakuskill/features/escrow/data/datasources/escrow_remote_data_source.dart';
import 'package:sakuskill/features/escrow/domain/repositories/escrow_repository_impl.dart';

http.Response _json(Object body, int status) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Map<String, Object?> _order({
  required String status,
  required int used,
  String? note,
}) =>
    {
      'order_id': 'o1',
      'kode_pesanan': '#ORD-1',
      'pelanggan_id': 'c1',
      'penyedia_id': 'p1',
      'status_kode': status,
      'status_pesanan': status == 'in_progress' ? 'Dikerjakan' : 'Menunggu Konfirmasi',
      'harga_kesepakatan': '50000',
      'revisi': {
        'batas_maksimal': 2,
        'telah_digunakan': used,
        'sisa_kesempatan': 2 - used,
        'catatan_terakhir': note,
      },
    };

void main() {
  group('QA 2 #1 · Ajukan Revisi', () {
    test('memanggil POST /orders/:id/revision dan memakai kuota dari server',
        () async {
      late http.Request sent;
      final repo = EscrowRepositoryImpl(
        remote: EscrowRemoteDataSource(
          baseUrl: 'http://localhost:3000/api/v1',
          tokenProvider: () async => 'tok',
          client: MockClient((req) async {
            sent = req;
            return _json({
              'success': true,
              'data': _order(status: 'in_progress', used: 1, note: 'Warna kurang terang'),
            }, 200);
          }),
        ),
        local: const EscrowLocalDataSource(),
      );

      final res = await repo.requestRevision(
        orderId: 'o1',
        catatanRevisi: '  Warna kurang terang  ',
      );

      expect(sent.method, 'POST');
      expect(sent.url.path, '/api/v1/orders/o1/revision');
      expect(jsonDecode(sent.body), {'catatan_revisi': 'Warna kurang terang'});
      expect(res.isFallback, isFalse);
      expect(res.data.statusKode, 'in_progress');
      expect(res.data.sisaRevisi, 1);
      expect(res.data.revisiTerpakai, 1);
      expect(res.data.catatanRevisiTerakhir, 'Warna kurang terang');
    });

    test('kuota habis (409) dilempar, tidak pura-pura berhasil', () async {
      final repo = EscrowRepositoryImpl(
        remote: EscrowRemoteDataSource(
          baseUrl: 'http://localhost:3000/api/v1',
          client: MockClient((_) async => _json({
                'success': false,
                'error': {
                  'code': 'REVISION_QUOTA_EXHAUSTED',
                  'message': 'Kuota revisi untuk pesanan ini sudah habis.',
                },
              }, 409)),
        ),
        local: const EscrowLocalDataSource(),
      );
      await expectLater(
        repo.requestRevision(orderId: 'o1', catatanRevisi: 'Tolong perbaiki lagi.'),
        throwsA(isA<EscrowException>()
            .having((e) => e.message, 'pesan', contains('Kuota revisi'))),
      );
    });

    test('server mati → error jaringan, bukan sukses palsu', () async {
      final repo = EscrowRepositoryImpl(
        remote: EscrowRemoteDataSource(
          baseUrl: 'http://localhost:3000/api/v1',
          client: MockClient((_) async => throw http.ClientException('putus')),
        ),
        local: const EscrowLocalDataSource(),
      );
      await expectLater(
        repo.requestRevision(orderId: 'o1', catatanRevisi: 'Tolong perbaiki lagi.'),
        throwsA(isA<EscrowException>()),
      );
    });
  });
}
