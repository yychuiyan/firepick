import FirepickBridge
import FirepickCore
import Foundation
import Security

final class AppPersistence {
  private enum Key {
    static let configurationBaseURL = "configurationBaseURL"
    static let selectedSiteKey = "selectedSiteKey"
    static let contentMode = "contentMode"
    static let playbackPreference = "playbackPreference"
    static let posterSizePreference = "posterSizePreference"
    static let danmakuEnabledByDefault = "danmakuEnabledByDefault"
    static let danmakuOpacity = "danmakuOpacity"
    static let danmakuFontScale = "danmakuFontScale"
    static let danmakuSpeed = "danmakuSpeed"
    static let danmakuAutoMatch = "danmakuAutoMatch"
    static let danmakuCustomAPIBase = "danmakuCustomAPIBase"
    static let danmakuDisplayArea = "danmakuDisplayArea"
    static let watermarkAdProviderKeys = "watermarkAdProviderKeys"
    static let providerPlaybackQuality = "providerPlaybackQuality"
    static let standaloneLiveSources = "standaloneLiveSources"
    static let sourceConnections = "sourceConnections"
    static let currentConnectionURL = "currentConnectionURL"
    static let liveGroupsCacheDigest = "liveGroupsCacheDigest"
    static let searchHistory = "searchHistory"
    static let simulatorBridgeCredentials = "simulatorBridgeCredentials"
    static let videoOutputPreference = "videoOutputPreference"
    static let decodePreference = "decodePreference"
    static let adSkipPreference = "adSkipPreference"
    static let backgroundPlaybackEnabled = "backgroundPlaybackEnabled"
    static let cloudAdSkipEnabled = "cloudAdSkipEnabled"
    static let incognitoModeEnabled = "incognitoModeEnabled"
    static let multiSourceSearchEnabled = "multiSourceSearchEnabled"
    static let bufferPreference = "bufferPreference"
    static let subtitleFontPreference = "subtitleFontPreference"
    static let subtitleColorPreference = "subtitleColorPreference"
    static let subtitleOutlineEnabled = "subtitleOutlineEnabled"
    static let skipMarks = "skipMarks"
    static let connectionLatencies = "connectionLatencies"
    static let playbackFlagSelections = "playbackFlagSelections"
    static let preferredPlaybackProviders = "preferredPlaybackProviders"
    static let favoriteLiveChannelIDs = "favoriteLiveChannelIDs"
    static let lastLiveChannelID = "lastLiveChannelID"
    static let lastLiveChannelName = "lastLiveChannelName"
    static let lastLiveGroupName = "lastLiveGroupName"
    static let lastLiveURLIndex = "lastLiveURLIndex"
    static let lastLiveShelfID = "lastLiveShelfID"
    static let browseScrollAnchors = "browseScrollAnchors"
    static let activeCMSProviders = "activeCMSProviders"
    static let activeCMSProvidersProbedAt = "activeCMSProvidersProbedAt"
    static let activeCMSProvidersAdult = "activeCMSProvidersAdult"
    static let activeCMSProvidersAdultProbedAt = "activeCMSProvidersAdultProbedAt"
    static let activeCMSProviderLatencies = "activeCMSProviderLatencies"
    static let activeCMSProviderLatenciesAdult = "activeCMSProviderLatenciesAdult"
    static let aiEnhancementEnabled = "aiEnhancementEnabled"
    static let simulatorDeepSeekAPIKey = "simulatorDeepSeekAPIKey"
    static let recoveredPosterURLs = "recoveredPosterURLs"
    static let websiteShortcuts = "websiteShortcuts"
    static let websiteShortcutsSeeded = "websiteShortcutsSeeded"
    static let websiteShortcutsDefaultsVersion = "websiteShortcutsDefaultsVersion"
  }

  private let defaults = UserDefaults.standard
  private let fileManager = FileManager.default
  private let directory: URL
  private let configurationURL: URL
  private let liveGroupsCacheURL: URL
  private let browseCategoryCacheURL: URL
  private let aiCacheURL: URL

  /// Disk snapshot of browse category lists (incl. Douban-ordered first screens).
  struct BrowseCategoryCacheFile: Codable, Sendable {
    var siteKey: String
    var savedAt: Date
    var pages: [String: Int]
    var results: [String: MediaResult]
  }

