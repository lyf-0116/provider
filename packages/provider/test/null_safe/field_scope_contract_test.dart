import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class FieldStore extends ChangeNotifier {
  FieldStore({this.layerCount = 4}) : values = List<int>.filled(layerCount, 0);

  final int layerCount;
  final List<int> values;
  String selectedCode = 'A';

  void incrementValue(int index) {
    values[index] += 1;
    notifyListeners();
  }

  void changeSelectedCode(String value) {
    selectedCode = value;
    notifyListeners();
  }

  void notifyWithoutFieldChange() {
    notifyListeners();
  }
}

class FieldLayer extends StatelessWidget {
  const FieldLayer({
    super.key,
    required this.index,
    required this.buildCounts,
    required this.child,
  });

  final int index;
  final Map<int, int> buildCounts;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    context.select<FieldStore, int>((store) => store.values[index]);
    buildCounts[index] = (buildCounts[index] ?? 0) + 1;
    return child;
  }
}

Widget buildLayerChain(
  int depth,
  Map<int, int> buildCounts, {
  Widget leaf = const SizedBox.shrink(),
}) {
  var child = leaf;
  for (var index = depth - 1; index >= 0; index -= 1) {
    child = FieldLayer(
      index: index,
      buildCounts: buildCounts,
      child: child,
    );
  }
  return child;
}

class SelectorBuilderCounter {
  int calls = 0;
}

class EqualSelectorProbe extends StatelessWidget {
  const EqualSelectorProbe({super.key, required this.counter});

  final SelectorBuilderCounter counter;

  @override
  Widget build(BuildContext context) {
    return Selector<FieldStore, String>(
      selector: (_, store) => store.selectedCode,
      builder: (context, value, child) {
        counter.calls += 1;
        return Text(
          'selected:$value',
          textDirection: TextDirection.ltr,
        );
      },
    );
  }
}

class AsyncBatchStore extends ChangeNotifier {
  String? firstValue;
  String? secondValue;

  void completeFirst() {
    firstValue = 'store-a';
    notifyListeners();
  }

  void completeSecond() {
    secondValue = 'store-b';
    notifyListeners();
  }
}

class AsyncFieldView extends StatelessWidget {
  const AsyncFieldView({super.key, required this.field});

  final String field;

  @override
  Widget build(BuildContext context) {
    final value = context.select<AsyncBatchStore, String?>(
      (store) => field == 'first' ? store.firstValue : store.secondValue,
    );
    return Text(
      value ?? 'empty:$field',
      textDirection: TextDirection.ltr,
    );
  }
}

class FutureValueView extends StatelessWidget {
  const FutureValueView({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<String?>(
      builder: (context, value, child) => Text(
        'future:${value ?? 'null'}',
        textDirection: TextDirection.ltr,
      ),
    );
  }
}

class LifecycleTracker {
  int batchCreations = 0;
  int batchDisposals = 0;
  int entryCreations = 0;
  int entryDisposals = 0;
  int liveEntries = 0;
  final List<LazyEntry> entries = [];

  LazyBatch createBatch() {
    batchCreations += 1;
    return LazyBatch(this);
  }

  void disposeBatch(LazyBatch batch) {
    batch.disposeEntries();
    batchDisposals += 1;
  }

  LazyEntry createEntry(int index) {
    final entry = LazyEntry(index, this);
    entries.add(entry);
    entryCreations += 1;
    liveEntries += 1;
    return entry;
  }

  void disposeEntry(LazyEntry entry) {
    entry.disposed = true;
    entryDisposals += 1;
    liveEntries -= 1;
  }
}

class LazyEntry {
  LazyEntry(this.index, this.tracker);

  final int index;
  final LifecycleTracker tracker;
  bool disposed = false;

  void dispose() {
    tracker.disposeEntry(this);
  }
}

class LazyBatch {
  LazyBatch(this.tracker);

  final LifecycleTracker tracker;
  final List<LazyEntry?> entries = List<LazyEntry?>.filled(8, null);
  bool disposed = false;

  LazyEntry entry(int index) {
    final existing = entries[index];
    if (existing != null) {
      return existing;
    }
    final created = tracker.createEntry(index);
    entries[index] = created;
    return created;
  }

