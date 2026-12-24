import Foundation
import Testing
@testable import OpenClicky

struct WebResultsTests {
    @Test func youTubeVideoIDsComeOutInOrderOnce() {
        let html = #"x "videoRenderer":{"videoId":"jZWUlWK6j4k" y "videoRenderer":{"videoId":"XGT-5rUeNO8" "videoRenderer":{"videoId":"jZWUlWK6j4k" "videoRenderer":{"videoId":"bad""#
        #expect(WebResults.youTubeVideoIDs(inPage: html) == ["jZWUlWK6j4k", "XGT-5rUeNO8"])
    }

    /// Shorts are vertical and loop; side by side they were three of six (2026-12-20).
    @Test func shortsAreLeftOut() {
        let html = #""reelItemRenderer":{"videoId":"shortshort1" "videoRenderer":{"videoId":"rp0qeDgILQo" "shortsLockupViewModel":{"entityId":"x","videoId":"shortshort2""#
        #expect(WebResults.youTubeVideoIDs(inPage: html) == ["rp0qeDgILQo"])
    }

    @Test func aYouTubeSearchAsksForVideosOnly() {
        let url = WebResults.youTubeSearchURL(for: "iphone case")
        #expect(url.absoluteString == "https://www.youtube.com/results?search_query=iphone%20case&sp=EgIQAQ%253D%253D")
    }

    @Test func duckDuckGoLinksAreUnwrapped() {
        let html = #"<a rel="nofollow" class="result__a" href="//duckduckgo.com/l/?uddg=https%3A%2F%2Fexample.com%2Framen&amp;rut=abc">Ramen</a> <a class="result__a" href="https://other.org/x">X</a>"#
        #expect(WebResults.duckDuckGoLinks(inPage: html).map(\.absoluteString) == ["https://example.com/ramen", "https://other.org/x"])
    }

    @Test func adLinksAreSkipped() {
        let html = #"<a class="result__a" href="https://duckduckgo.com/y.js?ad_domain=x">Ad</a><a class="result__a" href="https://real.com">R</a>"#
        #expect(WebResults.duckDuckGoLinks(inPage: html).map(\.absoluteString) == ["https://real.com"])
    }

    @Test func aPlaceOpensInGoogleMapsByNameAndAddress() {
        let url = WebResults.mapsURL(name: "Dawood Biryani", address: "Avinashi Rd, Coimbatore")
        #expect(url.absoluteString == "https://www.google.com/maps/search/?api=1&query=Dawood%20Biryani%2C%20Avinashi%20Rd%2C%20Coimbatore")
    }

    @Test func folderMatchesPreferTheExactName() {
        let paths = ["/Users/a/Documents/Old ChatGPT Dots video backup", "/Users/a/Movies/ChatGPT Dots video", "/Users/a/Library/x/ChatGPT Dots video"]
        #expect(FolderFinder.rank(paths, name: "chatgpt dots video").first == "/Users/a/Movies/ChatGPT Dots video")
    }

    @Test func libraryFoldersComeLast() {
        let paths = ["/Users/a/Library/Caches/Exports", "/Users/a/Desktop/Exports"]
        #expect(FolderFinder.rank(paths, name: "exports") == ["/Users/a/Desktop/Exports", "/Users/a/Library/Caches/Exports"])
    }

    /// Apple's place search is already near this Mac; "near me" matched a business named that.
    @Test func nearMeIsDroppedFromAPlaceSearch() {
        #expect(WebResults.placeQuery("restaurants near me") == "restaurants")
        #expect(WebResults.placeQuery("Coffee shops nearby") == "Coffee shops")
        #expect(WebResults.placeQuery("ramen around here") == "ramen")
        #expect(WebResults.placeQuery("near me") == "near me")
    }

    @Test func oneResultIsSaidInTheSingular() {
        #expect(MacActionOutcome.openedSideBySide(count: 1, kind: .places, query: "ramen").spokenSentence == "I found one place for ramen.")
    }
}
