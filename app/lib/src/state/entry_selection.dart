/// Which entries are selected, the way desktop file managers do it.
library;

import 'dart:collection';
import 'dart:math' as math;

import 'package:meta/meta.dart';

/// What a dragged box does to the selection that was there before it.
enum BoxMode {
  /// Exactly what the box touches.
  replace,

  /// What the box touches, on top of the earlier selection (Shift).
  add,

  /// What the box touches changes sides (Ctrl, or Command on a Mac).
  toggle,
}

/// A selection over the ids of the rows on screen. Immutable: every method
/// returns the next selection.
///
/// An id is any string that is unique in the view: a name in a flat folder, the
/// full path in the tree and in search results. This class never looks inside
/// one. Methods that need to know what lies between two rows take `order`, all
/// ids in display order.
///
/// Three things are tracked separately, because the keyboard needs them:
/// [selected]; [focus], the row the keyboard is on; and [anchor], the fixed end
/// of a Shift range. Focus and anchor may sit on a row that is not selected.
///
/// **A selection can be deleted, so it must never hold rows the user cannot
/// see.** Call [retain] with the new ids whenever the rows change: a refresh, a
/// filter, a search.
@immutable
class EntrySelection {
  EntrySelection({
    Iterable<String> selected = const [],
    this.anchor,
    this.focus,
  }) : selected = UnmodifiableSetView(selected.toSet());

  /// Takes over a set nobody else will change, without copying it: a box drag
  /// makes a new selection for every pointer move.
  EntrySelection._(Set<String> selected, {this.anchor, this.focus})
    : selected = selected is UnmodifiableSetView<String>
          ? selected
          : UnmodifiableSetView(selected);

  /// Only [id], with the keyboard on it.
  EntrySelection.only(String id) : this(selected: [id], anchor: id, focus: id);

  static final EntrySelection empty = EntrySelection();

  final Set<String> selected;
  final String? anchor;
  final String? focus;

  bool contains(String id) => selected.contains(id);
  bool get isEmpty => selected.isEmpty;
  bool get isNotEmpty => selected.isNotEmpty;
  int get length => selected.length;

  /// A click on [id].
  ///
  /// - Plain: only [id].
  /// - [toggle] (Ctrl, or Command on a Mac): [id] changes sides and becomes the
  ///   anchor.
  /// - [extend] (Shift): everything from the anchor to [id], instead of what
  ///   was selected. The anchor stays, so the next one can shrink the range.
  /// - Both: that range on top of what was selected.
  ///
  /// If the list changed under the click and [id] is no longer in [order],
  /// nothing changes.
  EntrySelection click(
    List<String> order,
    String id, {
    bool toggle = false,
    bool extend = false,
  }) {
    if (extend) return _extendTo(order, id, add: toggle);
    if (!order.contains(id)) return this;
    return toggle ? _toggle(id) : EntrySelection.only(id);
  }

  EntrySelection _toggle(String id) {
    final next = selected.toSet();
    if (!next.remove(id)) next.add(id);
    return EntrySelection._(next, anchor: id, focus: id);
  }

  /// A keyboard move onto [id]. The same as [click], except that [keep] (Ctrl)
  /// alone moves only the focus, so rows can be picked with [toggleFocused].
  EntrySelection moveTo(
    List<String> order,
    String id, {
    bool keep = false,
    bool extend = false,
  }) {
    if (extend) return _extendTo(order, id, add: keep);
    if (!order.contains(id)) return this;
    if (keep) {
      return EntrySelection._(selected, anchor: anchor, focus: id);
    }
    return EntrySelection.only(id);
  }

  EntrySelection _extendTo(List<String> order, String id, {required bool add}) {
    final to = order.indexOf(id);
    if (to < 0) return this;
    var from = _indexIn(order, anchor);
    if (from < 0) from = _indexIn(order, focus);
    if (from < 0) from = to;
    return EntrySelection._(
      {
        if (add) ...selected,
        ...order.getRange(math.min(from, to), math.max(from, to) + 1),
      },
      anchor: order[from],
      focus: id,
    );
  }

  static int _indexIn(List<String> order, String? id) =>
      id == null ? -1 : order.indexOf(id);

