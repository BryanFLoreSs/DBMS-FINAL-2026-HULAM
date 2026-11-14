import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import 'sample_catalog.dart';
import 'resident_listings.dart';

const forest = Color(0xff235338);
const _sage = Color(0xffe1ebdc);
const _amber = Color(0xff7c4507);

enum _Stage {
  pending('Pending'),
  declined('Declined'),
  approved('Awaiting pickup'),
  released('Released'),
  returned('Returned');

  const _Stage(this.label);
  final String label;
}

enum _Page { explore, details, request, requests, owner }

class _Booking {
  _Booking(this.tool, this.dates, {this.requester = 'Ana Santos'});
  final String requester;
  final SampleTool tool;
  final DateTimeRange dates;
  _Stage stage = _Stage.pending;
  DateTime? releasedAt;
  DateTime? returnedAt;
}

class ResidentPreview extends StatefulWidget {
  const ResidentPreview({super.key});

  @override
  State<ResidentPreview> createState() => _ResidentPreviewState();
}

class _ResidentPreviewState extends State<ResidentPreview> {
  _Page _page = _Page.explore;
  SampleTool _tool = catalog.first;
  DateTimeRange? _dates;
  DateTimeRange? _availabilityFilter;
  _Booking? _booking;
  final _incoming = <int, List<_Booking>>{};
  (int, int)? _reviewingRequest;
  String _query = '';
  bool? _rentFilter;
  String? _categoryFilter;
  final _listings = <ResidentListing>[];
  final _search = TextEditingController();
  final _scroll = ScrollController();
  late final _today = DateUtils.dateOnly(DateTime.now());
  late final _blocked = _day(4);

