//
//  WebAssets.swift
//  NiP
//
//  Zugriff auf die gebündelten Web-Dateien. Xcode legt die Dateien aus
//  WebAssets/ flach ins App-Bundle, daher wird zuerst flach gesucht.
//

import Foundation
import UniformTypeIdentifiers

enum WebAssets {
    static func url(for path: String) -> URL? {
        let cleaned = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !cleaned.isEmpty, !cleaned.contains("..") else { return nil }

        let ns = cleaned as NSString
        let name = ns.deletingPathExtension
        let ext = ns.pathExtension

        // Flach im Bundle (so legt Xcode die synchronisierte Folder ab).
        if let url = Bundle.main.url(forResource: name, withExtension: ext.isEmpty ? nil : ext) {
            return url
        }
        // Fallback: Unterordner erhalten.
        return Bundle.main.url(forResource: name, withExtension: ext.isEmpty ? nil : ext,
                               subdirectory: "WebAssets")
    }

    static func data(for path: String) -> Data? {
        guard let url = url(for: path) else { return nil }
        return try? Data(contentsOf: url)
    }

    static func mimeType(for path: String) -> String {
        switch (path as NSString).pathExtension.lowercased() {
        case "html", "htm": return "text/html; charset=utf-8"
        case "js": return "text/javascript; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        case "json": return "application/json; charset=utf-8"
        case "svg": return "image/svg+xml"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "webp": return "image/webp"
        case "ico": return "image/x-icon"
        case "wav": return "audio/wav"
        case "mp3": return "audio/mpeg"
        case "m4a": return "audio/mp4"
        default: return "application/octet-stream"
        }
    }
}
