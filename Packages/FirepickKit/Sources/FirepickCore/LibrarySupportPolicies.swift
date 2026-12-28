import Foundation

/// Shared rules for library rows that may span several provider/VOD ids.
public enum LibraryHistoryPolicy {
  public static func normalizedTitle(_ title: String) -> String {
    title.lowercased().filter { character in
      !character.isWhitespace && !character.isPunctuation
    }
  }

  /// A programme can move to another line without losing its watch state.
  /// Resume from the newest matching title, not an older source-specific row.
  public static func latestEntry(
    in history: [HistoryEntry],
    matchingTitle title: String
  ) -> HistoryEntry? {
    let target = normalizedTitle(title)
    guard !target.isEmpty else { return nil }
    return history
      .filter { normalizedTitle($0.item.name) == target }
      .max { $0.updatedAt < $1.updatedAt }
  }
}

/// Refresh stored library metadata from a detail response without replacing the
/// stable library identity or erasing fields missing from a partial response.
public enum LibraryMetadataPolicy {
  public static func merge(base: MediaItem, latest: MediaItem) -> MediaItem {
    var merged = base
    merged.name = nonempty(latest.name) ?? base.name
    merged.typeName = nonempty(latest.typeName) ?? base.typeName
    merged.pic = nonempty(latest.pic) ?? base.pic
    merged.remarks = nonempty(latest.remarks) ?? base.remarks
    merged.year = nonempty(latest.year) ?? base.year
    merged.area = nonempty(latest.area) ?? base.area
    merged.director = nonempty(latest.director) ?? base.director
    merged.actor = nonempty(latest.actor) ?? base.actor
    merged.content = nonempty(latest.content) ?? base.content
    merged.playFrom = nonempty(latest.playFrom) ?? base.playFrom
    merged.playURL = nonempty(latest.playURL) ?? base.playURL
    merged.playId = nonempty(latest.playId) ?? base.playId
    merged.tag = nonempty(latest.tag) ?? base.tag
    merged.action = nonempty(latest.action) ?? base.action
    merged.style = latest.style ?? base.style
    merged.land = latest.land ?? base.land
    merged.circle = latest.circle ?? base.circle
    merged.ratio = latest.ratio ?? base.ratio
    merged.doubanScore = latest.doubanScore ?? base.doubanScore
    merged.score = latest.score ?? base.score
    // VOD ids and source ownership determine lookup and deletion semantics.
    merged.vodId = base.vodId
    merged.sourceKey = base.sourceKey
    return merged
  }

  private static func nonempty(_ value: String?) -> String? {
    guard let value else { return nil }
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : value
  }
}