  DateTime _day(int offset) =>
      DateTime(_today.year, _today.month, _today.day + offset);

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _open(_Page page) {
    setState(() => _page = page);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  String _date(DateTime date) =>
      MaterialLocalizations.of(context).formatMediumDate(date);

  String _range(DateTimeRange range) =>
      '${_date(range.start)} – ${_date(range.end)}';

  int _days(DateTimeRange range) {
    final start = range.start;
    final end = range.end;
    return DateTime.utc(
          end.year,
          end.month,
          end.day,
        ).difference(DateTime.utc(start.year, start.month, start.day)).inDays +
        1;
  }

  bool _overlaps(DateTimeRange first, DateTimeRange second) =>
      !first.end.isBefore(second.start) && !first.start.isAfter(second.end);

  bool _reservesDates(_Booking booking) =>
      booking.stage == _Stage.approved || booking.stage == _Stage.released;

  List<DateTimeRange> _reservedFor(SampleTool tool) {
    if (tool.owned && tool.listingIndex != null) {
      return [
        for (final booking
            in _incoming[tool.listingIndex] ?? const <_Booking>[])
          if (_reservesDates(booking)) booking.dates,
      ];
    }
    final booking = _booking;
    return [
      if (booking != null &&
          identical(booking.tool, tool) &&
          _reservesDates(booking))
        booking.dates,
    ];
  }

  List<DateTimeRange> _blockedFor(SampleTool tool) => [
    if (tool == catalog.first) DateTimeRange(start: _blocked, end: _blocked),
    ...tool.blockedDates,
  ];

  String? _conflict(SampleTool tool, DateTimeRange dates) {
    for (final range in _blockedFor(tool)) {
      if (_overlaps(range, dates)) {
        return 'Owner blocked ${_range(range)}. Choose other dates.';
      }
    }
    return null;
  }

  Future<void> _chooseDates({bool forExplore = false}) async {
    final result = await showDateRangePicker(
      context: context,
      firstDate: _today,
      lastDate: _day(90),
      builder: (context, child) {
        final theme = Theme.of(context);
        return Theme(
          data: theme.copyWith(
            datePickerTheme: theme.datePickerTheme.copyWith(
              rangePickerHeaderHeadlineStyle: theme.textTheme.titleMedium,
            ),
          ),
          child: child!,
        );
      },
      initialDateRange: forExplore ? _availabilityFilter : _dates,
    );
    if (!mounted || result == null) return;
    setState(() {
      if (forExplore) {
        _availabilityFilter = result;
      } else {
        _dates = result;
      }
    });
  }

  bool get _active =>
      _booking != null &&
      _booking!.stage != _Stage.declined &&
      _booking!.stage != _Stage.returned;

  @override
  Widget build(BuildContext context) {
    final title = switch (_page) {
      _Page.explore => 'Explore',
      _Page.details => 'Equipment details',
      _Page.request => 'Request dates',
      _Page.requests => 'My requests',
      _Page.owner => 'Owner workspace',
    };
    final isDetail = _page == _Page.details || _page == _Page.request;
    return Scaffold(
      extendBody: true,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        scrolledUnderElevation: 0,
        flexibleSpace: const _Glass(child: SizedBox.expand()),
        leading: isDetail
            ? BackButton(
                onPressed: () => _open(
                  _page == _Page.request ? _Page.details : _Page.explore,
                ),
              )
            : const Icon(Icons.handyman_outlined, color: forest),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
        actions: const [
          Padding(
            padding: EdgeInsets.only(right: 16),
            child: Center(child: Text('HULAM')),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) => ListView(
          controller: _scroll,
          padding: EdgeInsets.fromLTRB(
            constraints.maxWidth > 720 ? (constraints.maxWidth - 680) / 2 : 16,
            MediaQuery.paddingOf(context).top + kToolbarHeight + 16,
            constraints.maxWidth > 720 ? (constraints.maxWidth - 680) / 2 : 16,
            126 + MediaQuery.viewPaddingOf(context).bottom,
          ),
          children: switch (_page) {
            _Page.explore => _explore(),
            _Page.details => _details(),
            _Page.request => _request(),
            _Page.requests => _tracking(owner: false),
            _Page.owner => [
              _Panel(
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.inventory_2_outlined),
                  title: const Text('My listings'),
                  subtitle: const Text('Add or edit equipment you own'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ResidentListings(listings: _listings),
                      ),
                    );
                    if (mounted) setState(() {});
                  },
                ),
              ),
              ..._incomingControls(),
              ..._tracking(owner: true),
            ],
          },
        ),
      ),
      bottomNavigationBar: _Glass(
        child: SafeArea(
          top: false,
          child: isDetail
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: _page == _Page.details
                      ? FilledButton(
                          onPressed: _active || _tool.owned
                              ? null
                              : () => _open(_Page.request),
                          child: Text(
                            _tool.owned
                                ? 'This is your listing'
                                : _active
                                ? 'Request in progress'
                                : 'Request dates',
                          ),
                        )
                      : FilledButton(
                          onPressed:
                              _dates == null ||
                                  _active ||
                                  _conflict(_tool, _dates!) != null
                              ? null
                              : () {
                                  _booking = _Booking(_tool, _dates!);
                                  _open(_Page.requests);
                                },
                          child: const Text('Submit request'),
                        ),
                )
              : NavigationBar(
                  backgroundColor: Colors.transparent,
                  surfaceTintColor: Colors.transparent,
                  selectedIndex: switch (_page) {
                    _Page.requests => 1,
                    _Page.owner => 2,
                    _ => 0,
                  },
                  onDestinationSelected: (index) => _open(
                    [_Page.explore, _Page.requests, _Page.owner][index],
                  ),
                  destinations: const [
                    NavigationDestination(
                      icon: Icon(Icons.search),
                      label: 'Explore',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.event_note_outlined),
                      label: 'My requests',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.inventory_2_outlined),
                      label: 'Owner',
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  List<Widget> _explore() {
    final tools = [
      ...catalog,
      for (final (index, listing) in _listings.indexed)
        _listedTool(listing, listingIndex: index),
    ];
    final categories = tools.map((tool) => tool.category).toSet().toList()
      ..sort();
    final query = _query.trim().toLowerCase();
    final dates = _availabilityFilter;
    final results = tools.where((tool) {
      return (tool.name.toLowerCase().contains(query) ||
              tool.description.toLowerCase().contains(query)) &&
          (_categoryFilter == null || tool.category == _categoryFilter) &&
          (dates == null ||
              (_conflict(tool, dates) == null &&
                  !_reservedFor(tool)
                      .any((range) => _overlaps(range, dates)))) &&
          (_rentFilter == null || (_rentFilter! ? tool.rents : tool.canBorrow));
    });
    return [
      const _Heading('Tools near you', 'Barangay 10 · Malaybalay City'),
      TextField(
        controller: _search,
        decoration: const InputDecoration(
          hintText: 'Search equipment',
          prefixIcon: Icon(Icons.search),
        ),
        onChanged: (value) => setState(() => _query = value),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Wrap(
          spacing: 8,
          children: [
            for (final (label, value) in [
              ('All', null),
              ('Borrow', false),
              ('Rent', true),
            ])
              ChoiceChip(
                label: Text(label),
                selected: _rentFilter == value,
                onSelected: (_) => setState(() => _rentFilter = value),
              ),
          ],
        ),
      ),
      DropdownButtonFormField<String>(
        initialValue: _categoryFilter ?? '',
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Category'),
        items: [
          const DropdownMenuItem(value: '', child: Text('All categories')),
          for (final category in categories)
            DropdownMenuItem(value: category, child: Text(category)),
        ],
        onChanged: (value) => setState(() {
          _categoryFilter = value == '' ? null : value;
        }),
      ),
      const SizedBox(height: 16),
      Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          OutlinedButton.icon(
            onPressed: () => _chooseDates(forExplore: true),
            icon: const Icon(Icons.calendar_month_outlined),
            label: Text(dates == null ? 'Filter by dates' : _range(dates)),
          ),
          if (dates != null)
            IconButton(
              tooltip: 'Clear date filter',
              onPressed: () => setState(() => _availabilityFilter = null),
              icon: const Icon(Icons.close),
            ),
        ],
      ),
      const SizedBox(height: 12),
      if (results.isEmpty)
        const _Panel(child: Text('No tools match your search or filters.')),
      for (final tool in results)
        _Panel(
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _ToolPhoto(tool),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _Tag(tool.offer),
                    const SizedBox(height: 8),
                    Text(
                      tool.name,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 4),
                    Text('Listed by ${tool.owner}'),
                    const SizedBox(height: 12),
                    FilledButton.tonal(
                      onPressed: () {
                        _tool = tool;
                        _dates = _availabilityFilter;
                        _open(_Page.details);
                      },
                      child: const Text('View equipment'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
    ];
  }

  List<Widget> _details() => [
    _Panel(padding: EdgeInsets.zero, child: _ToolPhoto(_tool)),
    _Heading(_tool.name, 'Listed by ${_tool.owner}'),
    _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Tag(_tool.offer),
          const SizedBox(height: 12),
          Text(_tool.description),
        ],
      ),
    ),
    _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _Heading('Availability', 'Check the pickup and return dates.'),
          for (final range in _blockedFor(_tool))
            Text('Owner blocked ${_range(range)}.'),
          for (final range in _reservedFor(_tool))
            Text('Reserved ${_range(range)}.'),
          if (_dates != null) Text(_range(_dates!)),
          if ((_dates == null ? null : _conflict(_tool, _dates!))
              case final String message)
            Text(message, style: const TextStyle(color: _amber)),
          TextButton.icon(
            onPressed: _chooseDates,
            icon: const Icon(Icons.calendar_month_outlined),
            label: const Text('Check dates'),
          ),
        ],
      ),
    ),
  ];

  List<Widget> _request() {
    final dates = _dates;
    final error = dates == null ? null : _conflict(_tool, dates);
    return [
      _Heading('Review your request', _tool.name),
      _Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              dates == null ? 'Choose pickup and return dates' : _range(dates),
            ),
            if (error != null)
              Text(error, style: const TextStyle(color: _amber)),
            TextButton.icon(
              onPressed: _chooseDates,
              icon: const Icon(Icons.calendar_month_outlined),
              label: Text(dates == null ? 'Select dates' : 'Change dates'),
            ),
          ],
        ),
      ),
      _Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Tag(_tool.offer),
            if (_tool.rents && dates != null && error == null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  '₱${_tool.rate * _days(dates)} total · ${_days(dates)} day(s)',
                ),
              ),
            const SizedBox(height: 12),
            const Text(
              'The owner must approve your request to reserve the dates. Arrange pickup, return, and any payment directly with the owner.',
            ),
          ],
        ),
      ),
    ];
  }

  SampleTool _listedTool(ResidentListing listing, {int? listingIndex}) =>
      SampleTool(
        listingIndex: listingIndex,
        name: listing.name,
        description: listing.description,
        category: listing.category,
        image: listing.photoAsset,
        owner: 'Ana Santos',
        rate: listing.dailyRate ?? 0,
        owned: true,
        canBorrowWithRental: listing.offer == ListingOffer.both,
        blockedDates: listing.blockedDates,
      );

  List<Widget> _incomingControls() => [
    if (_listings.isNotEmpty)
      _Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Incoming requests for your listings'),
            for (final (index, listing) in _listings.indexed)
              ExpansionTile(
                title: Text(listing.name),
                children: [
                  for (final (requestIndex, requester) in [
                    'Marco Cruz',
                    'Ernesto Tan',
                  ].indexed)
                    ListTile(
                      title: Text(requester),
                      subtitle: Text(
                        _incoming[index]?[requestIndex].stage.label ??
                            'Pending · Sample request',
                      ),
                      selected: _reviewingRequest == (index, requestIndex),
                      onTap: () => setState(() {
                        _incoming.putIfAbsent(
                          index,
                          () => [
                            _Booking(
                              _listedTool(listing),
                              DateTimeRange(start: _day(4), end: _day(5)),
                              requester: 'Marco Cruz',
                            ),
                            _Booking(
                              _listedTool(listing),
                              DateTimeRange(start: _day(5), end: _day(6)),
                              requester: 'Ernesto Tan',
                            ),
                          ],
                        );
                        _reviewingRequest = (index, requestIndex);
                      }),
                    ),
                ],
              ),
            if (_reviewingRequest != null && _booking != null)
              TextButton(
                onPressed: () => setState(() => _reviewingRequest = null),
                child: const Text('Review the catalog demo request'),
              ),
          ],
        ),
      ),
  ];

  String? _reservationConflict(int listingIndex, _Booking booking) {
    for (final other in _incoming[listingIndex]!) {
      if (identical(other, booking) ||
          (other.stage != _Stage.approved && other.stage != _Stage.released)) {
        continue;
      }
      if (!other.dates.end.isBefore(booking.dates.start) &&
          !other.dates.start.isAfter(booking.dates.end)) {
        return 'Already reserved for ${_range(other.dates)}.';
      }
    }
    return null;
  }

  List<Widget> _tracking({required bool owner}) {
    final selection = owner ? _reviewingRequest : null;
    final listingIndex = selection?.$1;
    final booking = selection == null
        ? _booking
        : _incoming[selection.$1]![selection.$2];
    if (booking == null) {
      return [
        _Heading(
          owner ? 'Incoming requests' : 'My requests',
          owner ? 'Owner view · Preview' : 'Ana Santos · Preview',
        ),
        _Panel(
          child: Text(
            owner
                ? 'No incoming requests.'
                : 'You haven’t requested any equipment yet.',
          ),
        ),
      ];
    }
    final stage = booking.stage;
    final currentTool = listingIndex == null
        ? booking.tool
        : _listedTool(_listings[listingIndex]);
    final conflict =
        _conflict(currentTool, booking.dates) ??
        (listingIndex == null
            ? null
            : _reservationConflict(listingIndex, booking));
    final due = booking.dates.end;
    return [
      _Heading(
        owner ? 'Incoming request' : 'Request status',
        owner
            ? listingIndex == null
                  ? 'Requested by Ana Santos · Catalog demo'
                  : 'Requested by ${booking.requester} · Sample request'
            : 'Owner · ${booking.tool.owner}',
      ),
      _Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Tag(
              stage.label,
              attention: stage == _Stage.pending || stage == _Stage.declined,
            ),
            const SizedBox(height: 12),
            Text(
              currentTool.name,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(_range(booking.dates)),
            if (stage.index >= _Stage.approved.index)
              Text('Return due ${_date(due)}'),
          ],
        ),
      ),
      _Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _Heading('Booking activity', 'Pickup and return records'),
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.send_outlined),
              title: Text('Request submitted'),
            ),
            if (stage == _Stage.pending)
              const Text('Waiting for the owner to decide.'),
            if (stage == _Stage.declined)
              const Text('The owner declined this request.'),
            if (stage.index >= _Stage.approved.index)
              const ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.check_circle_outline),
                title: Text('Dates approved'),
              ),
            if (booking.releasedAt case final DateTime released)
              Text('Released · ${_timestamp(released)}'),
            if (booking.returnedAt case final DateTime returned)
              Text('Returned · ${_timestamp(returned)}'),
          ],
        ),
      ),
      if (owner && stage == _Stage.pending)
        _Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (conflict != null) Text(conflict),
              FilledButton(
                onPressed: conflict == null
                    ? () => setState(() => booking.stage = _Stage.approved)
                    : null,
                child: const Text('Approve request'),
              ),
              TextButton(
                onPressed: () =>
                    setState(() => booking.stage = _Stage.declined),
                child: const Text('Decline request'),
              ),
            ],
          ),
        ),
      if (owner && (stage == _Stage.approved || stage == _Stage.released))
        _Panel(
          child: FilledButton(
            onPressed: () => setState(() {
              if (stage == _Stage.approved) {
                booking.releasedAt = DateTime.now();
                booking.stage = _Stage.released;
              } else {
                booking.returnedAt = DateTime.now();
                booking.stage = _Stage.returned;
              }
            }),
            child: Text(
              stage == _Stage.approved
                  ? 'Mark as released'
                  : 'Mark as returned',
            ),
          ),
        ),
    ];
  }

  String _timestamp(DateTime time) =>
      '${_date(time)} · ${TimeOfDay.fromDateTime(time).format(context)}';
}