  void disposeEntries() {
    if (disposed) {
      return;
    }
    disposed = true;
    for (final entry in entries) {
      entry?.dispose();
    }
  }
}

class LazyEntryView extends StatelessWidget {
  const LazyEntryView({super.key, required this.index});

  final int index;

  @override
  Widget build(BuildContext context) {
    final entry = context.select<LazyBatch, LazyEntry>(
      (batch) => batch.entry(index),
    );
    return Text(
      'lazy-entry-${entry.index}',
      textDirection: TextDirection.ltr,
    );
  }
}

class LazyBatchPage extends StatelessWidget {
  const LazyBatchPage({super.key, required this.tracker});

  final LifecycleTracker tracker;

  @override
  Widget build(BuildContext context) {
    return Provider<LazyBatch>(
      lazy: true,
      create: (_) => tracker.createBatch(),
      dispose: (context, batch) => tracker.disposeBatch(batch),
      child: const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          LazyEntryView(index: 0),
          LazyEntryView(index: 1),
          LazyEntryView(index: 2),
          LazyEntryView(index: 3),
          LazyEntryView(index: 4),
          LazyEntryView(index: 5),
          LazyEntryView(index: 6),
          LazyEntryView(index: 7),
        ],
      ),
    );
  }
}

class HomeRouteText extends StatelessWidget {
  const HomeRouteText({super.key});

  @override
  Widget build(BuildContext context) {
    return const Text('home', textDirection: TextDirection.ltr);
  }
}

