class SampleTool {
  const SampleTool({
    required this.name,
    required this.owner,
    required this.description,
    required this.image,
    this.rate = 0,
  });

  final String name;
  final String owner;
  final String description;
  final String image;
  final int rate;

  bool get rents => rate > 0;
  String get offer => rents ? 'Rent · ₱$rate/day' : 'Free to borrow';
}

const catalog = [
  SampleTool(
    name: 'DeWalt 18V Cordless Drill',
    owner: 'Marco Cruz',
    description: 'Cordless drill and driver kit with two batteries, a charger, and bits for home repairs.',
    image: 'assets/equipment/drill.jpg',
    rate: 150,
  ),
  SampleTool(
    name: 'Stihl Grass Cutter',
    owner: 'Ernesto Tan',
    description: 'Grass cutter with shoulder harness for yard maintenance.',
    image: 'assets/equipment/cutter.jpg',
    rate: 300,
  ),
  SampleTool(
    name: 'Aluminum Extension Ladder',
    owner: 'Barangay 10 Tool Hub',
    description: 'A 12-foot extension ladder for reaching higher work areas.',
    image: 'assets/equipment/ladder.jpg',
  ),
  SampleTool(
    name: 'Steel Wheelbarrow',
    owner: 'Aling Precy',
    description: 'A steel wheelbarrow for moving soil and garden supplies.',
    image: 'assets/equipment/wheelbarrow.jpg',
  ),
];