class _Glass extends StatelessWidget {
  const _Glass({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final reduceEffects =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.highContrastOf(context);
    final surface = DecoratedBox(
      decoration: BoxDecoration(
        color: reduceEffects ? _sage : _sage.withValues(alpha: 0.88),
        border: Border.all(color: Colors.white.withValues(alpha: 0.68)),
      ),
      child: child,
    );
    return ClipRect(
      child: reduceEffects
          ? surface
          : BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
              child: surface,
            ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child, this.padding = const EdgeInsets.all(18)});
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      color: Theme.of(context).colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: const BorderSide(color: Color(0xffd3e0ce)),
      ),
      clipBehavior: Clip.antiAlias,
      margin: const EdgeInsets.only(bottom: 14),
      child: Padding(padding: padding, child: child),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.title, this.subtitle);
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: Theme.of(context).textTheme.headlineSmall
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        Text(subtitle),
      ],
    ),
  );
}

class _Tag extends StatelessWidget {
  const _Tag(this.label, {this.attention = false});
  final String label;
  final bool attention;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: attention ? const Color(0xffffecd0) : _sage,
      borderRadius: BorderRadius.circular(30),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Text(
        label,
        style: TextStyle(
          color: attention ? _amber : forest,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}

class _ToolPhoto extends StatelessWidget {
  const _ToolPhoto(this.tool);
  final SampleTool tool;

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: 16 / 9,
    child: switch (tool.image) {
      final String image => Image.asset(
        image,
        fit: BoxFit.cover,
        semanticLabel: tool.name,
      ),
      null => const ColoredBox(
        color: _sage,
        child: Icon(Icons.handyman_outlined, size: 52, color: forest),
      ),
    },
  );
}
