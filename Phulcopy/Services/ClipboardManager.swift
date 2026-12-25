/*
 ClipboardManager.swift
 Phulcopy

 Created by Samiur Prapon on 31/5/25.
*/

import Observation
import SwiftUI
import os

@Observable
final class ClipboardManager {
  var clipboardItems: [ClipboardItem] = []
  var favoriteItems: [ClipboardItem] = []
  /// Bumped after on-disk orphan images are swept so storage readouts refresh.
  private(set) var storageRevision: Int = 0

  @ObservationIgnored @AppStorage(AppConstants.UserDefaultsKeys.rememberClippings) private var rememberClippings: Int =
    AppConstants.Clipboard.defaultStorageLimit
  @ObservationIgnored @AppStorage(AppConstants.UserDefaultsKeys.privateMode) private var privateMode: Bool = false
  @ObservationIgnored @AppStorage(AppConstants.UserDefaultsKeys.maxStorageMB) private var maxStorageMB: Int =
    AppConstants.Storage.defaultMaxStorageMB

  private let pasteboardMonitor: PasteboardMonitor
  private let pasteboardWriter: PasteboardWriter
  private let thumbnailStore: ThumbnailStore
  @ObservationIgnored private var storageMeter: StorageMeter
  @ObservationIgnored private var waitingForLoad = false
  @ObservationIgnored private var loading = false

  /// Lets saves that changed no image references skip the folder listing.
  @ObservationIgnored private var lastSweptFiles: Set<String>?
  /// Bumped on every image file write so deleted-before-debounce or immediately-evicted
  /// files still trigger a sweep even when `referenced` equals `lastSweptFiles`.
  @ObservationIgnored private var imageRevision: UInt64 = 0
  @ObservationIgnored private var sweptRevision: UInt64 = 0
  /// Files being written in the background, by item id. Sweeps must keep them, though no
  /// item names them yet.
  @ObservationIgnored private var pendingImageFiles: [UUID: ImageWrite] = [:]

  private nonisolated final class ImageWrite: Sendable {
    let fileName: String
    let succeeded = OSAllocatedUnfairLock(initialState: false)

    init(_ fileName: String) {
      self.fileName = fileName
    }
  }

  @ObservationIgnored private var persistTask: Task<Void, Never>?

  /// Serial so an older background save can never land after a newer one.
  @ObservationIgnored private static let persistQueue = DispatchQueue(
    label: "io.prapon.Phulcopy.persist", qos: .utility)

  /// `nil` keeps history in memory only for this session.
  @ObservationIgnored private var store: ClipboardHistoryStore?
  @ObservationIgnored private let imageStore: ClipboardImageStore?

  /// Off for the session when saved history could not be read: its images
  /// would look like orphans.
  @ObservationIgnored private var canSweepImages = true

  /// `isInert` (unit-test host) neither reads nor writes stored data and
  /// never polls the pasteboard.
  init(
    store: ClipboardHistoryStore? = .standard(),
    imageStore: ClipboardImageStore? = .standard(),
    pasteboard: NSPasteboard = .general,
    isInert: Bool = false,
    deferLoading: Bool = false
  ) {
    let resolvedImageStore = isInert ? nil : imageStore
    self.store = isInert ? nil : store
    self.imageStore = resolvedImageStore
    self.pasteboardMonitor = PasteboardMonitor(pasteboard: pasteboard)
    self.pasteboardWriter = PasteboardWriter(pasteboard: pasteboard)
    self.thumbnailStore = ThumbnailStore(
      imageStore: resolvedImageStore,
      fileThumbnailDirectory: isInert ? nil : ThumbnailStore.defaultFileThumbnailDirectory()
    )
    self.storageMeter = StorageMeter(imageStore: resolvedImageStore)
    guard !isInert else { return }
    waitingForLoad = deferLoading
    if !deferLoading {
      install(LoadedHistory(store: store, imageStore: imageStore, capBytes: storageCapBytes))
    }
  }

