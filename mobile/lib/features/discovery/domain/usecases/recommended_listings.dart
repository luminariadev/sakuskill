import '../entities/service_listing.dart';

/// Memilih jasa untuk banner promosi Beranda.
///
/// Hanya penawaran jasa (bukan "Kebutuhan Proyek"). Urutan: rating tertinggi,
/// lalu jumlah ulasan terbanyak, lalu terdekat. Listing tanpa rating tetap
/// boleh tampil setelah yang sudah dinilai, supaya banner tidak kosong pada
/// data baru.
abstract final class RecommendedListings {
  static List<ServiceListing> pick(
    Iterable<ServiceListing> listings, {
    int count = 3,
  }) {
    final offers = listings.where((l) => !l.isRequest).toList();
    offers.sort((a, b) {
      final byRating = (b.rating ?? -1).compareTo(a.rating ?? -1);
      if (byRating != 0) return byRating;
      final byReviews = b.reviewCount.compareTo(a.reviewCount);
      if (byReviews != 0) return byReviews;
      return (a.distanceMeters ?? double.infinity)
          .compareTo(b.distanceMeters ?? double.infinity);
    });
    return offers.take(count).toList(growable: false);
  }
}
