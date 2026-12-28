import FirepickCore
import Foundation
import Testing

@Suite("LibrarySupportPoliciesTests")
struct LibrarySupportPoliciesTests {
  @Test
  func resumeUsesNewestProgrammeHistoryAcrossSourceIDs() {
    let old = history(
      vodId: "old-provider|42",
      episode: "第42集",
      updatedAt: Date(timeIntervalSince1970: 100)
    )
    let oldSourceNewEpisode = history(
      vodId: "old-provider|42",
      episode: "第51集",
      updatedAt: Date(timeIntervalSince1970: 300)
    )
    let anotherSource = history(
      vodId: "new-provider|99",
      episode: "第51集",
      updatedAt: Date(timeIntervalSince1970: 200)
    )

    let match = LibraryHistoryPolicy.latestEntry(
      in: [old, anotherSource, oldSourceNewEpisode],
      matchingTitle: "光阴之外"
    )

    #expect(match?.episodeName == "第51集")
    #expect(match?.updatedAt == oldSourceNewEpisode.updatedAt)
  }

  @Test
  func metadataRefreshUpdatesEpisodeRemarksAndPreservesStableIdentity() {
    let base = MediaItem(
      vodId: "360|movie-1",
      name: "光阴之外",
      remarks: "更新至50集",
      sourceKey: "firepick_cms"
    )
    let latest = MediaItem(
      vodId: "different-response-id",
      name: "光阴之外",
      remarks: "更新至54集",
      playFrom: "360",
      playURL: "第54集$https://example.com/54.m3u8",
      sourceKey: "other-source"
    )

    let merged = LibraryMetadataPolicy.merge(base: base, latest: latest)

    #expect(merged.vodId == "360|movie-1")
    #expect(merged.sourceKey == "firepick_cms")
    #expect(merged.remarks == "更新至54集")
    #expect(merged.playURL == "第54集$https://example.com/54.m3u8")
  }

  @Test
  func partialDetailResponseDoesNotEraseStoredMetadata() {
    let base = MediaItem(
      vodId: "360|movie-1",
      name: "光阴之外",
      pic: "https://example.com/poster.jpg",
      remarks: "更新至50集",
      content: "已有简介",
      sourceKey: "firepick_cms"
    )
    let latest = MediaItem(
      vodId: "360|movie-1",
      name: "光阴之外",
      remarks: "   "
    )

    let merged = LibraryMetadataPolicy.merge(base: base, latest: latest)

    #expect(merged.remarks == "更新至50集")
    #expect(merged.pic == "https://example.com/poster.jpg")
    #expect(merged.content == "已有简介")
  }

  private func history(
    vodId: String,
    episode: String,
    updatedAt: Date
  ) -> HistoryEntry {
    HistoryEntry(
      sourceKey: "firepick_cms",
      item: MediaItem(vodId: vodId, name: "光阴之外", sourceKey: "firepick_cms"),
      episodeId: episode,
      episodeName: episode,
      position: 200,
      duration: 1200,
      updatedAt: updatedAt
    )
  }
}