  /// AppDelegate waits for the snapshot before enabling the menu or the shortcut.
  func startLoading() async {
    guard waitingForLoad, !loading else { return }
    loading = true
    let snapshot = await LoadedHistory.read(store: store, imageStore: imageStore, capBytes: storageCapBytes)
    waitingForLoad = false
    loading = false
    install(snapshot)
  }

  private func beginMonitoring() {
    pasteboardMonitor.start(
      isPrivateMode: { [weak self] in self?.privateMode ?? true },
      onChange: { [weak self] in self?.capture(from: $0) }
    )
  }

  func stopMonitoring() {
    pasteboardMonitor.stop()
  }

  func pollNow() {
    pasteboardMonitor.poll()
  }

  // MARK: - Capture & Dedup

  private static let digestQueue = DispatchQueue(label: "io.prapon.Phulcopy.digest", qos: .userInitiated)
  /// Main-thread deliveries in pasteboard order. The first unready image holds back later copies.
  @ObservationIgnored private var captures: [(ClipboardManager) -> Bool] = []

  private func drainCaptures() {
    while let first = captures.first, first(self) {
      captures.removeFirst()
    }
  }

  private func capture(from pasteboard: NSPasteboard) {
    guard !privateMode else { return }
    switch PasteboardReader.read(from: pasteboard) {
    case .files(let paths):
      let urls = PasteboardReader.fileURLs(from: pasteboard)
      let preview = PasteboardReader.previewImageData(from: pasteboard)
      captures.append { manager in
        manager.addClipboardFiles(paths: paths, urls: urls, previewData: preview)
        return true
      }
    case .pendingImage(let data, let fallback):
      guard Int64(data.count) <= storageCapBytes else { return }
      let now = Date()
      let result = OSAllocatedUnfairLock(initialState: (ready: false, item: Optional<ClipboardItem>.none))
      captures.append { manager in
        let state = result.withLock { $0 }
        guard state.ready else { return false }
        if let item = state.item {
          manager.addClipboardImage(item)
        } else if let fallback, !fallback.isEmpty {
          manager.addClipboardItem(content: fallback)
        }
        return true
      }
      Self.digestQueue.async { [weak self] in
        let size = PasteboardReader.pixelSize(of: data)
        var item: ClipboardItem?
        if size.width > 0, size.height > 0 {
          let caption = ClipboardItem.imageCaption(width: size.width, height: size.height)
          item = ClipboardItem(content: caption, timestamp: now, imageData: data)
        }
        result.withLock { [item] in $0 = (true, item) }
        DispatchQueue.main.async { self?.drainCaptures() }
      }
      return
    case .image(let image):
      let data = image.data
      let caption = ClipboardItem.imageCaption(width: image.width, height: image.height)
      let now = Date()
      let item = ClipboardItem(content: caption, timestamp: now, imageData: data)
      captures.append { manager in
        manager.addClipboardImage(item)
        return true
      }
    case .text(let text):
      captures.append { manager in
        manager.addClipboardItem(content: text)
        return true
      }
    case nil: return
    }
    drainCaptures()
  }

  private func addClipboardImage(_ newItem: ClipboardItem) {
    guard let data = newItem.imageData, Int64(data.count) <= storageCapBytes else { return }
    guard let id = insert(newItem) else { return }
    if id == newItem.id {
      writeImageFile(for: id, data: data)
      // Decode now, so the thumbnail is ready when the popover opens.
      thumbnailStore.requestThumbnail(for: newItem)
    } else if clipboardItems.first?.imageFileName != nil {
      // Verify only the matching file. Keep the fresh bytes available even if the file was deleted.
      writeImageFile(for: id, data: data)
    }
  }

