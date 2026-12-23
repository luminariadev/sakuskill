import 'package:flutter_test/flutter_test.dart';
import 'package:sakuskill/features/discovery/domain/entities/service_listing.dart';
import 'package:sakuskill/features/discovery/domain/usecases/recommended_listings.dart';

ServiceListing _l(
  String id, {
  double? rating,
  int reviews = 0,
  double? distance,
  ListingKind kind = ListingKind.offer,
}) =>
    ServiceListing(
      id: id,
      title: id,
      description: '',
      offerType: OfferType.paid,
      providerName: 'P',
      skillName: 'S',
      category: 'Desain',
      rating: rating,
      reviewCount: reviews,
      distanceMeters: distance,
      kind: kind,
    );

void main() {
  test('urut rating, lalu ulasan, lalu jarak; maksimal 3', () {
    final picked = RecommendedListings.pick([
      _l('baru', distance: 50),
      _l('a', rating: 4.5, reviews: 3),
      _l('b', rating: 4.9, reviews: 1),
      _l('c', rating: 4.9, reviews: 10),
      _l('d', rating: 4.5, reviews: 3, distance: 10),
    ]);
    expect(picked.map((l) => l.id), ['c', 'b', 'd']);
  });

  test('kebutuhan proyek tidak dipromosikan; tanpa rating tetap tampil', () {
    final picked = RecommendedListings.pick([
      _l('req', rating: 5, kind: ListingKind.request),
      _l('baru-jauh', distance: 900),
      _l('baru-dekat', distance: 100),
    ]);
    expect(picked.map((l) => l.id), ['baru-dekat', 'baru-jauh']);
  });
}
