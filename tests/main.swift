// Run with: bash tests/run.sh
import Foundation

var passed = 0, failed = 0
func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
    if ok { passed += 1 } else { failed += 1; print("FAILED: \(name) \(detail())") }
}
func markdown(_ name: String, _ source: String, _ expected: String) {
    let html = Markdown.html(from: source)
        .replacingOccurrences(of: "<html><head><meta charset=\"utf-8\"></head><body>", with: "")
        .replacingOccurrences(of: "</body></html>", with: "")
    check(name, html == expected, "\n  expected: \(expected)\n  got:      \(html)")
}

guard CommandLine.arguments.count > 1 else { print("Run with: bash tests/run.sh"); exit(2) }
let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
func newFolder() -> URL {
    let u = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try! FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    return u
}
func files(_ u: URL) -> [String] { try! FileManager.default.contentsOfDirectory(atPath: u.path) }

MainActor.assumeIsolated {
    // Drafts: basics
    do {
        let dir = newFolder()
        let store = DraftStore(directory: dir)
        check("empty text is not stored", store.upsert(id: nil, text: " \n") == nil && store.drafts.isEmpty)
        let id = store.upsert(id: nil, text: "one \u{1F600}")!
        check("editing keeps the id", store.upsert(id: id, text: "two") == id && store.drafts.count == 1)
        check("emptying the box keeps the draft", store.upsert(id: id, text: "") == id && store.draft(id)?.text == "two")
        store.rename(id, to: " Name ")
        store.setPinned(id, true)
        let again = DraftStore(directory: dir)
        check("drafts survive reopening", again.draft(id)?.text == "two" && again.draft(id)?.title == "Name"
              && again.draft(id)?.pinned == true)
        again.removeAllUnpinned()
        check("clearing keeps pinned drafts", again.drafts.count == 1)
    }
    // Drafts: the limit of 50
    do {
        let store = DraftStore(directory: newFolder())
        let old = store.upsert(id: nil, text: "old pinned")!
        store.setPinned(old, true)
        for n in 1...60 { store.upsert(id: nil, text: "draft \(n)") }
        check("50 unpinned drafts plus the pinned one", store.drafts.count == 51)
        check("the oldest go first", !store.drafts.contains { $0.text == "draft 10" }
              && store.drafts.contains { $0.text == "draft 11" })
        store.setPinned(old, false)
        check("unpinning does not delete the draft", store.draft(old) != nil)
        store.upsert(id: nil, text: "next")
        check("an unpinned draft survives the next new draft", store.draft(old) != nil)
    }
    // Drafts: an old draft that was just edited. The file is written with old dates to avoid waiting.
    do {
        let dir = newFolder()
        let ids = (0..<50).map { _ in UUID() }
        let list = ids.map {
            "{\"id\":\"\($0)\",\"text\":\"t\",\"created\":\"2020-01-01T00:00:00Z\",\"modified\":\"2020-01-01T00:00:00Z\"}"
        }
        try! "[\(list.joined(separator: ","))]".write(to: dir.appendingPathComponent("drafts.json"), atomically: true, encoding: .utf8)
        let store = DraftStore(directory: dir)
        check("reads files from older versions", store.drafts.count == 50 && store.loadProblem == nil)
        store.upsert(id: ids[49], text: "a long edit made today")
        store.upsert(id: nil, text: "new")
        check("an old draft edited today is kept", store.draft(ids[49])?.text == "a long edit made today")
        check("the limit still holds", store.drafts.count == 50)
    }
    // Unreadable files are kept
    do {
        let dir = newFolder()
        let bad = "[{\"id\": \"damaged\", \"text\": \"precious\"}]"
        for f in ["drafts.json", "snippets.json"] {
            try! bad.write(to: dir.appendingPathComponent(f), atomically: true, encoding: .utf8)
        }
        let drafts = DraftStore(directory: dir), snippets = SnippetStore(directory: dir)
        drafts.upsert(id: nil, text: "new")
        snippets.add(name: "n", text: "t")
        for name in ["drafts", "snippets"] {
            let kept = files(dir).first { $0.hasPrefix("\(name) unreadable") }
            let text = kept.flatMap { try? String(contentsOf: dir.appendingPathComponent($0), encoding: .utf8) }
            check("a damaged \(name) file is kept", text == bad)
        }
        check("damage is reported", drafts.loadProblem != nil && snippets.loadProblem != nil)
        check("saving works afterwards", DraftStore(directory: dir).drafts.count == 1
              && SnippetStore(directory: dir).snippets.count == 1)
        check("a new folder is not a problem", DraftStore(directory: newFolder()).loadProblem == nil)
    }
    // Snippets
    do {
        let dir = newFolder()
        let store = SnippetStore(directory: dir)
        let a = store.add(name: "A", text: "a"), b = store.add(name: "B", text: "b")
        store.move(a, by: -1)
        store.move(a, by: 1)
        store.update(b, text: "b2")
        let again = SnippetStore(directory: dir)
        check("snippets keep order and edits", again.snippets.map { $0.name } == ["B", "A"] && again.snippet(b)?.text == "b2")
        again.remove(b)
        check("removing a snippet", SnippetStore(directory: dir).snippets.map { $0.id } == [a])
    }
}

// Markdown
markdown("bold and italic", "**a** *b* ~~c~~ `d*e*`", "<p><strong>a</strong> <em>b</em> <del>c</del> <code>d*e*</code></p>")
markdown("escaping", "a < b & \"c\"", "<p>a &lt; b &amp; &quot;c&quot;</p>")
markdown("arithmetic stays", "2 * 3 * 4", "<p>2 * 3 * 4</p>")
markdown("bullets", "- a\n- b", "<ul>\n<li>a</li>\n<li>b</li>\n</ul>")
markdown("numbers", "1. a\n2. b", "<ol>\n<li>a</li>\n<li>b</li>\n</ol>")
markdown("a list keeps its first number", "3. c\n4. d", "<ol start=\"3\">\n<li>c</li>\n<li>d</li>\n</ol>")
markdown("numbers continue after a blank line", "1. a\n\n2. b",
         "<ol>\n<li>a</li>\n</ol>\n<ol start=\"2\">\n<li>b</li>\n</ol>")
markdown("code block", "```swift\nlet a = 1 < 2\n```\nafter", "<pre><code>let a = 1 &lt; 2</code></pre>\n<p>after</p>")
markdown("bold link", "[**a**](https://x.ca)", "<p><a href=\"https://x.ca\"><strong>a</strong></a></p>")
markdown("underscores in an address", "[a](https://x.ca/__init__/b) and [c](https://x.ca/*d*)",
         "<p><a href=\"https://x.ca/__init__/b\">a</a> and <a href=\"https://x.ca/*d*\">c</a></p>")
markdown("brackets in an address", "([a](https://x.ca/Foo_(bar)))", "<p>(<a href=\"https://x.ca/Foo_(bar)\">a</a>)</p>")
let fenced = Markdown.html(from: "```keep me```\nafter")
check("one-line code keeps its text", fenced.contains("<code>keep me</code>") && !fenced.contains("<pre>"), fenced)

print("\(passed) passed, \(failed) failed")
exit(failed == 0 ? 0 : 1)