  /// Writes off the main thread. The item keeps its bytes inline until the file exists, so
  /// pasting or saving it before then still works.
  private func writeImageFile(for id: UUID, data: Data) {
    guard let imageStore, let first = clipboardItems.first, first.id == id else { return }
    let existing = first.imageFileName
    if existing != nil {
      clipboardItems[0].imageData = data
      clipboardItems[0].imageFileName = nil
      if let index = favoriteItems.firstIndex(where: { $0.id == id }) {
        favoriteItems[index].imageData = data
        favoriteItems[index].imageFileName = nil
      }
    }
    // A migrated record can contain an arbitrary path. Only repair app-generated names in place.
    let reusable = existing.flatMap { name in
      name.hasSuffix(".png") && UUID(uuidString: String(name.dropLast(4))) != nil ? name : nil
    }
    let fileName = reusable ?? ClipboardImageStore.newFileName()
    let job = ImageWrite(fileName)
    pendingImageFiles[id] = job
    Self.persistQueue.async { [weak self] in
      let written =
        (reusable != nil && imageStore.contentsEqual(fileName: fileName, data))
        || imageStore.write(data, fileName: fileName) != nil
      job.succeeded.withLock { $0 = written }
      DispatchQueue.main.async {
        self?.finishImageWrite(for: id, job: job)
      }
    }
  }

  private func finishImageWrite(for id: UUID, job: ImageWrite) {
    // A flush can consume this job before its callback, even if the same id is copied again.
    guard pendingImageFiles[id] === job else { return }
    pendingImageFiles[id] = nil
    storageMeter.invalidate(id)
    guard job.succeeded.withLock({ $0 }) else {
      enforceStorageLimit()
      persistItems()
      return
    }
    let fileName = job.fileName
    // If the item is already gone, this makes the next save sweep its file.
    imageRevision &+= 1
    if let index = clipboardItems.firstIndex(where: { $0.id == id }) {
      clipboardItems[index].imageFileName = fileName
      clipboardItems[index].imageData = nil
    }
    if let index = favoriteItems.firstIndex(where: { $0.id == id }) {
      favoriteItems[index].imageFileName = fileName
      favoriteItems[index].imageData = nil
    }
    enforceStorageLimit()
    persistItems()
  }

  /// Waits for image files still being written, so a final save names them instead of
  /// storing the bytes inline.
  private func finishPendingImageWrites() {
    guard !pendingImageFiles.isEmpty else { return }
    Self.persistQueue.sync {}
    for (id, job) in pendingImageFiles {
      finishImageWrite(for: id, job: job)
    }
  }

  private func addClipboardFiles(paths: [String], urls: [URL] = [], previewData: Data? = nil) {
    guard !paths.isEmpty else { return }

    let newItem = ClipboardItem(
      content: paths.joined(separator: "\n"),
      timestamp: Date(),
      filePaths: paths
    )
    // Also for files that were already saved: their contents can have changed.
    if insert(newItem) != nil, !urls.isEmpty {
      thumbnailStore.cacheFileThumbnails(urls: urls, previewData: previewData)
    }
  }

  private func addClipboardItem(content: String) {
    insert(ClipboardItem(content: content, timestamp: Date()))
  }

  /// Returns a check for items with the same text, files or image as `item`.
  private func sameValue(as item: ClipboardItem) -> (ClipboardItem) -> Bool {
    if item.isImageItem {
      guard let digest = item.imageDigest else { return { _ in false } }
      return { $0.imageDigest == digest }
    }
    // An image's caption (e.g. "Image 3024 x 1964") must not count as a copy of that text.
    return { !$0.isImageItem && $0.filePaths == item.filePaths && $0.content == item.content }
  }

