import '../utils/pending_task_done.dart';
import 'dart:async';
import 'dart:io' show Platform;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/task.dart';
import '../models/prayer_record.dart' show getCurrentUserId;
import 'notification_service.dart';
import 'desktop_notification_service.dart';
import 'achievement_service.dart';
import '../utils/desktop_refresh.dart';
import '../utils/firestore_read_log.dart';
import 'guest_task_store.dart';

class TaskService {
  TaskService._() {
    // A claimed task leaves the guest list at once.
    _store.claims.listen((ids) {
      _localTasks.removeWhere((t) => ids.contains(t.id));
      _localTasksController?.add(List.from(_localTasks));
    });
    // A copy cached before the upload may be older than what was sent.
    _store.releases.listen(_taskCache.remove);
  }

  static final TaskService _instance = TaskService._();
  static TaskService get instance => _instance;

  // Lazy: on-device operations must not require Firebase.
  FirebaseFirestore get _firestore => FirebaseFirestore.instance;

  final Map<String, Task> _taskCache = {};
  static const int _pageSize = 20;
  DocumentSnapshot? _lastDocument;
  bool _isInitialized = false;

  // ── Local / guest storage ──────────────────────────────────────────────────
  final GuestTaskStore _store = GuestTaskStore.instance;
  final List<Task> _localTasks = [];
  StreamController<List<Task>>? _localTasksController;
  bool _localTasksLoaded = false;

  bool _isGuest(String userId) => userId == 'guest_user';

  String _generateLocalId() => _firestore.collection('_').doc().id;

  Stream<List<Task>> _getLocalStream({
    TaskPriority? priorityFilter,
    TaskCategory? categoryFilter,
    bool? completedFilter,
    int limit = _pageSize,
  }) {
    if (_localTasksController == null || _localTasksController!.isClosed) {
      _localTasksController = StreamController<List<Task>>.broadcast();
    }
    _initLocalTasks();
    return _localTasksController!.stream.map((tasks) {
      var filtered = tasks;
      if (priorityFilter != null) filtered = filtered.where((t) => t.priority == priorityFilter).toList();
      if (categoryFilter != null) filtered = filtered.where((t) => t.category == categoryFilter).toList();
      if (completedFilter != null) filtered = filtered.where((t) => t.isCompleted == completedFilter).toList();
      return filtered.take(limit).toList();
    });
  }

  Future<void> _initLocalTasks() async {
    if (_localTasksLoaded) {
      _localTasksController?.add(List.from(_localTasks));
      return;
    }
    _localTasksLoaded = true;
    try {
      final tasks = await _store.unassigned();
      _localTasks.clear();
      _localTasks.addAll(tasks);
    } catch (e) {
      _localTasksLoaded = false; // try again next time
      debugPrint('TaskService: Error loading local tasks - $e');
    }
    _localTasksController?.add(List.from(_localTasks));
  }

  /// False if the change is not on disk; the list is then reloaded so it does
  /// not show the change as saved.
  Future<bool> _saveLocalTasks() async {
    try {
      // A list that failed to load must never replace the stored one.
      if (!_localTasksLoaded) throw StateError('Local tasks not loaded');
      await _store.replaceUnassigned(List.of(_localTasks));
      _localTasksController?.add(List.from(_localTasks));
      return true;
    } catch (e) {
      debugPrint('TaskService: Error saving local tasks - $e');
      _localTasks.clear();
      _localTasksLoaded = false;
      await _initLocalTasks();
      return false;
    }
  }

  // ── Claimed guest tasks not uploaded yet ───────────────────────────────────

  /// Tasks [userId] accepted from guest mode that are still only on-device.
  Future<List<LocalTaskEntry>> _pending(String userId) async {
    try {
      return await _store.ownedBy(userId);
    } catch (e) {
      debugPrint('TaskService: Error loading pending tasks - $e');
      return [];
    }
  }

