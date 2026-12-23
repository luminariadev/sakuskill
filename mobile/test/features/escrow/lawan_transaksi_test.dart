import 'package:flutter_test/flutter_test.dart';
import 'package:sakuskill/features/escrow/data/models/escrow_order_model.dart';

void main() {
  // Bentuk baris GET /orders: tanpa `lawan_transaksi`, hanya dua nama.
  const row = {
    'order_id': 'o1',
    'listing_id': 'l1',
    'pelanggan_id': 'pelanggan-1',
    'penyedia_id': 'penyedia-1',
    'nama_pelanggan': 'Citra',
    'nama_penyedia': 'Budi',
    'status_kode': 'accepted',
    'harga_kesepakatan': '50000',
  };

  test('penyedia melihat nama pelanggan sebagai lawan transaksi', () {
    final o = EscrowOrderModel.fromJson(row, currentUserId: 'PENYEDIA-1');
    expect(o.namaLawanTransaksi, 'Citra');
    expect(o.peranLawanTransaksi, 'Pelanggan');
  });

  test('pelanggan melihat nama penyedia sebagai lawan transaksi', () {
    final o = EscrowOrderModel.fromJson(row, currentUserId: 'pelanggan-1');
    expect(o.namaLawanTransaksi, 'Budi');
    expect(o.peranLawanTransaksi, 'Penyedia Jasa');
  });
}