  /// A right click or menu key on [id]: a selection that holds it is kept, so
  /// the menu acts on all of it. Otherwise only [id] is selected.
  EntrySelection forMenu(String id) => contains(id)
      ? EntrySelection._(selected, anchor: anchor, focus: id)
      : EntrySelection.only(id);

  /// Space: selects the focused row and never deselects it.
  EntrySelection selectFocused() {
    final id = focus;
    if (id == null || contains(id)) return this;
    return EntrySelection._({...selected, id}, anchor: id, focus: id);
  }

  /// Ctrl+Space: the focused row changes sides.
  EntrySelection toggleFocused() {
    final id = focus;
    return id == null ? this : _toggle(id);
  }

  /// Selects everything in [order]. The keyboard stays where it was.
  EntrySelection selectAll(List<String> order) {
    final all = order.toSet();
    final first = order.isEmpty ? null : order.first;
    return EntrySelection._(
      all,
      anchor: all.contains(anchor) ? anchor : first,
      focus: all.contains(focus) ? focus : first,
    );
  }

  /// Nothing selected; the keyboard stays where it was.
  EntrySelection clear() => EntrySelection(anchor: anchor, focus: focus);

  /// The selection while a box is being dragged, where `this` is the selection
  /// from when the drag began and [touched] the rows under the box, in display
  /// order.
  ///
  /// Call it on that first selection for every pointer move, not on the last
  /// result: that is what lets rows go again when the box shrinks. If the rows
  /// change during the drag, [retain] that first selection too, or rows that
  /// are gone come back. The keyboard moves to the first touched row if its own
  /// row is no longer selected.
  EntrySelection box(
    Iterable<String> touched, {
    BoxMode mode = BoxMode.replace,
  }) {
    final hits = touched.toSet();
    final next = switch (mode) {
      BoxMode.replace => hits,
      BoxMode.add => selected.union(hits),
      BoxMode.toggle => selected.difference(
        hits,
      )..addAll(hits.difference(selected)),
    };
    String? firstHit;
    for (final id in hits) {
      if (next.contains(id)) {
        firstHit = id;
        break;
      }
    }
    return EntrySelection._(
      next,
      anchor: next.contains(anchor) ? anchor : firstHit ?? anchor,
      focus: next.contains(focus) ? focus : firstHit ?? focus,
    );
  }

  /// This selection after the rows changed to [order]: whatever is gone is
  /// dropped, and nothing new is ever selected.
  ///
  /// With [previous], the order from before the change, a focused row that is
  /// gone hands the focus to its nearest neighbour ([neighborOf]), so the arrow
  /// keys go on from the same place. Without it the focus is lost.
  EntrySelection retain(List<String> order, {List<String>? previous}) {
    final ids = order.toSet();
    final oldFocus = focus;
    return EntrySelection._(
      selected.where(ids.contains).toSet(),
      anchor: ids.contains(anchor) ? anchor : null,
      focus: ids.contains(oldFocus)
          ? oldFocus
          : previous == null || oldFocus == null
          ? null
          : neighborOf(previous, {oldFocus}, ids),
    );
  }

  /// The row to go to when the rows in [gone] leave [previous]: the next one
  /// that is still among [remaining], else the one before. Null when none of
  /// them is left. After a delete this is the row to select.
  static String? neighborOf(
    List<String> previous,
    Set<String> gone,
    Set<String> remaining,
  ) {
    final last = previous.lastIndexWhere(gone.contains);
    if (last < 0) return null;
    bool stays(String id) => remaining.contains(id) && !gone.contains(id);
    for (var i = last + 1; i < previous.length; i++) {
      if (stays(previous[i])) return previous[i];
    }
    for (var i = last - 1; i >= 0; i--) {
      if (stays(previous[i])) return previous[i];
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EntrySelection &&
          other.anchor == anchor &&
          other.focus == focus &&
          other.selected.length == selected.length &&
          other.selected.containsAll(selected);

  @override
  int get hashCode =>
      Object.hash(anchor, focus, Object.hashAllUnordered(selected));

  @override
  String toString() =>
      'EntrySelection($selected, anchor: $anchor, focus: $focus)';
}