  Future<Task?> _pendingTask(String userId, String taskId) async {
    for (final e in await _pending(userId)) {
      if (e.task.id == taskId && !e.deleted) return e.task;
    }
    return null;
  }

  // ── Initialisation ─────────────────────────────────────────────────────────

  Future<void> initialize() async {
    if (_isInitialized) return;
    _isInitialized = true;
    debugPrint('TaskService: Initialized');
  }

  /// Re-arm reminders for every incomplete, dated task.
  ///
  /// A task reminder is otherwise scheduled only once — at create/edit time.
  /// Aggressive OEMs (EMUI/MIUI/etc.) force-stop the app when it is
  /// backgrounded, which cancels its pending AlarmManager alarms. Prayer
  /// alarms survive that because they are re-armed on every app open; task
  /// reminders were not. Calling this on app start + resume restores them the
  /// same way, so a frozen-then-reopened app keeps firing task reminders.
  ///
  /// Idempotent: scheduleTaskReminder cancels-then-reschedules the same id and
  /// self-skips disabled / already-passed reminders, so this is safe to call
  /// repeatedly. Throttled to once per [_rearmInterval] — reminders are armed
  /// at create/edit time anyway; this pass only repairs OEM force-stop losses,
  /// so running it on every resume would just burn Firestore reads.
  static const Duration _rearmInterval = Duration(hours: 6);

