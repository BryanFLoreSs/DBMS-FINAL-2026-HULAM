import 'package:flutter/material.dart' show DateTimeRange;

class SampleTool {
  const SampleTool({
    required this.name,
    required this.owner,
    required this.description,
    required this.category,
    this.image,
    this.owned = false,
    this.listingIndex,
    this.canBorrowWithRental = false,
    this.blockedDates = const [],
    this.rate = 0,
  });

  final String name;
  final String owner;
  final String description;
  final String category;
  final String? image;
  final bool owned;
  final int? listingIndex;
  final bool canBorrowWithRental;
  final List<DateTimeRange> blockedDates;
  bool get canBorrow => !rents || canBorrowWithRental;
  final int rate;

  bool get rents => rate > 0;
  String get offer => !rents
      ? 'Free to borrow'
      : canBorrowWithRental
      ? 'Borrow or rent · ₱$rate/day'
      : 'Rent · ₱$rate/day';
}

const catalog = [
  SampleTool(
    name: 'DeWalt 18V Cordless Drill',
    category: 'Power tools',
    owner: 'Marco Cruz',
    description: 'Cordless drill and driver kit with two batteries, a charger, and bits for home repairs.',
    image: 'assets/equipment/drill.jpg',
    rate: 150,
  ),
  SampleTool(
    name: 'Stihl Grass Cutter',
    category: 'Garden equipment',
    owner: 'Ernesto Tan',
    description: 'Grass cutter with shoulder harness for yard maintenance.',
    image: 'assets/equipment/cutter.jpg',
    rate: 300,
  ),
  SampleTool(
    name: 'Aluminum Extension Ladder',
    category: 'Ladders',
    owner: 'Barangay 10 Tool Hub',
    description: 'A 12-foot extension ladder for reaching higher work areas.',
    image: 'assets/equipment/ladder.jpg',
  ),
  SampleTool(
    name: 'Steel Wheelbarrow',
    category: 'Garden equipment',
    owner: 'Aling Precy',
    description: 'A steel wheelbarrow for moving soil and garden supplies.',
    image: 'assets/equipment/wheelbarrow.jpg',
  ),
];