  init() throws {
    let support = try FileManager.default.url(
      for: .applicationSupportDirectory,
      in: .userDomainMask,
      appropriateFor: nil,
      create: true
    )
    directory = support.appending(path: "Firepick", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(
      at: directory,
      withIntermediateDirectories: true
    )
    configurationURL = directory.appending(path: "configuration.json")
    liveGroupsCacheURL = directory.appending(path: "live-groups-cache.json")
    // v2: discard cached CMS data produced by the broken /upload/ host rewrite.
    browseCategoryCacheURL = directory.appending(path: "browse-category-cache-v2.json")
    aiCacheURL = directory.appending(path: "deepseek-title-assist-v1.json")
  }

  var deepSeekCacheURL: URL { aiCacheURL }

  var aiEnhancementEnabled: Bool {
    defaults.bool(forKey: Key.aiEnhancementEnabled)
  }

  func saveAIEnhancementEnabled(_ value: Bool) {
    defaults.set(value, forKey: Key.aiEnhancementEnabled)
  }

  func loadDeepSeekAPIKey() throws -> String? {
    var query = aiBaseQuery
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne
    var result: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    if status == errSecItemNotFound {
      return nil
    }
    if status == errSecMissingEntitlement {
      #if targetEnvironment(simulator)
        return defaults.string(forKey: Key.simulatorDeepSeekAPIKey)
      #endif
    }
    guard status == errSecSuccess, let data = result as? Data,
      let value = String(data: data, encoding: .utf8)
    else {
      NSLog("Firepick DeepSeek Keychain read failed: %d", status)
      throw PersistenceError.keychain(status)
    }
    return value
  }

  func saveDeepSeekAPIKey(_ value: String) throws {
    let data = Data(value.utf8)
    SecItemDelete(aiBaseQuery as CFDictionary)
    var query = aiBaseQuery
    query[kSecValueData as String] = data
    query[kSecAttrAccessible as String] =
      kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    let status = SecItemAdd(query as CFDictionary, nil)
    if status == errSecMissingEntitlement {
      #if targetEnvironment(simulator)
        defaults.set(value, forKey: Key.simulatorDeepSeekAPIKey)
        return
      #endif
    }
    guard status == errSecSuccess else {
      NSLog("Firepick DeepSeek Keychain write failed: %d", status)
      throw PersistenceError.keychain(status)
    }
  }

  func clearDeepSeekAPIKey() {
    SecItemDelete(aiBaseQuery as CFDictionary)
    defaults.removeObject(forKey: Key.simulatorDeepSeekAPIKey)
  }

  func clearDeepSeekCache() {
    try? fileManager.removeItem(at: aiCacheURL)
  }

  func loadRecoveredPosterURLs() -> [String: String] {
    let records = loadRecoveredPosterRecords()
    let cutoff = Date().addingTimeInterval(-30 * 24 * 60 * 60)
    let valid = records.filter { $0.value.savedAt >= cutoff }
    if valid.count != records.count {
      saveRecoveredPosterRecords(valid)
    }
    return valid.mapValues(\.url)
  }

  func saveRecoveredPosterURL(_ value: String, for key: String) {
    var values = loadRecoveredPosterRecords()
    values[key] = RecoveredPosterRecord(url: value, savedAt: Date())
    saveRecoveredPosterRecords(values)
  }

  func removeRecoveredPosterURL(for key: String) {
    var values = loadRecoveredPosterRecords()
    values.removeValue(forKey: key)
    saveRecoveredPosterRecords(values)
  }

  private struct RecoveredPosterRecord: Codable {
    var url: String
    var savedAt: Date
  }

  private func loadRecoveredPosterRecords() -> [String: RecoveredPosterRecord] {
    guard let data = defaults.data(forKey: Key.recoveredPosterURLs),
      let records = try? JSONDecoder().decode(
        [String: RecoveredPosterRecord].self,
        from: data
      )
    else { return [:] }
    return records
  }

  private func saveRecoveredPosterRecords(
    _ records: [String: RecoveredPosterRecord]
  ) {
    guard let data = try? JSONEncoder().encode(records) else { return }
    defaults.set(data, forKey: Key.recoveredPosterURLs)
  }

  var configurationData: Data? {
    try? Data(contentsOf: configurationURL)
  }

  var configurationBaseURL: URL? {
    defaults.string(forKey: Key.configurationBaseURL).flatMap(URL.init(string:))
  }

  var selectedSiteKey: String? {
    defaults.string(forKey: Key.selectedSiteKey)
  }

  var playbackPreference: String? {
    defaults.string(forKey: Key.playbackPreference)
  }

  var posterSizePreference: String? {
    defaults.string(forKey: Key.posterSizePreference)
  }

  var danmakuEnabledByDefault: Bool? {
    guard defaults.object(forKey: Key.danmakuEnabledByDefault) != nil else {
      return nil
    }
    return defaults.bool(forKey: Key.danmakuEnabledByDefault)
  }

  var danmakuOpacity: Double? {
    guard defaults.object(forKey: Key.danmakuOpacity) != nil else {
      return nil
    }
    return defaults.double(forKey: Key.danmakuOpacity)
  }

  var danmakuFontScale: Double? {
    guard defaults.object(forKey: Key.danmakuFontScale) != nil else {
      return nil
    }
    return defaults.double(forKey: Key.danmakuFontScale)
  }

  var danmakuSpeed: Double? {
    guard defaults.object(forKey: Key.danmakuSpeed) != nil else {
      return nil
    }
    return defaults.double(forKey: Key.danmakuSpeed)
  }

  var danmakuAutoMatch: Bool? {
    guard defaults.object(forKey: Key.danmakuAutoMatch) != nil else {
      return nil
    }
    return defaults.bool(forKey: Key.danmakuAutoMatch)
  }

  var danmakuCustomAPIBase: String? {
    defaults.string(forKey: Key.danmakuCustomAPIBase)
  }

  var danmakuDisplayArea: String? {
    defaults.string(forKey: Key.danmakuDisplayArea)
  }

  var watermarkAdProviderKeys: [String] {
    defaults.stringArray(forKey: Key.watermarkAdProviderKeys) ?? []
  }

  var currentConnectionURL: String? {
    defaults.string(forKey: Key.currentConnectionURL)
  }

  var contentMode: String? {
    defaults.string(forKey: Key.contentMode)
  }

  func saveContentMode(_ value: String) {
    defaults.set(value, forKey: Key.contentMode)
  }

  var searchHistory: [String] {
    defaults.stringArray(forKey: Key.searchHistory) ?? []
  }

  func loadBrowseScrollAnchors() -> [String: String] {
    defaults.dictionary(forKey: Key.browseScrollAnchors) as? [String: String] ?? [:]
  }

  func saveBrowseScrollAnchors(_ anchors: [String: String]) {
    defaults.set(anchors, forKey: Key.browseScrollAnchors)
  }

  func loadSourceConnections() throws -> [SourceConnection] {
    guard let data = defaults.data(forKey: Key.sourceConnections) else {
      return []
    }
    return try JSONDecoder().decode([SourceConnection].self, from: data)
  }

  func saveSourceConnections(_ connections: [SourceConnection]) throws {
    let data = try JSONEncoder().encode(connections)
    defaults.set(data, forKey: Key.sourceConnections)
  }

  func saveCurrentConnectionURL(_ value: String?) {
    if let value {
      defaults.set(value, forKey: Key.currentConnectionURL)
    } else {
      defaults.removeObject(forKey: Key.currentConnectionURL)
    }
  }

  func saveSearchHistory(_ values: [String]) {
    defaults.set(values, forKey: Key.searchHistory)
  }

  var websiteShortcuts: [WebsiteShortcut] {
    guard let data = defaults.data(forKey: Key.websiteShortcuts) else {
      return []
    }
    return (try? JSONDecoder().decode(
      [WebsiteShortcut].self,
      from: data
    )) ?? []
  }

  func saveWebsiteShortcuts(_ values: [WebsiteShortcut]) {
    guard let data = try? JSONEncoder().encode(values) else { return }
    defaults.set(data, forKey: Key.websiteShortcuts)
  }

  var websiteShortcutsSeeded: Bool {
    get { defaults.bool(forKey: Key.websiteShortcutsSeeded) }
    set { defaults.set(newValue, forKey: Key.websiteShortcutsSeeded) }
  }

  var websiteShortcutsDefaultsVersion: Int {
    get { defaults.integer(forKey: Key.websiteShortcutsDefaultsVersion) }
    set {
      defaults.set(
        newValue,
        forKey: Key.websiteShortcutsDefaultsVersion
      )
    }
  }

  func saveConfiguration(_ data: Data, baseURL: URL?) throws {
    try data.write(to: configurationURL, options: .atomic)
    if let baseURL {
      defaults.set(baseURL.absoluteString, forKey: Key.configurationBaseURL)
    } else {
      defaults.removeObject(forKey: Key.configurationBaseURL)
    }
  }

  func clearConfiguration() {
    try? fileManager.removeItem(at: configurationURL)
    defaults.removeObject(forKey: Key.configurationBaseURL)
    defaults.removeObject(forKey: Key.selectedSiteKey)
  }

  func loadLiveGroupsCache(for configurationDigest: String) -> [LiveGroup]? {
    guard !configurationDigest.isEmpty,
      defaults.string(forKey: Key.liveGroupsCacheDigest) == configurationDigest,
      let data = try? Data(contentsOf: liveGroupsCacheURL),
      let groups = try? JSONDecoder().decode([LiveGroup].self, from: data)
    else {
      return nil
    }
    return groups
  }

  func saveLiveGroupsCache(_ groups: [LiveGroup], configurationDigest: String) throws {
    guard !configurationDigest.isEmpty else { return }
    let data = try JSONEncoder().encode(groups)
    try data.write(to: liveGroupsCacheURL, options: .atomic)
    defaults.set(configurationDigest, forKey: Key.liveGroupsCacheDigest)
  }

  func saveSelectedSiteKey(_ key: String?) {
    if let key {
      defaults.set(key, forKey: Key.selectedSiteKey)
    } else {
      defaults.removeObject(forKey: Key.selectedSiteKey)
    }
  }

  func savePlaybackPreference(_ value: String) {
    defaults.set(value, forKey: Key.playbackPreference)
  }

  func savePosterSizePreference(_ value: String) {
    defaults.set(value, forKey: Key.posterSizePreference)
  }

  func saveDanmakuEnabledByDefault(_ value: Bool) {
    defaults.set(value, forKey: Key.danmakuEnabledByDefault)
  }

  func saveDanmakuOpacity(_ value: Double) {
    defaults.set(value, forKey: Key.danmakuOpacity)
  }

  func saveDanmakuFontScale(_ value: Double) {
    defaults.set(value, forKey: Key.danmakuFontScale)
  }

  func saveDanmakuSpeed(_ value: Double) {
    defaults.set(value, forKey: Key.danmakuSpeed)
  }

  func saveDanmakuAutoMatch(_ value: Bool) {
    defaults.set(value, forKey: Key.danmakuAutoMatch)
  }

  func saveDanmakuCustomAPIBase(_ value: String) {
    defaults.set(value, forKey: Key.danmakuCustomAPIBase)
  }

  func saveDanmakuDisplayArea(_ value: String) {
    defaults.set(value, forKey: Key.danmakuDisplayArea)
  }

  func saveWatermarkAdProviderKeys(_ values: Set<String>) {
    defaults.set(values.sorted(), forKey: Key.watermarkAdProviderKeys)
  }

  func loadProviderPlaybackQuality() -> [String: AppModel.ProviderPlaybackQuality]? {
    guard let data = defaults.data(forKey: Key.providerPlaybackQuality) else {
      return nil
    }
    return try? JSONDecoder().decode(
      [String: AppModel.ProviderPlaybackQuality].self,
      from: data
    )
  }

  func saveProviderPlaybackQuality(
    _ values: [String: AppModel.ProviderPlaybackQuality]
  ) {
    guard let data = try? JSONEncoder().encode(values) else { return }
    defaults.set(data, forKey: Key.providerPlaybackQuality)
  }

  func loadStandaloneLiveSources() -> [LiveConfiguration]? {
    guard let data = defaults.data(forKey: Key.standaloneLiveSources) else {
      return nil
    }
    return try? JSONDecoder().decode([LiveConfiguration].self, from: data)
  }

  func saveStandaloneLiveSources(_ values: [LiveConfiguration]) {
    guard let data = try? JSONEncoder().encode(values) else { return }
    defaults.set(data, forKey: Key.standaloneLiveSources)
  }

  var videoOutputPreference: String? { defaults.string(forKey: Key.videoOutputPreference) }
  var decodePreference: String? { defaults.string(forKey: Key.decodePreference) }
  var adSkipPreference: String? { defaults.string(forKey: Key.adSkipPreference) }
  var backgroundPlaybackEnabled: Bool? {
    guard defaults.object(forKey: Key.backgroundPlaybackEnabled) != nil else { return nil }
    return defaults.bool(forKey: Key.backgroundPlaybackEnabled)
  }
  var cloudAdSkipEnabled: Bool? {
    guard defaults.object(forKey: Key.cloudAdSkipEnabled) != nil else { return nil }
    return defaults.bool(forKey: Key.cloudAdSkipEnabled)
  }
  var incognitoModeEnabled: Bool? {
    guard defaults.object(forKey: Key.incognitoModeEnabled) != nil else { return nil }
    return defaults.bool(forKey: Key.incognitoModeEnabled)
  }
  var multiSourceSearchEnabled: Bool? {
    guard defaults.object(forKey: Key.multiSourceSearchEnabled) != nil else { return nil }
    return defaults.bool(forKey: Key.multiSourceSearchEnabled)
  }
  var bufferPreference: String? { defaults.string(forKey: Key.bufferPreference) }
  var subtitleFontPreference: String? { defaults.string(forKey: Key.subtitleFontPreference) }
  var subtitleColorPreference: String? { defaults.string(forKey: Key.subtitleColorPreference) }
  var subtitleOutlineEnabled: Bool? {
    guard defaults.object(forKey: Key.subtitleOutlineEnabled) != nil else { return nil }
    return defaults.bool(forKey: Key.subtitleOutlineEnabled)
  }

  func saveVideoOutputPreference(_ value: String) {
    defaults.set(value, forKey: Key.videoOutputPreference)
  }
  func saveDecodePreference(_ value: String) {
    defaults.set(value, forKey: Key.decodePreference)
  }
  func saveAdSkipPreference(_ value: String) {
    defaults.set(value, forKey: Key.adSkipPreference)
  }
  func saveBackgroundPlaybackEnabled(_ value: Bool) {
    defaults.set(value, forKey: Key.backgroundPlaybackEnabled)
  }
  func saveCloudAdSkipEnabled(_ value: Bool) {
    defaults.set(value, forKey: Key.cloudAdSkipEnabled)
  }
  func saveIncognitoModeEnabled(_ value: Bool) {
    defaults.set(value, forKey: Key.incognitoModeEnabled)
  }
  func saveMultiSourceSearchEnabled(_ value: Bool) {
    defaults.set(value, forKey: Key.multiSourceSearchEnabled)
  }
  func saveBufferPreference(_ value: String) {
    defaults.set(value, forKey: Key.bufferPreference)
  }
  func saveSubtitleFontPreference(_ value: String) {
    defaults.set(value, forKey: Key.subtitleFontPreference)
  }
  func saveSubtitleColorPreference(_ value: String) {
    defaults.set(value, forKey: Key.subtitleColorPreference)
  }
  func saveSubtitleOutlineEnabled(_ value: Bool) {
    defaults.set(value, forKey: Key.subtitleOutlineEnabled)
  }

  func loadSkipMarks() -> [String: AppModel.SkipMark] {
    guard let data = defaults.data(forKey: Key.skipMarks),
      let decoded = try? JSONDecoder().decode([String: AppModel.SkipMark].self, from: data)
    else { return [:] }
    return decoded
  }

  func saveSkipMarks(_ marks: [String: AppModel.SkipMark]) {
    if let data = try? JSONEncoder().encode(marks) {
      defaults.set(data, forKey: Key.skipMarks)
    }
  }

  func loadConnectionLatencies() -> [String: Int] {
    guard let data = defaults.data(forKey: Key.connectionLatencies),
      let decoded = try? JSONDecoder().decode([String: Int].self, from: data)
    else { return [:] }
    return decoded
  }

  func saveConnectionLatencies(_ values: [String: Int]) {
    if let data = try? JSONEncoder().encode(values) {
      defaults.set(data, forKey: Key.connectionLatencies)
    }
  }

  func loadPlaybackFlagSelections() -> [String: String] {
    guard let data = defaults.data(forKey: Key.playbackFlagSelections),
      let decoded = try? JSONDecoder().decode([String: String].self, from: data)
    else { return [:] }
    return decoded
  }

  func savePlaybackFlagSelections(_ values: [String: String]) {
    if let data = try? JSONEncoder().encode(values) {
      defaults.set(data, forKey: Key.playbackFlagSelections)
    }
  }

  func loadPreferredPlaybackProviders() -> [String: AppModel.PreferredPlaybackProvider] {
    guard let data = defaults.data(forKey: Key.preferredPlaybackProviders),
      let decoded = try? JSONDecoder().decode(
        [String: AppModel.PreferredPlaybackProvider].self,
        from: data
      )
    else {
      return [:]
    }
    return decoded
  }

  func savePreferredPlaybackProviders(
    _ values: [String: AppModel.PreferredPlaybackProvider]
  ) {
    guard let data = try? JSONEncoder().encode(values) else { return }
    defaults.set(data, forKey: Key.preferredPlaybackProviders)
  }

  func loadFavoriteLiveChannelIDs() -> [String] {
    defaults.stringArray(forKey: Key.favoriteLiveChannelIDs) ?? []
  }

  func saveFavoriteLiveChannelIDs(_ values: [String]) {
    defaults.set(values, forKey: Key.favoriteLiveChannelIDs)
  }

  var lastLiveChannelID: String? { defaults.string(forKey: Key.lastLiveChannelID) }
  var lastLiveChannelName: String? { defaults.string(forKey: Key.lastLiveChannelName) }
  var lastLiveGroupName: String? { defaults.string(forKey: Key.lastLiveGroupName) }
  var lastLiveShelfID: String? { defaults.string(forKey: Key.lastLiveShelfID) }
  var lastLiveURLIndex: Int? {
    guard defaults.object(forKey: Key.lastLiveURLIndex) != nil else { return nil }
    return defaults.integer(forKey: Key.lastLiveURLIndex)
  }

  func loadActiveCMSProviders(mode: AppModel.ContentMode) -> [AppModel.ActiveCMSProvider] {
    let key =
      mode == .adult
      ? Key.activeCMSProvidersAdult
      : Key.activeCMSProviders
    guard let data = defaults.data(forKey: key),
      let decoded = try? JSONDecoder().decode([AppModel.ActiveCMSProvider].self, from: data)
    else {
      return []
    }
    return decoded
  }

  func saveActiveCMSProviders(
    _ values: [AppModel.ActiveCMSProvider],
    mode: AppModel.ContentMode,
    probedAt: Date = .now
  ) {
    let key =
      mode == .adult
      ? Key.activeCMSProvidersAdult
      : Key.activeCMSProviders
    let probedAtKey =
      mode == .adult
      ? Key.activeCMSProvidersAdultProbedAt
      : Key.activeCMSProvidersProbedAt
    if let data = try? JSONEncoder().encode(values) {
      defaults.set(data, forKey: key)
    }
    defaults.set(probedAt.timeIntervalSince1970, forKey: probedAtKey)
  }

  func activeCMSProvidersProbedAt(mode: AppModel.ContentMode) -> Date? {
    let key =
      mode == .adult
      ? Key.activeCMSProvidersAdultProbedAt
      : Key.activeCMSProvidersProbedAt
    guard defaults.object(forKey: key) != nil else { return nil }
    return Date(timeIntervalSince1970: defaults.double(forKey: key))
  }

  func loadActiveCMSProviderLatencies(
    mode: AppModel.ContentMode
  ) -> [String: Int] {
    let key =
      mode == .adult
      ? Key.activeCMSProviderLatenciesAdult
      : Key.activeCMSProviderLatencies
    guard let data = defaults.data(forKey: key),
      let decoded = try? JSONDecoder().decode([String: Int].self, from: data)
    else {
      return [:]
    }
    return decoded
  }

  func saveActiveCMSProviderLatencies(
    _ values: [String: Int],
    mode: AppModel.ContentMode
  ) {
    let key =
      mode == .adult
      ? Key.activeCMSProviderLatenciesAdult
      : Key.activeCMSProviderLatencies
    guard let data = try? JSONEncoder().encode(values) else { return }
    defaults.set(data, forKey: key)
  }

  /// Keep the last successfully painted browse lists for stale-while-revalidate.
  /// The cache is historical UI only: entry refreshes sources before replacing it.
  func loadBrowseCategoryCache(maxAge: TimeInterval? = nil) -> BrowseCategoryCacheFile? {
    guard let data = try? Data(contentsOf: browseCategoryCacheURL),
      let decoded = try? JSONDecoder().decode(BrowseCategoryCacheFile.self, from: data)
    else {
      return nil
    }
    if let maxAge {
      guard Date().timeIntervalSince(decoded.savedAt) < maxAge else {
        try? fileManager.removeItem(at: browseCategoryCacheURL)
        return nil
      }
    }
    return decoded
  }

  func saveBrowseCategoryCache(_ value: BrowseCategoryCacheFile) {
    // Cap payload — keep newest ~24 tabs/filters.
    var trimmed = value
    if trimmed.results.count > 24 {
      let keep = Array(trimmed.results.keys.sorted().suffix(24))
      trimmed.results = Dictionary(uniqueKeysWithValues: keep.compactMap { key in
        trimmed.results[key].map { (key, $0) }
      })
      trimmed.pages = trimmed.pages.filter { trimmed.results[$0.key] != nil }
    }
    guard let data = try? JSONEncoder().encode(trimmed) else { return }
    try? data.write(to: browseCategoryCacheURL, options: .atomic)
  }

  func clearBrowseCategoryCache() {
    try? fileManager.removeItem(at: browseCategoryCacheURL)
  }

  func saveLastLiveChannelID(_ value: String?) {
    defaults.set(value, forKey: Key.lastLiveChannelID)
  }

  func saveLastLiveChannelName(_ value: String?) {
    defaults.set(value, forKey: Key.lastLiveChannelName)
  }

  func saveLastLiveGroupName(_ value: String?) {
    defaults.set(value, forKey: Key.lastLiveGroupName)
  }

  func saveLastLiveURLIndex(_ value: Int) {
    defaults.set(value, forKey: Key.lastLiveURLIndex)
  }

  func saveLastLiveShelfID(_ value: String?) {
    if let value {
      defaults.set(value, forKey: Key.lastLiveShelfID)
    } else {
      defaults.removeObject(forKey: Key.lastLiveShelfID)
    }
  }

  func loadBridgeCredentials() throws -> BridgeCredentials? {
    var query = baseQuery
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne
    var result: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    if status == errSecItemNotFound {
      return nil
    }
    if status == errSecMissingEntitlement {
      #if targetEnvironment(simulator)
        guard let data = defaults.data(forKey: Key.simulatorBridgeCredentials) else {
          return nil
        }
        return try JSONDecoder().decode(BridgeCredentials.self, from: data)
      #endif
    }
    guard status == errSecSuccess, let data = result as? Data else {
      NSLog("Firepick Keychain read failed: %d", status)
      throw PersistenceError.keychain(status)
    }
    return try JSONDecoder().decode(BridgeCredentials.self, from: data)
  }

  func saveBridgeCredentials(_ credentials: BridgeCredentials) throws {
    let data = try JSONEncoder().encode(credentials)
    SecItemDelete(baseQuery as CFDictionary)
    var query = baseQuery
    query[kSecValueData as String] = data
    query[kSecAttrAccessible as String] =
      kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    let status = SecItemAdd(query as CFDictionary, nil)
    if status == errSecMissingEntitlement {
      #if targetEnvironment(simulator)
        defaults.set(data, forKey: Key.simulatorBridgeCredentials)
        return
      #endif
    }
    guard status == errSecSuccess else {
      NSLog("Firepick Keychain write failed: %d", status)
      throw PersistenceError.keychain(status)
    }
  }

  func clearBridgeCredentials() {
    SecItemDelete(baseQuery as CFDictionary)
    defaults.removeObject(forKey: Key.simulatorBridgeCredentials)
  }

  private var baseQuery: [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "com.firepick.app.bridge",
      kSecAttrAccount as String: "default",
    ]
  }

  private var aiBaseQuery: [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "com.firepick.app.ai",
      kSecAttrAccount as String: "deepseek",
    ]
  }
}

enum PersistenceError: LocalizedError {
  case keychain(OSStatus)

  var errorDescription: String? {
    switch self {
    case .keychain(let status):
      "无法访问钥匙串（\(status)）"
    }
  }
}