  /// Puts the copy on top. A value already in history keeps its id and star and moves up,
  /// so history holds each value once. Returns the id it is saved under, or `nil` if it
  /// was rejected.
  ///
  /// Does nothing in Private Mode. `PasteboardMonitor` has already marked the copy
  /// as seen, so it isn't captured later either.
  @discardableResult
  private func insert(_ newItem: ClipboardItem) -> UUID? {
    guard !privateMode else { return nil }
    let isSame = sameValue(as: newItem)
    // Older lists can contain multiple copies even when the first row matches.
    let repeats = clipboardItems.filter(isSame)
    if repeats.count == 1, let first = repeats.first, first.id == clipboardItems.first?.id {
      return first.id
    }
    let repeatIds = Set(repeats.map(\.id))
    var item = newItem
    if let original = repeats.first(where: \.isFavorite) ?? repeats.first {
      item.id = original.id
      item.isFavorite = original.isFavorite
      item.isGeneratedPassword = original.isGeneratedPassword
      item.imageData = original.imageData
      item.imageFileName = original.imageFileName
    }
    var favorites = favoriteItems.filter { $0.id == item.id || !repeatIds.contains($0.id) }
    if !item.isImageItem, item.filePaths == nil, !repeats.isEmpty {
      let sensitive =
        repeats.contains { $0.isGeneratedPassword ?? $0.isFavorite }
        || favoriteItems.contains { repeatIds.contains($0.id) && $0.isGeneratedPassword != false }
      if sensitive {
        item.isGeneratedPassword = true
        if let index = favorites.firstIndex(where: { $0.id == item.id }) {
          favorites[index].isGeneratedPassword = true
        }
      }
    }

    // Apply both limits to a candidate list so a rejected copy cannot displace old rows.
    let limit = max(AppConstants.Clipboard.minStorageLimit, rememberClippings)
    let candidate = [item] + clipboardItems.filter { !repeatIds.contains($0.id) }.prefix(limit - 1)
    let evicted = storageMeter.itemsToEvict(history: candidate, favorites: favorites, capBytes: storageCapBytes)
    guard !evicted.contains(item.id) else { return nil }
    clipboardItems = evicted.isEmpty ? candidate : candidate.filter { !evicted.contains($0.id) }
    if favorites != favoriteItems { favoriteItems = favorites }

    persistItems()
    return item.id
  }

  @discardableResult
  private func trimClipboardItems() -> Bool {
    let limit = max(AppConstants.Clipboard.minStorageLimit, rememberClippings)
    guard clipboardItems.count > limit else { return false }
    clipboardItems = Array(clipboardItems.prefix(limit))
    return true
  }

  /// Call after `rememberClippings` changes so excess items are removed immediately.
  func applyHistoryLimit() {
    if trimClipboardItems() {
      flushPersist()
    }
  }

  // MARK: - Image payload access

  func imageDataPayload(for item: ClipboardItem) -> Data? {
    item.imageData ?? item.imageFileName.flatMap { imageStore?.read(fileName: $0) }
  }

  /// See `ThumbnailStore.image(for:)`.
  func image(for item: ClipboardItem) -> NSImage? {
    thumbnailStore.image(for: item)
  }

  func fileIcon(for path: String) -> NSImage {
    thumbnailStore.fileIcon(for: path)
  }

  /// See `ThumbnailStore.fileThumbnail(for:)`.
  func fileThumbnail(for path: String) -> NSImage? {
    thumbnailStore.fileThumbnail(for: path)
  }

  // MARK: - Copying & Favorites

  @discardableResult
  func copyToClipboard(_ item: ClipboardItem) -> Bool {
    if item.isImageItem {
      guard let data = imageDataPayload(for: item) else { return false }
      return pasteboardMonitor.markSeen(pasteboardWriter.writeImage(data))
    } else if let filePaths = item.filePaths {
      return pasteboardMonitor.markSeen(pasteboardWriter.writeFiles(paths: filePaths))
    } else if item.isGeneratedPassword ?? item.isFavorite {
      return pasteboardMonitor.markSeen(pasteboardWriter.writeConcealedText(item.content))
    } else {
      return pasteboardMonitor.markSeen(pasteboardWriter.writeText(item.content))
    }
  }

  /// Saves the password to Favorites only, never to history, and marks the copy
  /// concealed so other clipboard managers ignore it. Works in Private Mode too,
  /// because copying a generated password is an explicit user action.
  func copyGeneratedPassword(_ content: String) {
    let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }

    pasteboardMonitor.markSeen(pasteboardWriter.writeConcealedText(trimmed))

