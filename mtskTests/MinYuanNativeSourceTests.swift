import Foundation
import XCTest
@testable import mtsk

/// Only the HTTP responses are replaced. Import, SQLite, discovery, JavaScriptCore and XPath are real.
@MainActor
final class MinYuanNativeSourceTests: XCTestCase {
    private let origin = "https://www.min-yuan.com"
    private let labels = ["精选", "玄幻", "武侠", "都市", "历史", "科幻", "游戏", "女生", "其他"]

    private func imported(live: Bool = false) async throws -> (DependencyContainer, StoredSource) {
        let container = DependencyContainer(databaseFilename: "minyuan-\(UUID()).sqlite")
        if !live {
            let cache = XBSResponseCache(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
            container.xbsKernelService = XBSKernelService(transport: XBSTransport(loader: MinYuanFixtureLoader(), cache: cache))
        }
        let bundle = Bundle(for: MinYuanNativeSourceTests.self)
        let url = try XCTUnwrap(bundle.url(forResource: "MinYuanNativeSource", withExtension: "json"))
        let data = try Data(contentsOf: url)
        let preview = try await container.importSourcesUseCase.previewImport(rawData: data, fileExtension: "json")
        XCTAssertEqual(preview.items.count, 1, "\(preview.skipped)")
        XCTAssertEqual(preview.items.first?.format, .xiangse)
        let report = try await container.importSourcesUseCase.execute(rawData: data, fileExtension: "json")
        XCTAssertEqual(report.importedCount, 1, "\(report.reports)")
        let records = try await container.sourceRepository.fetchAllForBackup()
        let stored = try XCTUnwrap(records.first { $0.alias == "小原文学网（原生）" })
        XCTAssertEqual(stored.normalized.ruleEngine, "xiangse-adapter")
        return (container, stored)
    }

    func testDiscoveryAndReading() async throws {
        let (container, stored) = try await imported()
        let suite = "minyuan-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = DiscoverViewModel(sourceRepository: container.sourceRepository,
            fetchSourceBookWorldUseCase: container.fetchSourceBookWorldUseCase,
            discoverEntryResolver: container.discoverEntryResolver, userDefaults: defaults)
        await model.activateAndLoadIfNeeded()
        XCTAssertEqual(model.categoryEntries.map(\.label), labels)
        XCTAssertEqual(model.items.first?.bookName, "首页样书", model.errorMessage ?? "")
        for entry in model.categoryEntries.dropFirst() {
            let page = try await model.page(of: entry, priority: .prefetch)
            let first = try XCTUnwrap(page.items.first, entry.label)
            XCTAssertEqual(first.bookName, "分类样书")
            XCTAssertEqual(first.author, "作者甲")
            XCTAssertEqual(first.detailUrl, origin + "/txt/demo/")
            XCTAssertEqual(first.cover, origin + "/cover-real.jpg")
        }
        let fantasy = try XCTUnwrap(model.categoryEntries.first { $0.label == "玄幻" })
        let second = try await model.page(of: fantasy, pageIndex: 2)
        XCTAssertEqual(second.items.first?.detailUrl, origin + "/txt/second/")
        let (results, report) = try await container.jsSourceAwareRunner.runSearch(source: stored.normalized, keyword: "凡人修仙传", page: 1)
        XCTAssertEqual(report.runtimeEngine, "xbs")
        let book = try XCTUnwrap(results.first)
        XCTAssertEqual(book.bookName, "凡人修仙传")
        XCTAssertEqual(book.detailUrl, origin + "/txt/demo/")
        let context = ["bookName": book.bookName, "bookUrl": book.detailUrl]
        let (detail, _) = try await container.fetchBookDetailUseCase.execute(sourceID: stored.alias, detailURL: book.detailUrl, book: context)
        XCTAssertEqual(detail.desc, "样书简介")
        let (chapters, _) = try await container.fetchChapterListUseCase.execute(sourceID: stored.alias,
            chapterListURL: book.detailUrl, forceRefresh: true, bookContext: context)
        XCTAssertEqual(chapters.map(\.title), ["第一章", "第二章"])
        let first = try XCTUnwrap(chapters.first)
        XCTAssertEqual(first.url, origin + "/txt/demo/1.html")
        let (content, reading) = try await container.fetchChapterContentUseCase.execute(sourceID: stored.alias,
            chapterURL: first.url, nextChapterURL: chapters.last?.url, forceRefresh: true, chapterTitle: first.title,
            bookContext: context, chapterVariables: first.ruleVariables, validateReadability: false)
        XCTAssertTrue(content.rawContent.contains("第一段"))
        XCTAssertTrue(content.rawContent.contains("同章续页"))
        XCTAssertEqual(reading.finalResponseURL, origin + "/txt/demo/1_2.html")
        print("MINYUAN fixture OS=\(ProcessInfo.processInfo.operatingSystemVersionString) categories=\(model.categoryEntries.count) \(reading.message ?? "")")
    }

    /// Compare the earlier Legado source on the same simulator without mixing its results into the native assertions.
    func testLegadoComparison() async throws {
        let bundle = Bundle(for: MinYuanNativeSourceTests.self)
        try XCTSkipUnless(bundle.url(forResource: "MinYuanLiveEnabled", withExtension: "txt") != nil)
        let url = try XCTUnwrap(bundle.url(forResource: "MinYuanLegadoSource", withExtension: "json"))
        let container = DependencyContainer(databaseFilename: "minyuan-old-\(UUID()).sqlite")
        _ = try await container.importSourcesUseCase.execute(rawData: Data(contentsOf: url), fileExtension: "json")
        let records = try await container.sourceRepository.fetchAllForBackup()
        let stored = try XCTUnwrap(records.first { $0.source.sourceUrl == origin })
        for label in ["精选", "玄幻"] {
            do {
                let result = try await container.fetchSourceBookWorldUseCase.execute(sourceAlias: stored.alias, category: label)
                print("MINYUAN legacy \(label) \(result.report.message ?? "")")
            } catch { print("MINYUAN legacy \(label) \(error.localizedDescription)") }
        }
    }

