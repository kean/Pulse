// The MIT License (MIT)
//
// Copyright (c) 2020-2026 Alexander Grebenyuk (github.com/kean).

import Foundation

#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Renders XML and SOAP bodies as pretty-printed, syntax-highlighted text.
final class TextRendererXML: NSObject, XMLParserDelegate {
    private let data: Data
    private let options: TextRenderer.Options
    private let helper = TextHelper()
    private let spaces = 2

    private final class Element {
        let name: String
        let attributes: [(name: String, value: String)]
        var children: [Child] = []

        init(name: String, attributes: [(name: String, value: String)]) {
            self.name = name
            self.attributes = attributes
        }
    }

    private enum Child {
        case element(Element)
        case text(String)
        case comment(String)
    }

    private enum Token {
        case punctuation, elementName, attributeName, attributeValue, text, comment
    }

    private var roots: [Child] = []
    private var stack: [Element] = []
    private var output = NSMutableAttributedString()

    init(data: Data, options: TextRenderer.Options = .init()) {
        self.data = data
        self.options = options
    }

    func render() -> NSAttributedString? {
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.shouldResolveExternalEntities = false
        guard parser.parse() else { return nil }

        for child in roots {
            render(child, depth: 0)
        }
        if output.string.hasSuffix("\n") {
            output.deleteCharacters(in: NSRange(location: output.length - 1, length: 1))
        }
        return output
    }

    // MARK: - XMLParserDelegate

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let attributes = attributeDict
            .map { (name: $0.key, value: $0.value) }
            .sorted { $0.name < $1.name }
        let element = Element(name: elementName, attributes: attributes)
        append(.element(element))
        stack.append(element)
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        stack.removeLast()
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        appendCharacters(string)
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        if let string = String(data: CDATABlock, encoding: .utf8) {
            appendCharacters(string)
        }
    }

    private func appendCharacters(_ string: String) {
        guard let element = stack.last else { return }
        if case .text(let existing)? = element.children.last {
            element.children[element.children.count - 1] = .text(existing + string)
        } else {
            element.children.append(.text(string))
        }
    }

    func parser(_ parser: XMLParser, foundComment comment: String) {
        append(.comment(comment))
    }

    private func append(_ child: Child) {
        if let element = stack.last {
            element.children.append(child)
        } else {
            roots.append(child)
        }
    }

    // MARK: - Rendering

    private func render(_ child: Child, depth: Int) {
        switch child {
        case .element(let element):
            render(element, depth: depth)
        case .text(let text):
            let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return }
            appendText(text, depth: depth)
        case .comment(let comment):
            appendIndent(depth)
            append("<!--\(comment)-->", .comment)
            appendNewline()
        }
    }

    private func render(_ element: Element, depth: Int) {
        appendIndent(depth)
        append("<", .punctuation)
        append(element.name, .elementName)
        for attribute in element.attributes {
            append(" ", .punctuation)
            append(attribute.name, .attributeName)
            append("=\"", .punctuation)
            append(escape(attribute.value, isAttribute: true), .attributeValue)
            append("\"", .punctuation)
        }

        let hasChildren = element.children.contains { child in
            switch child {
            case .element, .comment: return true
            case .text: return false
            }
        }
        let text = element.children.compactMap { child -> String? in
            if case .text(let text) = child { return text }
            return nil
        }.joined().trimmingCharacters(in: .whitespacesAndNewlines)

        if !hasChildren {
            if text.isEmpty {
                append("/>", .punctuation)
                appendNewline()
            } else {
                append(">", .punctuation)
                append(escape(text), .text)
                append("</", .punctuation)
                append(element.name, .elementName)
                append(">", .punctuation)
                appendNewline()
            }
        } else {
            append(">", .punctuation)
            appendNewline()
            for child in element.children {
                switch child {
                case .text(let text):
                    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty else { continue }
                    appendText(text, depth: depth + 1)
                default:
                    render(child, depth: depth + 1)
                }
            }
            appendIndent(depth)
            append("</", .punctuation)
            append(element.name, .elementName)
            append(">", .punctuation)
            appendNewline()
        }
    }

    private func appendText(_ text: String, depth: Int) {
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            appendIndent(depth)
            append(escape(line.trimmingCharacters(in: .whitespaces)), .text)
            appendNewline()
        }
    }

    private func appendIndent(_ depth: Int) {
        append(String(repeating: " ", count: depth * spaces), .punctuation)
    }

    private func appendNewline() {
        append("\n", .punctuation)
    }

    private func append(_ string: String, _ token: Token) {
        output.append(NSAttributedString(string: string, attributes: helper.attributes(role: .body2, style: .monospaced, color: color(for: token))))
    }

    private func escape(_ string: String, isAttribute: Bool = false) -> String {
        var string = string
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
        if isAttribute {
            string = string.replacingOccurrences(of: "\"", with: "&quot;")
        }
        return string
    }

    private func color(for token: Token) -> UXColor {
        if options.color == .monochrome {
            switch token {
            case .punctuation, .comment: return .secondaryLabel
            default: return .label
            }
        }
        switch token {
        case .punctuation: return JSONColors.punctuation
        case .elementName: return Palette.pink
        case .attributeName: return UXColor.systemOrange
        case .attributeValue: return Palette.red
        case .text: return .label
        case .comment: return .secondaryLabel
        }
    }
}