    if let index = favoriteItems.firstIndex(where: {
      !$0.isImageItem && $0.filePaths == nil && $0.content == trimmed
    }) {
      guard favoriteItems[index].isGeneratedPassword != true else { return }
      favoriteItems[index].isGeneratedPassword = true
      let id = favoriteItems[index].id
      if let historyIndex = clipboardItems.firstIndex(where: { $0.id == id }) {
        clipboardItems[historyIndex].isGeneratedPassword = true
      }
      persistItems()
      return
    }
    var item = ClipboardItem(content: trimmed, timestamp: Date(), isFavorite: true)
    item.isGeneratedPassword = true
    favoriteItems.insert(item, at: 0)
    persistItems()
  }

  /// Copies a 2FA code without recording it, here or in other clipboard managers.
  func copyOneTimeCode(_ code: String) {
    pasteboardMonitor.markSeen(pasteboardWriter.writeConcealedText(code))
  }

  func toggleFavorite(_ item: ClipboardItem) {
    var didUnfavorite = false
    if let index = clipboardItems.firstIndex(where: { $0.id == item.id }) {
      clipboardItems[index].isFavorite.toggle()

      if clipboardItems[index].isFavorite {
        if clipboardItems[index].isGeneratedPassword == nil {
          clipboardItems[index].isGeneratedPassword = false
        }
        replaceSameFavorites(with: index)
        favoriteItems.insert(clipboardItems[index], at: 0)
      } else {
        favoriteItems.removeAll { $0.id == item.id }
        didUnfavorite = true
      }
    } else if let index = favoriteItems.firstIndex(where: { $0.id == item.id }) {
      favoriteItems[index].isFavorite.toggle()
      if !favoriteItems[index].isFavorite {
        favoriteItems.remove(at: index)
        didUnfavorite = true
      }
    }

    if didUnfavorite {
      enforceStorageLimit()
    }
    persistItems()
  }

  /// Removes favorites with the same value as the history item at `index`, which is about
  /// to be added. For example, one starred before the history was cleared.
  private func replaceSameFavorites(with index: Int) {
    let same = favoriteItems.filter(sameValue(as: clipboardItems[index]))
    guard !same.isEmpty else { return }
    let sameIds = Set(same.map(\.id))
    favoriteItems.removeAll { sameIds.contains($0.id) }
    for other in clipboardItems.indices where other != index && sameIds.contains(clipboardItems[other].id) {
      clipboardItems[other].isFavorite = false
    }
    // Keep a password concealed. `nil` is a legacy favorite, which counts as sensitive.
    if same.contains(where: { $0.isGeneratedPassword != false }) {
      clipboardItems[index].isGeneratedPassword = true
    }
  }

  func clearClipboard() {
    captures.removeAll()
    clipboardItems.removeAll()
    persistItems()
  }

  // MARK: - Persistence

  /// Debounced, so a burst of changes becomes one save. Every change to the lists
  /// must end here or in `persistItemsNow()`.
  private func persistItems() {
    persistTask?.cancel()
    persistTask = Task { [weak self] in
      try? await Task.sleep(for: .seconds(1))
      guard !Task.isCancelled else { return }
      self?.persistDebounced()
    }
  }

  private func persistDebounced() {
    thumbnailStore.dropUnused(keeping: clipboardItems + favoriteItems)
    guard let job = makePersistJob() else { return }
    Self.persistQueue.async { [weak self] in
      let swept = autoreleasepool(invoking: job.work)
      guard swept else { return }
      DispatchQueue.main.async {
        self?.didCompleteImageSweep(referenced: job.referenced, generation: job.generation)
      }
    }
  }

  private struct PersistJob {
    let referenced: Set<String>?
    let generation: UInt64
    let work: @Sendable () -> Bool
  }

  /// Snapshots the current state into a save that can run on any thread. The
  /// sweep is skipped unless both lists were written, since the old file
  /// would still reference the images.
  private func makePersistJob() -> PersistJob? {
    guard !waitingForLoad, let store else { return nil }
    let items = clipboardItems
    let favorites = favoriteItems
    let cutoff = Date()
    let sweep = pendingSweepReferences()
    let generation = imageRevision
    let imageStore = self.imageStore
    return PersistJob(referenced: sweep, generation: generation) {
      let savedItems = store.save(items, as: .clipboard)
      let savedFavorites = store.save(favorites, as: .favorites)
      guard let sweep, savedItems, savedFavorites, let imageStore else { return false }
      imageStore.sweep(keepingReferenced: sweep, writtenBefore: cutoff)
      return true
    }
  }

  /// Saves synchronously, after any queued saves. For launch and termination,
  /// which can't wait for the debounce.
  private func persistItemsNow() {
    guard let job = makePersistJob() else { return }
    let swept = Self.persistQueue.sync(execute: job.work)
    if swept {
      didCompleteImageSweep(referenced: job.referenced, generation: job.generation)
    }
  }

  /// Call from `applicationWillTerminate`, or the last changes can be lost.
  func flushPersist() {
    if !captures.isEmpty {
      Self.digestQueue.sync {}
      drainCaptures()
    }
    finishPendingImageWrites()
    persistTask?.cancel()
    persistTask = nil
    persistItemsNow()
  }

  /// Returns the image files still in use when a sweep is due, or `nil` when nothing
  /// changed since the last completed sweep. State is updated only after the sweep succeeds.
  private func pendingSweepReferences() -> Set<String>? {
    guard canSweepImages else { return nil }
    var referenced = Set(pendingImageFiles.values.map(\.fileName))
    for item in clipboardItems + favoriteItems {
      if let fileName = item.imageFileName {
        referenced.insert(fileName)
      }
    }
    guard referenced != lastSweptFiles || imageRevision != sweptRevision else {
      return nil
    }
    return referenced
  }

  private func didCompleteImageSweep(referenced: Set<String>?, generation: UInt64) {
    if let referenced {
      lastSweptFiles = referenced
      sweptRevision = max(sweptRevision, generation)
    }
    storageRevision &+= 1
  }

  // MARK: - Storage limit

  private var storageCapBytes: Int64 { Int64(maxStorageMB) * 1_000_000 }

  func storageBreakdownForDisplay() async -> StorageBreakdown {
    let job = storageMeter.breakdownJob(history: clipboardItems, favorites: favoriteItems)
    return await Task.detached(priority: .utility, operation: job).value
  }

  func storageBreakdown() -> StorageBreakdown {
    storageMeter.breakdown(history: clipboardItems, favorites: favoriteItems)
  }

  /// Call after the storage cap changes. Sweeps evicted images immediately so the
  /// Settings storage breakdown doesn't read stale pre-sweep disk usage.
  func applyStorageLimit() {
    if enforceStorageLimit() {
      flushPersist()
    }
  }

  /// Evicts the oldest items until usage fits the cap, but never favorites, so
  /// usage can stay above it. Returns whether anything was evicted; the caller
  /// must then persist.
  @discardableResult
  private func enforceStorageLimit() -> Bool {
    let evictIds = storageMeter.itemsToEvict(
      history: clipboardItems,
      favorites: favoriteItems,
      capBytes: storageCapBytes
    )
    guard !evictIds.isEmpty else { return false }

    clipboardItems.removeAll { evictIds.contains($0.id) }
    return true
  }

  // MARK: - Startup

  private nonisolated struct LoadedHistory {
    var store: ClipboardHistoryStore?
    let imageStore: ClipboardImageStore?
    let meter: StorageMeter
    var clipboardItems: [ClipboardItem] = []
    var favoriteItems: [ClipboardItem] = []
    var canSweepImages = true
    var imageRevision: UInt64 = 0
    var needsSave = false

    @concurrent static func read(
      store: ClipboardHistoryStore?, imageStore: ClipboardImageStore?, capBytes: Int64
    ) async -> sending LoadedHistory {
      LoadedHistory(store: store, imageStore: imageStore, capBytes: capBytes)
    }

    init(store: ClipboardHistoryStore?, imageStore: ClipboardImageStore?, capBytes: Int64) {
      self.store = store
      self.imageStore = imageStore
      meter = StorageMeter(imageStore: imageStore)
      guard let store else { return }
      clipboardItems = loadList(.clipboard, from: store)
      favoriteItems = loadList(.favorites, from: store)
      if store.hasQuarantinedLists { canSweepImages = false }
      if self.store != nil { migrateInlineImagesToDisk() }
      indexLegacyImages()

      // Handles a cap lowered while the app was not running.
      let evicted = meter.itemsToEvict(history: clipboardItems, favorites: favoriteItems, capBytes: capBytes)
      if !evicted.isEmpty {
        clipboardItems.removeAll { evicted.contains($0.id) }
        needsSave = true
      }
    }

    /// If the saved data is unreadable, turns off the image sweep for this session,
    /// and saving too when a save would destroy that data.
    private mutating func loadList(_ list: ClipboardHistoryStore.List, from store: ClipboardHistoryStore)
      -> [ClipboardItem]
    {
      switch store.load(list) {
      case .loaded(let items):
        return items
      case .missing:
        return []
      case .unreadable:
        canSweepImages = false
        return []
      case .blocked:
        canSweepImages = false
        self.store = nil
        return []
      }
    }

    private mutating func indexLegacyImages() {
      let imageStore = self.imageStore
      var changed = false
      var digests: [String: Data] = [:]
      func index(_ items: inout [ClipboardItem]) {
        for i in items.indices where items[i].isImageItem && items[i].imageDigest == nil {
          if let data = items[i].imageData {
            items[i].imageDigest = ClipboardItem.digest(data)
          } else if let name = items[i].imageFileName,
            let digest = digests[name] ?? imageStore?.read(fileName: name).map(ClipboardItem.digest)
          {
            digests[name] = digest
            items[i].imageDigest = digest
          } else {
            continue
          }
          changed = true
        }
      }
      index(&clipboardItems)
      index(&favoriteItems)
      if changed { needsSave = true }
    }

    /// Moves images that older versions saved inline into `ClipboardImageStore`.
    /// Failed writes stay inline and are retried on the next launch.
    private mutating func migrateInlineImagesToDisk() {
      guard let imageStore else { return }
      var files: [UUID: String] = [:]

      // A favorite can also appear in history. Both rows must share one file.
      func migrate(_ items: inout [ClipboardItem]) {
        for index in items.indices {
          guard let data = items[index].imageData else { continue }
          let id = items[index].id
          guard let file = files[id] ?? imageStore.write(data) else { continue }
          files[id] = file
          items[index].imageFileName = file
          items[index].imageData = nil
        }
      }

      migrate(&clipboardItems)
      migrate(&favoriteItems)
      imageRevision &+= UInt64(files.count)
      if !files.isEmpty { needsSave = true }
    }
  }

  private func install(_ snapshot: LoadedHistory) {
    store = snapshot.store
    clipboardItems = snapshot.clipboardItems
    favoriteItems = snapshot.favoriteItems
    storageMeter = snapshot.meter
    canSweepImages = snapshot.canSweepImages
    imageRevision = snapshot.imageRevision
    if snapshot.needsSave { persistDebounced() }
    beginMonitoring()

    // Have the first rows' thumbnails ready before the popover opens.
    for item in clipboardItems.prefix(AppConstants.Clipboard.loadChunkSize) {
      if item.isImageItem {
        thumbnailStore.requestThumbnail(for: item)
      } else if let path = item.filePaths?.first {
        thumbnailStore.requestFileThumbnail(for: path)
      }
    }
  }

  func deleteItem(_ item: ClipboardItem) {
    clipboardItems.removeAll { $0.id == item.id }
    favoriteItems.removeAll { $0.id == item.id }

    persistItems()
  }
}