    /// Opt-in, separate from the offline regression so a network outage is visible.
    func testLiveSource() async throws {
        try XCTSkipUnless(Bundle(for: MinYuanNativeSourceTests.self).url(forResource: "MinYuanLiveEnabled", withExtension: "txt") != nil)
        let (container, stored) = try await imported(live: true)
        var seen = Set<String>()
        for (label, page) in [("精选", 1), ("玄幻", 1), ("玄幻", 2)] {
            let output = try await container.fetchSourceBookWorldUseCase.execute(sourceAlias: stored.alias, category: label, pageIndex: page)
            print("MINYUAN live \(label) page=\(page) engine=\(output.report.runtimeEngine) count=\(output.items.count) \(output.report.message ?? "")")
            XCTAssertEqual(output.report.runtimeEngine, "xbs")
            let links = Set(output.items.map(\.detailUrl))
            XCTAssertFalse(links.isEmpty)
            XCTAssertTrue(links.allSatisfy { $0.hasPrefix(origin + "/txt/") })
            if label == "玄幻" { XCTAssertFalse(links.subtracting(seen).isEmpty); seen.formUnion(links) }
        }
        let (results, _) = try await container.jsSourceAwareRunner.runSearch(source: stored.normalized, keyword: "凡人修仙传", page: 1)
        let book = try XCTUnwrap(results.first { $0.bookName == "凡人修仙传" })
        let context = ["bookName": book.bookName, "bookUrl": book.detailUrl]
        let (detail, _) = try await container.fetchBookDetailUseCase.execute(sourceID: stored.alias, detailURL: book.detailUrl, book: context)
        XCTAssertFalse((detail.desc ?? "").isEmpty)
        let (chapters, _) = try await container.fetchChapterListUseCase.execute(sourceID: stored.alias,
            chapterListURL: book.detailUrl, forceRefresh: true, bookContext: context)
        let chapter = try XCTUnwrap(chapters.first)
        let (content, report) = try await container.fetchChapterContentUseCase.execute(sourceID: stored.alias,
            chapterURL: chapter.url, nextChapterURL: chapters.dropFirst().first?.url, forceRefresh: true,
            chapterTitle: chapter.title, bookContext: context, chapterVariables: chapter.ruleVariables)
        print("MINYUAN live search=\(results.count) chapters=\(chapters.count) chars=\(content.cleanContent.count) \(report.message ?? "")")
        XCTAssertTrue(report.finalResponseURL?.hasSuffix("/1_2.html") == true)
        XCTAssertGreaterThan(content.cleanContent.count, 1500)
    }
}

private struct MinYuanFixtureLoader: XBSHTTPLoading {
    func load(_ request: RequestDescriptor) async throws -> LoadedResponse {
        let url = try XCTUnwrap(URL(string: request.url))
        XCTAssertEqual(url.host, "www.min-yuan.com")
        let html: String
        switch url.path {
        case "/search", "/search/":
            XCTAssertEqual(request.method, .post)
            XCTAssertEqual(String(decoding: request.bodyData ?? Data(), as: UTF8.self).removingPercentEncoding, "searchkey=凡人修仙传")
            html = card("凡人修仙传", id: "demo")
        case "/": html = card("首页样书", id: "home")
        case "/xuanhuan/2.html": html = card("第二页样书", id: "second")
        case "/txt/demo", "/txt/demo/":
            html = """
            <div id="intro">样书简介</div><dl id="newlist">
            <dd><a title="第一章" href="/txt/demo/1.html">一</a></dd>
            <dd><a title="第二章" href="/txt/demo/2.html">二</a></dd></dl>
            """
        case "/txt/demo/1.html":
            html = "<div id='booktxt'><p>第一段</p></div><a rel='next' href='/txt/demo/1_2.html'>下一章</a>"
        case "/txt/demo/1_2.html":
            html = "<div id='booktxt'><p>同章续页</p></div><a rel='next' href='/txt/demo/2.html'>下一章</a>"
        default:
            guard url.pathComponents.count == 3, url.lastPathComponent == "1.html",
                  ["xuanhuan", "wuxia", "dushi", "lishi", "kehuan", "youxi", "nvsheng", "qita"].contains(url.pathComponents[1])
            else { throw URLError(.badURL) }
            html = card("分类样书", id: "demo")
        }
        return LoadedResponse(finalURL: request.url, statusCode: 200, headers: ["Content-Type": "text/html; charset=UTF-8"],
                              rawData: Data(html.utf8), text: html, runtimeEngine: .http)
    }

    private func card(_ name: String, id: String) -> String {
        """
        <article id="main"><div class="m6-a hotcontent"><div class="m6-b l rank"><div class="m6-c item">
        <div class="m6-d image"><a href="/txt/cover/" title="封面"><img src="/nocover.jpg" data-original="/cover-real.jpg"></a></div>
        <dl><dt><a href="/txt/\(id)/" title="\(name)">\(name)</a></dt><dd>简介</dd>
        <div class="m6-e btm">作者甲<em>8万字</em><em>1小时前</em></div></dl></div></div></div></article>
        """
    }
}