void main() {
  testWidgets('four nested layers rebuild only for their selected field',
      (tester) async {
    final store = FieldStore();
    addTearDown(store.dispose);
    final buildCounts = <int, int>{};

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: store,
        child: buildLayerChain(4, buildCounts),
      ),
    );

    expect(buildCounts, <int, int>{0: 1, 1: 1, 2: 1, 3: 1});

    store.incrementValue(0);
    await tester.pump();
    expect(buildCounts, <int, int>{0: 2, 1: 1, 2: 1, 3: 1});

    store.incrementValue(1);
    await tester.pump();
    expect(buildCounts, <int, int>{0: 2, 1: 2, 2: 1, 3: 1});

    store.incrementValue(2);
    await tester.pump();
    expect(buildCounts, <int, int>{0: 2, 1: 2, 2: 2, 3: 1});

    store.incrementValue(3);
    await tester.pump();
    expect(buildCounts, <int, int>{0: 2, 1: 2, 2: 2, 3: 2});

    store.notifyWithoutFieldChange();
    await tester.pump();
    expect(buildCounts, <int, int>{0: 2, 1: 2, 2: 2, 3: 2});
    expect(buildCounts.values.fold<int>(0, sumCounts), 8);
  });

  testWidgets('rebuild count follows changed subscribers across depth',
      (tester) async {
    for (final depth in const [4, 16, 64]) {
      final store = FieldStore(layerCount: depth);
      addTearDown(store.dispose);
      final buildCounts = <int, int>{};

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: store,
          child: buildLayerChain(depth, buildCounts),
        ),
      );

      final changedIndex = depth ~/ 2;
      for (var update = 0; update < 3; update += 1) {
        store.incrementValue(changedIndex);
        await tester.pump();
      }

      expect(buildCounts[changedIndex], 4, reason: 'depth=$depth');
      for (var index = 0; index < depth; index += 1) {
        if (index == changedIndex) {
          continue;
        }
        expect(buildCounts[index], 1,
            reason: 'depth=$depth layer=$index rebuilt for another field');
      }
    }
  });

  testWidgets('ten field changes produce ten additional layer builds',
      (tester) async {
    const depth = 16;
    final store = FieldStore(layerCount: depth);
    addTearDown(store.dispose);
    final buildCounts = <int, int>{};

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: store,
        child: buildLayerChain(depth, buildCounts),
      ),
    );

    for (var index = 0; index < 10; index += 1) {
      store.incrementValue(index);
      await tester.pump();
    }

    for (var index = 0; index < 10; index += 1) {
      expect(buildCounts[index], 2);
    }
    for (var index = 10; index < depth; index += 1) {
      expect(buildCounts[index], 1);
    }
    final additionalBuilds = buildCounts.values.fold<int>(0, sumCounts) - depth;
    expect(additionalBuilds, 10);
  });

  testWidgets('Selector keeps its builder cached when selected value is equal',
      (tester) async {
    final store = FieldStore();
    addTearDown(store.dispose);
    final counter = SelectorBuilderCounter();

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: ChangeNotifierProvider.value(
          value: store,
          child: EqualSelectorProbe(counter: counter),
        ),
      ),
    );

    expect(find.text('selected:A'), findsOneWidget);
    expect(counter.calls, 1);

    store.notifyWithoutFieldChange();
    await tester.pump();
    expect(find.text('selected:A'), findsOneWidget);
    expect(counter.calls, 1);

    store.changeSelectedCode('B');
    await tester.pump();
    expect(find.text('selected:B'), findsOneWidget);
    expect(counter.calls, 2);

    store.changeSelectedCode('B');
    await tester.pump();
    expect(find.text('selected:B'), findsOneWidget);
    expect(counter.calls, 2);
  });

  testWidgets(
      'async batch values appear after completion without a second trigger',
      (tester) async {
    final batch = AsyncBatchStore();
    addTearDown(batch.dispose);

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: ChangeNotifierProvider.value(
          value: batch,
          child: const Column(
            children: [
              AsyncFieldView(field: 'first'),
              AsyncFieldView(field: 'second'),
            ],
          ),
        ),
      ),
    );

    expect(find.text('empty:first'), findsOneWidget);
    expect(find.text('empty:second'), findsOneWidget);

    batch.completeFirst();
    await tester.pump();
    await tester.pump();

    expect(find.text('store-a'), findsOneWidget);
    expect(find.text('empty:second'), findsOneWidget);

    batch.completeSecond();
    await tester.pump();
    await tester.pump();

    expect(find.text('store-b'), findsOneWidget);
    expect(find.text('empty:first'), findsNothing);
    expect(find.text('empty:second'), findsNothing);
  });

  testWidgets('FutureProvider exposes completion on the first notification',
      (tester) async {
    final completion = Completer<String?>();

    await tester.pumpWidget(
      FutureProvider<String?>.value(
        initialData: null,
        value: completion.future,
        child: const FutureValueView(),
      ),
    );

    expect(find.text('future:null'), findsOneWidget);

    completion.complete('ready');
    await Future<void>.microtask(tester.pump);

    expect(find.text('future:ready'), findsOneWidget);

    await tester.pump();
    expect(find.text('future:ready'), findsOneWidget);
  });

  testWidgets('fifty page entries keep one lazy batch per page and release all',
      (tester) async {
    final tracker = LifecycleTracker();
    final navigatorKey = GlobalKey<NavigatorState>();

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Navigator(
          key: navigatorKey,
          onGenerateRoute: (settings) => PageRouteBuilder<void>(
            settings: settings,
            transitionDuration: Duration.zero,
            reverseTransitionDuration: Duration.zero,
            pageBuilder: (context, animation, secondaryAnimation) =>
                const HomeRouteText(),
          ),
        ),
      ),
    );

    expect(find.text('home'), findsOneWidget);

    for (var cycle = 1; cycle <= 50; cycle += 1) {
      navigatorKey.currentState!.push<void>(
        PageRouteBuilder<void>(
          transitionDuration: Duration.zero,
          reverseTransitionDuration: Duration.zero,
          pageBuilder: (context, animation, secondaryAnimation) =>
              LazyBatchPage(tracker: tracker),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(LazyBatchPage), findsOneWidget);
      expect(find.text('lazy-entry-0'), findsOneWidget);
      expect(tracker.batchCreations, cycle);
      expect(tracker.batchDisposals, cycle - 1);
      expect(tracker.entryCreations, cycle * 8);
      expect(tracker.entryDisposals, (cycle - 1) * 8);
      expect(tracker.liveEntries, 8);

      navigatorKey.currentState!.pop<void>();
      await tester.pumpAndSettle();

      expect(find.byType(LazyBatchPage), findsNothing);
      expect(tracker.batchDisposals, cycle);
      expect(tracker.entryDisposals, cycle * 8);
      expect(tracker.liveEntries, 0);
    }

    expect(navigatorKey.currentState!.canPop(), isFalse);
    expect(find.text('home'), findsOneWidget);
    expect(tracker.batchCreations, 50);
    expect(tracker.batchDisposals, 50);
    expect(tracker.entryCreations, 400);
    expect(tracker.entryDisposals, 400);
    expect(tracker.entries.every((entry) => entry.disposed), isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}

int sumCounts(int total, int count) => total + count;