  Future<void> rescheduleAllTaskReminders() async {
    if (!kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux)) {
      return;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final now = DateTime.now().millisecondsSinceEpoch;
      final lastRun = prefs.getInt('task_reminders_rearmed_at') ?? 0;
      final elapsed = now - lastRun;
      // Negative elapsed = clock moved backwards; run and overwrite.
      if (elapsed >= 0 && elapsed < _rearmInterval.inMilliseconds) {
        return;
      }
      final userId = getCurrentUserId();
      final tasks = await _getIncompleteTasks(userId);
      var count = 0;
      for (final task in tasks) {
        if (task.isCompleted || task.dueDate == null) continue;
        await _scheduleReminder(task);
        count++;
      }
      await prefs.setInt('task_reminders_rearmed_at', now);
      debugPrint('TaskService: Re-armed reminders for $count task(s)');
    } catch (e) {
      debugPrint('TaskService: Error re-arming task reminders - $e');
    }
  }

  /// All incomplete tasks, filtered server-side — unlike getTasksOnce, whose
  /// createdAt-descending page of 100 can silently drop OLD incomplete tasks
  /// for users with many tasks.
  /// One-shot read of every incomplete task (no stream, no provider). Used where the list is needed once and a
  /// cold `allTasksProvider` stream may not have emitted yet (widget/notification Done, F60).
  Future<List<Task>> getIncompleteTasks(String userId) => _getIncompleteTasks(userId);

  Future<List<Task>> _getIncompleteTasks(String userId) async {
    if (_isGuest(userId)) {
      await _initLocalTasks();
      return _localTasks.where((t) => !t.isCompleted).toList();
    }
    final snapshot = await _firestore
        .collection('users')
        .doc(userId)
        .collection('tasks')
        .where('isCompleted', isEqualTo: false)
        .limit(500)
        .get();
    return mergePendingTasks(
      snapshot.docs.map((doc) => Task.fromFirestore(doc)).toList(),
      await _pending(userId),
      matches: (t) => !t.isCompleted,
    );
  }

  // ── Streams ────────────────────────────────────────────────────────────────

  Stream<List<Task>> getTasksStream({
    required String userId,
    TaskPriority? priorityFilter,
    TaskCategory? categoryFilter,
    bool? completedFilter,
    int limit = _pageSize,
  }) {
    if (_isGuest(userId)) {
      return _getLocalStream(
        priorityFilter: priorityFilter,
        categoryFilter: categoryFilter,
        completedFilter: completedFilter,
        limit: limit,
      );
    }

    Query query = _firestore
        .collection('users')
        .doc(userId)
        .collection('tasks')
        .orderBy('createdAt', descending: true)
        .limit(limit);

    if (priorityFilter != null) query = query.where('priority', isEqualTo: priorityFilter.value);
    if (categoryFilter != null) query = query.where('category', isEqualTo: categoryFilter.value);
    if (completedFilter != null) query = query.where('isCompleted', isEqualTo: completedFilter);

    // Firestore snapshots() crashes on Windows (plugin sends callbacks on non-platform thread).
    // Self-refreshing poll on desktop: fetch immediately, then re-fetch every few
    // minutes while the window is visible (F47g), so edits made on another device
    // (phone ↔ desktop) appear without a manual refresh. Gaining focus also re-fetches.
    // The stream stays alive and just emits new data — no provider reload / UI flicker.
    Stream<List<Task>> withPending(Stream<List<Task>> remote) =>
        overlayPendingTasks(
          remote,
          changes: _store.changes,
          pending: () => _store.ownedBy(userId),
          wasConfirmed: (id) => _store.wasConfirmed(userId, id),
          matches: (t) =>
              (priorityFilter == null || t.priority == priorityFilter) &&
              (categoryFilter == null || t.category == categoryFilter) &&
              (completedFilter == null || t.isCompleted == completedFilter),
          limit: limit,
        );

    if (!kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux)) {
      List<Task> mapSnapshot(QuerySnapshot snapshot) {
        final tasks = snapshot.docs.map((doc) => Task.fromFirestore(doc)).toList();
        for (final task in tasks) {
          _taskCache[task.id] = task;
        }
        return tasks;
      }

      return withPending(Stream.fromFuture(query.get()).asyncExpand((first) async* {
        yield mapSnapshot(first);
        yield* desktopRefreshTicks()
            .asyncMap((_) => query.get())
            .map(mapSnapshot);
      }));
    }

    final isFullList = priorityFilter == null &&
        categoryFilter == null &&
        completedFilter == null &&
        limit >= statisticsLimit;
    if (!isFullList) {
      return withPending(query.snapshots().map(_cacheTasks));
    }
    return withPending(_watchFullList(userId, query));
  }

  List<Task> _cacheTasks(QuerySnapshot snapshot) {
    final tasks = snapshot.docs.map((doc) => Task.fromFirestore(doc)).toList();
    for (final task in tasks) {
      _taskCache[task.id] = task;
    }
    return tasks;
  }

  /// Watches the newest tasks and notes in [_liveList] while the copy on the
  /// device is the server's.
  Stream<List<Task>> _watchFullList(String userId, Query query) {
    final live = (uid: userId, id: Object());
    void revoke() {
      if (_liveList == live) _liveList = null;
    }

    var first = true;
    late final StreamController<List<Task>> controller;
    StreamSubscription<QuerySnapshot>? sub;
    controller = StreamController(
      // With metadata, because a server answer without changes has no other event.
      onListen: () => sub = query.snapshots(includeMetadataChanges: true).listen(
        (snapshot) {
          try {
            if (first || snapshot.docChanges.isNotEmpty) {
              controller.add(_cacheTasks(snapshot));
              first = false;
            }
            if (snapshot.metadata.isFromCache) {
              revoke();
            } else {
              _liveList = live;
            }
          } catch (e, s) {
            // A task that cannot be read: report it like a failed query.
            revoke();
            controller.addError(e, s);
          }
        },
        onError: (Object e, StackTrace s) {
          revoke();
          controller.addError(e, s);
        },
        onDone: controller.close,
      ),
      onCancel: () {
        revoke();
        return sub?.cancel();
      },
    );
    return controller.stream;
  }

  /// Statistics use the newest tasks only.
  static const int statisticsLimit = 100;

  /// Set while a listener keeps this account's newest tasks current on the
  /// device. Statistics then read the device copy, which costs nothing (F47g).
  ({String uid, Object id})? _liveList;

  Future<List<Task>> getTasksOnce({required String userId, int limit = _pageSize}) async {
    if (_isGuest(userId)) {
      await _initLocalTasks();
      return List.from(_localTasks.take(limit));
    }
    final live = _liveList;
    final onDevice = live?.uid == userId && limit <= statisticsLimit;
    try {
      final snapshot = await _firestore
          .collection('users')
          .doc(userId)
          .collection('tasks')
          .orderBy('createdAt', descending: true)
          .limit(limit)
          .get(GetOptions(
              source: onDevice ? Source.cache : Source.serverAndCache));
      FirestoreReadLog.note('task.getTasksOnce', onDevice ? 0 : snapshot.docs.length);

      final tasks = snapshot.docs.map((doc) => Task.fromFirestore(doc)).toList();
      for (final task in tasks) {
        _taskCache[task.id] = task;
      }
      _lastDocument = snapshot.docs.isEmpty ? null : snapshot.docs.last;
      debugPrint('TaskService: Loaded ${tasks.length} tasks');
      return mergePendingTasks(tasks, await _pending(userId), limit: limit);
    } catch (e) {
      debugPrint('TaskService: Error loading tasks - $e');
      if (onDevice) {
        if (_liveList == live) _liveList = null;
        return getTasksOnce(userId: userId, limit: limit);
      }
      return mergePendingTasks([], await _pending(userId), limit: limit);
    }
  }

  Future<List<Task>> loadMoreTasks({required String userId, int limit = _pageSize}) async {
    if (_isGuest(userId)) return [];
    if (_lastDocument == null) return [];
    try {
      final snapshot = await _firestore
          .collection('users')
          .doc(userId)
          .collection('tasks')
          .orderBy('createdAt', descending: true)
          .startAfterDocument(_lastDocument!)
          .limit(limit)
          .get();

      final tasks = snapshot.docs.map((doc) => Task.fromFirestore(doc)).toList();
      _lastDocument = snapshot.docs.isEmpty ? null : snapshot.docs.last;
      debugPrint('TaskService: Loaded ${tasks.length} more tasks');
      return tasks;
    } catch (e) {
      debugPrint('TaskService: Error loading more tasks - $e');
      return [];
    }
  }

  // ── Add ────────────────────────────────────────────────────────────────────

  Future<Task?> addTask({
    required String userId,
    required String title,
    String? description,
    TaskPriority priority = TaskPriority.medium,
    TaskCategory category = TaskCategory.other,
    DateTime? dueDate,
    List<String>? tags,
    bool hasDueTime = false,
    RecurrenceType recurrenceType = RecurrenceType.none,
    int recurrenceInterval = 1,
    DateTime? recurrenceEndDate,
    String? parentTaskId,
    List<SubTask> subtasks = const [],
    bool focusMode = false,
    int focusDurationMinutes = 25,
    int estimatedMinutes = 0,
  }) async {
    if (_isGuest(userId)) {
      await _initLocalTasks();
      final task = Task(
        id: _generateLocalId(),
        title: title,
        description: description,
        priority: priority,
        category: category,
        dueDate: dueDate,
        createdAt: DateTime.now(),
        tags: tags,
        hasDueTime: hasDueTime,
        recurrenceType: recurrenceType,
        recurrenceInterval: recurrenceInterval,
        recurrenceEndDate: recurrenceEndDate,
        parentTaskId: parentTaskId,
        subtasks: subtasks,
        focusMode: focusMode,
        focusDurationMinutes: focusDurationMinutes,
        estimatedMinutes: estimatedMinutes,
      );
      _localTasks.insert(0, task);
      if (!await _saveLocalTasks()) return null;
      await _scheduleReminder(task);
      debugPrint('TaskService: Added local task ${task.id}');
      _refreshDailySummary(userId);
      return task;
    }

    try {
      final docRef = _firestore.collection('users').doc(userId).collection('tasks').doc();
      final task = Task(
        id: docRef.id,
        title: title,
        description: description,
        priority: priority,
        category: category,
        dueDate: dueDate,
        createdAt: DateTime.now(),
        tags: tags,
        hasDueTime: hasDueTime,
        recurrenceType: recurrenceType,
        recurrenceInterval: recurrenceInterval,
        recurrenceEndDate: recurrenceEndDate,
        parentTaskId: parentTaskId,
        subtasks: subtasks,
        focusMode: focusMode,
        focusDurationMinutes: focusDurationMinutes,
        estimatedMinutes: estimatedMinutes,
      );
      await docRef.set(task.toFirestore());
      _taskCache[task.id] = task;
      await _scheduleReminder(task);
      debugPrint('TaskService: Added task ${task.id}');
      _refreshDailySummary(userId);
      return task;
    } catch (e) {
      debugPrint('TaskService: Error adding task - $e');
      return null;
    }
  }

  // ── Update ─────────────────────────────────────────────────────────────────

  Future<bool> updateTask({
    required String userId,
    required String taskId,
    String? title,
    String? description,
    bool? isCompleted,
    TaskPriority? priority,
    TaskCategory? category,
    DateTime? dueDate,
    List<String>? tags,
    bool? hasDueTime,
    RecurrenceType? recurrenceType,
    int? recurrenceInterval,
    DateTime? recurrenceEndDate,
    List<SubTask>? subtasks,
    bool? isPinned,
    bool? focusMode,
    int? focusDurationMinutes,
    int? estimatedMinutes,
  }) async {
    if (_isGuest(userId)) {
      await _initLocalTasks();
      final idx = _localTasks.indexWhere((t) => t.id == taskId);
      if (idx == -1) return false;
      final current = _localTasks[idx];
      final updated = current.copyWith(
        title: title,
        description: description,
        isCompleted: isCompleted,
        priority: priority,
        category: category,
        dueDate: dueDate,
        tags: tags,
        hasDueTime: hasDueTime,
        completedAt: isCompleted == true
            ? (current.isCompleted ? current.completedAt : DateTime.now())
            : null,
        recurrenceType: recurrenceType,
        recurrenceInterval: recurrenceInterval,
        recurrenceEndDate: recurrenceEndDate,
        subtasks: subtasks,
        isPinned: isPinned,
        focusMode: focusMode,
        focusDurationMinutes: focusDurationMinutes,
        estimatedMinutes: estimatedMinutes,
      );
      _localTasks[idx] = updated;
      if (!await _saveLocalTasks()) return false;
      if (updated.isCompleted) {
        _cancelReminder(taskId);
      } else if (updated.dueDate != null) {
        await _scheduleReminder(updated);
      }
      debugPrint('TaskService: Updated local task $taskId');
      _refreshDailySummary(userId);
      return true;
    }

    try {
      Task apply(Task currentTask) => currentTask.copyWith(
        title: title,
        description: description,
        isCompleted: isCompleted,
        priority: priority,
        category: category,
        dueDate: dueDate,
        tags: tags,
        hasDueTime: hasDueTime,
        completedAt: isCompleted == true
            ? (currentTask.isCompleted ? currentTask.completedAt : DateTime.now())
            : null,
        recurrenceType: recurrenceType,
        recurrenceInterval: recurrenceInterval,
        recurrenceEndDate: recurrenceEndDate,
        subtasks: subtasks,
        isPinned: isPinned,
        focusMode: focusMode,
        focusDurationMinutes: focusDurationMinutes,
        estimatedMinutes: estimatedMinutes,
      );

      // A pending task is changed on-device, on top of its latest local copy;
      // the upload sends that. Otherwise (or if it was uploaded meanwhile) the
      // server copy is updated.
      // Checked first so unreadable guest data cannot block ordinary tasks.
      var updatedTask = await _pendingTask(userId, taskId) == null
          ? null
          : await _store.updateOwned(userId, taskId, apply);
      if (updatedTask == null) {
        var currentTask = _taskCache[taskId];
        if (currentTask == null) {
          final doc = await _firestore
              .collection('users')
              .doc(userId)
              .collection('tasks')
              .doc(taskId)
              .get();
          if (!doc.exists) return false;
          currentTask = Task.fromFirestore(doc);
        }
        updatedTask = apply(currentTask);
        await _firestore
            .collection('users')
            .doc(userId)
            .collection('tasks')
            .doc(taskId)
            .update(updatedTask.toFirestore());
        _taskCache[taskId] = updatedTask;
      }

      if (updatedTask.isCompleted) {
        _cancelReminder(taskId);
      } else if (updatedTask.dueDate != null) {
        await _scheduleReminder(updatedTask);
      }

      debugPrint('TaskService: Updated task $taskId');
      _refreshDailySummary(userId);
      return true;
    } catch (e) {
      debugPrint('TaskService: Error updating task - $e');
      return false;
    }
  }

  // ── Toggle completion ──────────────────────────────────────────────────────

  /// [onlyComplete]: never un-complete (used by the notification Done button and the widget hand-off): a task
  /// that is already completed is left as it is and the call reports success.
  Future<bool> toggleTaskCompletion({required String userId, required String taskId, bool onlyComplete = false}) async {
    try {
      Task? currentTask;

      if (_isGuest(userId)) {
        await _initLocalTasks();
        currentTask = _localTasks.firstWhere((t) => t.id == taskId, orElse: () => throw StateError('not found'));
      } else {
        currentTask = await _pendingTask(userId, taskId) ?? _taskCache[taskId];
        if (currentTask == null) {
          final doc = await _firestore
              .collection('users')
              .doc(userId)
              .collection('tasks')
              .doc(taskId)
              .get();
          if (!doc.exists) return false;
          currentTask = Task.fromFirestore(doc);
        }
      }

      if (onlyComplete && !shouldApplyDone(alreadyCompleted: currentTask.isCompleted)) return true;

      final newStatus = !currentTask.isCompleted;

      if (currentTask.isRecurring) {
        if (newStatus) {
          await _completeRecurringTask(userId: userId, task: currentTask);
          return true;
        } else {
          await _deleteChildTasks(userId: userId, parentTaskId: currentTask.id);
          if (currentTask.parentTaskId != null) {
            await _deleteChildTasks(userId: userId, parentTaskId: currentTask.parentTaskId!);
          }
        }
      }

      final result = await updateTask(userId: userId, taskId: taskId, isCompleted: newStatus);
      if (result && newStatus) {
        AchievementService.instance
            .checkAndAward(userId: userId, event: AchievementEvent.task);
      }
      return result;
    } catch (e) {
      debugPrint('TaskService: Error toggling task - $e');
      return false;
    }
  }

  Future<void> _deleteChildTasks({required String userId, required String parentTaskId}) async {
    if (_isGuest(userId)) {
      _localTasks.removeWhere((t) => t.parentTaskId == parentTaskId && !t.isCompleted);
      await _saveLocalTasks();
      return;
    }
    try {
      for (final e in await _pending(userId)) {
        if (!e.deleted &&
            e.task.parentTaskId == parentTaskId &&
            !e.task.isCompleted) {
          await _store.deleteOwned(userId, e.task.id);
        }
      }
      final snapshot = await _firestore
          .collection('users')
          .doc(userId)
          .collection('tasks')
          .where('parentTaskId', isEqualTo: parentTaskId)
          .where('isCompleted', isEqualTo: false)
          .get();
      for (final doc in snapshot.docs) {
        await doc.reference.delete();
        _taskCache.remove(doc.id);
      }
    } catch (e) {
      debugPrint('TaskService: Error deleting child tasks - $e');
    }
  }

  Future<void> _completeRecurringTask({required String userId, required Task task}) async {
    final saved = await updateTask(userId: userId, taskId: task.id, isCompleted: true);
    if (!saved && _isGuest(userId)) return;
    if (saved) {
      AchievementService.instance
          .checkAndAward(userId: userId, event: AchievementEvent.task);
    }
    final nextDate = task.nextRecurrenceDate;
    if (nextDate == null) return;
    if (task.recurrenceEndDate != null && nextDate.isAfter(task.recurrenceEndDate!)) return;

    if (!_isGuest(userId)) {
      final pendingChild = (await _pending(userId)).any((e) =>
          !e.deleted && !e.task.isCompleted && e.task.parentTaskId == task.id);
      if (pendingChild) return;
      final existingChildren = await _firestore
          .collection('users')
          .doc(userId)
          .collection('tasks')
          .where('parentTaskId', isEqualTo: task.id)
          .where('isCompleted', isEqualTo: false)
          .limit(1)
          .get();
      if (existingChildren.docs.isNotEmpty) return;
    }

    await addTask(
      userId: userId,
      title: task.title,
      description: task.description,
      priority: task.priority,
      category: task.category,
      dueDate: nextDate,
      tags: task.tags,
      hasDueTime: task.hasDueTime,
      recurrenceType: task.recurrenceType,
      recurrenceInterval: task.recurrenceInterval,
      recurrenceEndDate: task.recurrenceEndDate,
      parentTaskId: task.id,
    );
  }

  // ── Delete ─────────────────────────────────────────────────────────────────

  Future<bool> deleteTask({required String userId, required String taskId}) async {
    if (_isGuest(userId)) {
      await _initLocalTasks();
      _localTasks.removeWhere((t) => t.id == taskId);
      if (!await _saveLocalTasks()) return false;
      _cancelReminder(taskId);
      debugPrint('TaskService: Deleted local task $taskId');
      _refreshDailySummary(userId);
      return true;
    }

    try {
      // Pending tasks are removed on-device (a sent copy is deleted by the sync).
      if (await _pendingTask(userId, taskId) == null ||
          !await _store.deleteOwned(userId, taskId)) {
        await _firestore.collection('users').doc(userId).collection('tasks').doc(taskId).delete();
      }
      _taskCache.remove(taskId);
      _cancelReminder(taskId);
      debugPrint('TaskService: Deleted task $taskId');
      _refreshDailySummary(userId);
      return true;
    } catch (e) {
      debugPrint('TaskService: Error deleting task - $e');
      return false;
    }
  }

  // ── Ordering ───────────────────────────────────────────────────────────────

  Future<void> updateTaskOrders({required String userId, required List<Task> tasks}) async {
    if (_isGuest(userId)) {
      await _initLocalTasks();
      for (int i = 0; i < tasks.length; i++) {
        final idx = _localTasks.indexWhere((t) => t.id == tasks[i].id);
        if (idx != -1) _localTasks[idx] = _localTasks[idx].copyWith(manualOrder: i);
      }
      await _saveLocalTasks();
      return;
    }

    try {
      final pendingIds = {
        for (final e in await _pending(userId)) e.task.id,
      };
      WriteBatch? batch;
      for (int i = 0; i < tasks.length; i++) {
        // A batch update on a not-yet-uploaded document would fail the batch,
        // so pending tasks are reordered on-device. One that was uploaded
        // meanwhile is not found there and goes to the server.
        if (pendingIds.contains(tasks[i].id) &&
            await _store.updateOwned(userId, tasks[i].id,
                    (t) => t.copyWith(manualOrder: i)) !=
                null) {
          continue;
        }
        batch ??= _firestore.batch();
        final ref = _firestore
            .collection('users')
            .doc(userId)
            .collection('tasks')
            .doc(tasks[i].id);
        batch.update(ref, {'manualOrder': i});
        _taskCache[tasks[i].id] = tasks[i].copyWith(manualOrder: i);
      }
      await batch?.commit();
      debugPrint('TaskService: Updated order for ${tasks.length} tasks');
    } catch (e) {
      debugPrint('TaskService: Error updating task orders - $e');
    }
  }

  // ── Statistics ─────────────────────────────────────────────────────────────

  /// Counts every guest task, as loaded so far.
  TaskStatistics get guestStatistics => TaskStatistics.fromTasks(_localTasks);

  Future<TaskStatistics> getStatistics({required String userId}) async {
    if (_isGuest(userId)) {
      await _initLocalTasks();
      return guestStatistics;
    }

    try {
      final tasks = await getTasksOnce(userId: userId, limit: statisticsLimit);
      return TaskStatistics.fromTasks(tasks);
    } catch (e) {
      debugPrint('TaskService: Error getting statistics - $e');
      return TaskStatistics.empty();
    }
  }

  // ── Helpers ────────────────────────────────────────────────────────────────

  Future<void> _scheduleReminder(Task task) async {
    if (task.dueDate == null) return;
    final prefs = await SharedPreferences.getInstance();
    final language = prefs.getString('language') ?? 'en';
    if (!kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux)) {
      await DesktopNotificationService.instance.scheduleTaskReminder(
        taskId: task.id,
        title: task.title,
        dueDate: task.dueDate!,
        hasDueTime: task.hasDueTime,
        language: language,
      );
    } else {
      await NotificationService.instance.scheduleTaskReminder(
        taskId: task.id,
        title: task.title,
        dueDate: task.dueDate!,
        hasDueTime: task.hasDueTime,
        language: language,
      );
    }
  }

  void _cancelReminder(String taskId) {
    if (!kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux)) {
      DesktopNotificationService.instance.cancelTaskReminder(taskId);
    } else {
      NotificationService.instance.cancelTaskNotification(taskId);
    }
  }

  Future<void> _refreshDailySummary(String userId) async {
    try {
      final stats = await getStatistics(userId: userId);
      final prefs = await SharedPreferences.getInstance();
      final language = prefs.getString('language') ?? 'en';
      await NotificationService.instance.scheduleDailyTaskSummary(
        todayCount: stats.dueToday,
        overdueCount: stats.overdue,
        language: language,
      );
    } catch (e) {
      debugPrint('TaskService: Error refreshing daily summary - $e');
    }
  }

  void clearCache() {
    _taskCache.clear();
    _lastDocument = null;
  }

  void dispose() {
    clearCache();
    _localTasksController?.close();
    _localTasksController = null;
    _isInitialized = false;
  }

  // ─── Task Streak ──────────────────────────────────────────────────────────

  static const _streakKey = 'task_streak_count';
  static const _streakDateKey = 'task_streak_date';

  Future<void> incrementTaskStreak() async {
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now();
    final today =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final lastDate = prefs.getString(_streakDateKey);

    if (lastDate == today) return; // Already counted today

    final count = prefs.getInt(_streakKey) ?? 0;
    final yesterday = now.subtract(const Duration(days: 1));
    final yesterdayStr =
        '${yesterday.year}-${yesterday.month.toString().padLeft(2, '0')}-${yesterday.day.toString().padLeft(2, '0')}';

    final newCount = (lastDate == yesterdayStr) ? count + 1 : 1;
    await prefs.setInt(_streakKey, newCount);
    await prefs.setString(_streakDateKey, today);
  }
}

class TaskStatistics {
  final int total;
  final int completed;
  final int pending;
  final int overdue;
  final int dueToday;
  final int completionRate;

  const TaskStatistics({
    required this.total,
    required this.completed,
    required this.pending,
    required this.overdue,
    required this.dueToday,
    required this.completionRate,
  });

  factory TaskStatistics.fromTasks(List<Task> tasks) {
    final total = tasks.length;
    final completed = tasks.where((t) => t.isCompleted).length;
    return TaskStatistics(
      total: total,
      completed: completed,
      pending: total - completed,
      overdue: tasks.where((t) => t.isOverdue).length,
      dueToday: tasks.where((t) => t.isDueToday && !t.isCompleted).length,
      completionRate: total > 0 ? (completed / total * 100).round() : 0,
    );
  }

  factory TaskStatistics.empty() => const TaskStatistics(
        total: 0,
        completed: 0,
        pending: 0,
        overdue: 0,
        dueToday: 0,
        completionRate: 0,
      );
}
